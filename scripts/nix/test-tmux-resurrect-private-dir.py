#!/usr/bin/env python3
"""Filesystem-only checks for the tmux-resurrect save directory guard."""

import importlib.util
import shlex
import shutil
import subprocess
import sys
import os
import stat
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("tmux-resurrect-private-dir.py")
spec = importlib.util.spec_from_file_location("tmux_resurrect_private_dir", SCRIPT)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class PrivateDirTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name) / "home"
        self.home.mkdir(mode=0o750)
        self.target = self.home / ".local/state/tmux/resurrect"

    def test_new_directory_is_private_under_umask_022(self):
        old = os.umask(0o022)
        try:
            self.assertEqual(module.secure_dir(self.home), self.target)
        finally:
            os.umask(old)
        self.assertEqual(stat.S_IMODE(self.target.stat().st_mode), 0o700)
        self.assertEqual(self.target.stat().st_uid, os.geteuid())

    def test_existing_directory_is_repaired_and_repeatable(self):
        self.target.mkdir(parents=True)
        self.target.chmod(0o755)
        snapshot = self.target / "tmux_resurrect_fixture.txt"
        snapshot.touch(mode=0o644)
        before = snapshot.stat().st_ino
        module.secure_dir(self.home)
        module.secure_dir(self.home)
        self.assertEqual(stat.S_IMODE(self.target.stat().st_mode), 0o700)
        self.assertEqual(snapshot.stat().st_ino, before)
        self.assertEqual(stat.S_IMODE(snapshot.stat().st_mode), 0o644)

    @unittest.skipUnless(sys.platform == "darwin", "macOS ACL semantics")
    def test_existing_acl_grant_is_removed(self):
        self.target.mkdir(parents=True)
        self.target.chmod(0o755)
        subprocess.run(("/bin/chmod", "+a", "group:staff allow list,search", str(self.target)), check=True)
        before = subprocess.check_output(("/bin/ls", "-lde", str(self.target)))
        self.assertIn(b"group:staff allow list,search", before)
        module.secure_dir(self.home)
        after = subprocess.check_output(("/bin/ls", "-lde", str(self.target)))
        self.assertNotIn(b"group:staff allow list,search", after)
        self.assertEqual(stat.S_IMODE(self.target.stat().st_mode), 0o700)

    def test_symlink_final_component_is_rejected(self):
        other = Path(self.temp.name) / "other"
        other.mkdir()
        self.target.parent.mkdir(parents=True)
        self.target.symlink_to(other, target_is_directory=True)
        with self.assertRaises(OSError):
            module.secure_dir(self.home)
        self.assertTrue(self.target.is_symlink())

    def test_symlink_parent_component_is_rejected(self):
        other = Path(self.temp.name) / "other"
        other.mkdir()
        (self.home / ".local").symlink_to(other, target_is_directory=True)
        with self.assertRaises(OSError):
            module.secure_dir(self.home)
        self.assertFalse((other / "state").exists())

    @unittest.skipUnless(os.environ.get("TMUX_RESURRECT_PLUGIN_SOURCE"), "upstream checkout not supplied")
    def test_actual_upstream_save_stays_inside_private_directory(self):
        plugin = Path(os.environ["TMUX_RESURRECT_PLUGIN_SOURCE"])
        tmux = shutil.which("tmux")
        self.assertIsNotNone(tmux)
        self.assertTrue((plugin / "scripts/save.sh").is_file())
        module.secure_dir(self.home)
        socket = f"resurrect-private-test-{os.getpid()}"
        wrapper_dir = Path(self.temp.name) / "bin"
        wrapper_dir.mkdir()
        wrapper = wrapper_dir / "tmux"
        wrapper.write_text(f"#!/bin/sh\nexec {shlex.quote(tmux)} -L {shlex.quote(socket)} \"$@\"\n")
        wrapper.chmod(0o755)
        env = os.environ.copy()
        env.pop("TMUX", None)
        env.update(HOME=str(self.home), PATH=f"{wrapper_dir}:{env['PATH']}")
        direct = [tmux, "-L", socket]
        try:
            subprocess.run(direct + ["-f", "/dev/null", "new-session", "-d", "-s", "fixture", "-c", str(self.home), "/bin/sleep", "120"], env=env, check=True)
            subprocess.run(direct + ["set", "-g", "@resurrect-dir", str(self.target)], env=env, check=True)
            subprocess.run(["/bin/bash", "-c", 'umask 022; exec "$1"', "save", str(plugin / "scripts/save.sh")], env=env, check=True, stdout=subprocess.DEVNULL)
            snapshots = list(self.target.glob("tmux_resurrect_*.txt"))
            self.assertEqual(len(snapshots), 1)
            self.assertEqual(stat.S_IMODE(self.target.stat().st_mode), 0o700)
            self.assertEqual(stat.S_IMODE(snapshots[0].stat().st_mode), 0o644)
            last = self.target / "last"
            self.assertTrue(last.is_symlink())
            self.assertEqual(os.readlink(last), snapshots[0].name)
        finally:
            subprocess.run(direct + ["kill-server"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)

    def test_wrong_owner_is_rejected_before_chmod(self):
        self.target.mkdir(parents=True)
        self.target.chmod(0o755)
        parent_fd = os.open(self.target.parent, module.DIR_FLAGS)
        self.addCleanup(os.close, parent_fd)
        with self.assertRaisesRegex(RuntimeError, "different owner"):
            module.open_owned_child(parent_fd, "resurrect", os.geteuid() + 1, 0o700)
        self.assertEqual(stat.S_IMODE(self.target.stat().st_mode), 0o755)


if __name__ == "__main__":
    unittest.main()
