"""Filesystem-only checks for the tmux-resurrect save directory guard."""

import importlib.util
import os
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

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

    def test_writable_ancestor_is_rejected_before_save_dir_setup(self):
        for component in ("home", ".local", "state", "tmux"):
            with self.subTest(component=component):
                home = Path(self.temp.name) / f"home-{component}"
                home.mkdir(mode=0o750)
                ancestor = home
                if component != "home":
                    ancestor = home / ".local/state/tmux"
                    ancestor.mkdir(parents=True)
                    if component != "tmux":
                        ancestor = home / (
                            ".local" if component == ".local" else ".local/state"
                        )
                ancestor.chmod(0o775)
                target = home / ".local/state/tmux/resurrect"
                with self.assertRaisesRegex(
                    RuntimeError, "writable by others"
                ) as raised:
                    module.secure_dir(home)
                # The message names the offending directory, its mode and the fix.
                message = str(raised.exception)
                self.assertIn(shlex.quote(str(ancestor)), message)
                self.assertIn("mode 0775", message)
                self.assertIn(f"chmod go-w {shlex.quote(str(ancestor))}", message)
                self.assertFalse(target.exists())
                self.assertEqual(stat.S_IMODE(ancestor.stat().st_mode), 0o775)

    def test_directories_created_under_umask_002_are_not_group_writable(self):
        old = os.umask(0o002)
        try:
            module.secure_dir(self.home)
        finally:
            os.umask(old)
        for relative in (".local", ".local/state", ".local/state/tmux"):
            mode = stat.S_IMODE((self.home / relative).stat().st_mode)
            self.assertEqual(mode & 0o022, 0, f"{relative} is {mode:04o}")
        self.assertEqual(stat.S_IMODE(self.target.stat().st_mode), 0o700)

    @unittest.skipUnless(sys.platform == "darwin", "macOS ACL semantics")
    def test_ancestor_acl_grant_is_rejected_without_mutation(self):
        ancestor = self.home / ".local/state/tmux"
        ancestor.mkdir(parents=True)
        deny = "group:everyone deny delete"
        grant = "group:staff allow add_file,delete_child,search"
        subprocess.run(("/bin/chmod", "+a", deny, str(ancestor)), check=True)
        self.addCleanup(subprocess.run, ("/bin/chmod", "-N", str(ancestor)), check=True)
        subprocess.run(("/bin/chmod", "+a", grant, str(ancestor)), check=True)
        with self.assertRaisesRegex(RuntimeError, "ancestor has an ACL grant"):
            module.secure_dir(self.home)
        self.assertFalse(self.target.exists())
        acl_listing = subprocess.check_output(
            ("/bin/ls", "-lde", str(ancestor)), text=True
        )
        self.assertIn("group:staff allow", acl_listing)
        self.assertIn("delete_child", acl_listing)

    @unittest.skipUnless(sys.platform == "darwin", "macOS ACL semantics")
    def test_deny_only_home_acl_does_not_block_setup(self):
        deny = "group:everyone deny delete"
        subprocess.run(("/bin/chmod", "+a", deny, str(self.home)), check=True)
        self.addCleanup(
            subprocess.run, ("/bin/chmod", "-N", str(self.home)), check=True
        )
        self.assertEqual(module.secure_dir(self.home), self.target)
        self.assertIn(
            deny,
            subprocess.check_output(("/bin/ls", "-lde", str(self.home)), text=True),
        )
        self.assertEqual(stat.S_IMODE(self.target.stat().st_mode), 0o700)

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
        self.assertEqual(stat.S_IMODE(snapshot.stat().st_mode), 0o600)

    @unittest.skipUnless(sys.platform == "darwin", "macOS ACL semantics")
    def test_existing_acl_grant_is_removed(self):
        self.target.mkdir(parents=True)
        self.target.chmod(0o755)
        subprocess.run(
            ("/bin/chmod", "+a", "group:staff allow list,search", str(self.target)),
            check=True,
        )
        before = subprocess.check_output(("/bin/ls", "-lde", str(self.target)))
        self.assertIn(b"group:staff allow list,search", before)
        module.secure_dir(self.home)
        after = subprocess.check_output(("/bin/ls", "-lde", str(self.target)))
        self.assertNotIn(b"group:staff allow list,search", after)
        self.assertEqual(stat.S_IMODE(self.target.stat().st_mode), 0o700)

    @unittest.skipUnless(sys.platform == "darwin", "macOS ACL semantics")
    def test_existing_snapshot_acl_grant_is_removed(self):
        self.target.mkdir(parents=True)
        snapshot = self.target / "tmux_resurrect_fixture.txt"
        snapshot.touch(mode=0o644)
        subprocess.run(
            ("/bin/chmod", "+a", "group:staff allow read", str(snapshot)),
            check=True,
        )
        self.assertIn(
            b"group:staff allow read",
            subprocess.check_output(("/bin/ls", "-le", str(snapshot))),
        )
        module.secure_dir(self.home)
        self.assertNotIn(
            b"group:staff allow read",
            subprocess.check_output(("/bin/ls", "-le", str(snapshot))),
        )
        self.assertEqual(stat.S_IMODE(snapshot.stat().st_mode), 0o600)

    def test_special_snapshot_file_is_rejected_without_blocking(self):
        self.target.mkdir(parents=True)
        os.mkfifo(self.target / "tmux_resurrect_pipe.txt")
        with self.assertRaisesRegex(RuntimeError, "not an owned regular file"):
            module.secure_dir(self.home)
        self.assertEqual(stat.S_IMODE(self.target.stat().st_mode), 0o700)

    def test_snapshot_symlink_is_rejected_without_changing_target(self):
        self.target.mkdir(parents=True)
        outside = Path(self.temp.name) / "outside"
        outside.touch(mode=0o644)
        outside.chmod(0o644)
        (self.target / "tmux_resurrect_link.txt").symlink_to(outside)
        with self.assertRaises(OSError):
            module.secure_dir(self.home)
        self.assertEqual(stat.S_IMODE(outside.stat().st_mode), 0o644)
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

    @unittest.skipUnless(sys.platform == "darwin", "macOS ACL semantics")
    def test_fd_acl_directory_resists_ancestor_swap(self):
        self.target.mkdir(parents=True)
        decoy = self.target.parent / "decoy"
        decoy.mkdir()
        hidden = self.target.parent / "hidden"
        grant = "group:staff allow list,search"
        for path in (self.target, decoy):
            subprocess.run(("/bin/chmod", "+a", grant, str(path)), check=True)

        def swap(action):
            self.target.rename(hidden)
            decoy.rename(self.target)
            try:
                action()
            finally:
                self.target.rename(decoy)
                hidden.rename(self.target)

        # A pathname ACL clear targets the swapped-in decoy and misses the
        # opened directory even if the original path is restored afterward.
        swap(lambda: subprocess.run(("/bin/chmod", "-N", str(self.target)), check=True))
        self.assertIn(
            grant,
            subprocess.check_output(("/bin/ls", "-lde", str(self.target)), text=True),
        )
        subprocess.run(("/bin/chmod", "+a", grant, str(decoy)), check=True)
        original_inode = self.target.stat().st_ino
        clear = module.clear_acl_fd

        def swapped_clear(fd):
            if os.fstat(fd).st_ino == original_inode:
                swap(lambda: clear(fd))
            else:
                clear(fd)

        with mock.patch.object(module, "clear_acl_fd", side_effect=swapped_clear):
            module.secure_dir(self.home)
        self.assertNotIn(
            grant,
            subprocess.check_output(("/bin/ls", "-lde", str(self.target)), text=True),
        )
        self.assertIn(
            grant, subprocess.check_output(("/bin/ls", "-lde", str(decoy)), text=True)
        )
        self.assertEqual(stat.S_IMODE(self.target.stat().st_mode), 0o700)

    @unittest.skipUnless(sys.platform == "darwin", "macOS ACL semantics")
    def test_fd_acl_snapshot_resists_ancestor_swap(self):
        self.target.mkdir(parents=True)
        name = "tmux_resurrect_fixture.txt"
        snapshot = self.target / name
        snapshot.touch(mode=0o644)
        decoy = self.target.parent / "decoy"
        decoy.mkdir()
        decoy_snapshot = decoy / name
        decoy_snapshot.touch(mode=0o644)
        hidden = self.target.parent / "hidden"
        grant = "group:staff allow read"
        for path in (snapshot, decoy_snapshot):
            subprocess.run(("/bin/chmod", "+a", grant, str(path)), check=True)

        def swap(action):
            self.target.rename(hidden)
            decoy.rename(self.target)
            try:
                action()
            finally:
                self.target.rename(decoy)
                hidden.rename(self.target)

        swap(
            lambda: subprocess.run(
                ("/bin/chmod", "-N", str(self.target / name)), check=True
            )
        )
        self.assertIn(
            grant, subprocess.check_output(("/bin/ls", "-le", str(snapshot)), text=True)
        )
        subprocess.run(("/bin/chmod", "+a", grant, str(decoy_snapshot)), check=True)
        original_inode = snapshot.stat().st_ino
        clear = module.clear_acl_fd

        def swapped_clear(fd):
            if os.fstat(fd).st_ino == original_inode:
                swap(lambda: clear(fd))
            else:
                clear(fd)

        with mock.patch.object(module, "clear_acl_fd", side_effect=swapped_clear):
            module.secure_dir(self.home)
        self.assertNotIn(
            grant, subprocess.check_output(("/bin/ls", "-le", str(snapshot)), text=True)
        )
        self.assertIn(
            grant,
            subprocess.check_output(("/bin/ls", "-le", str(decoy_snapshot)), text=True),
        )
        self.assertEqual(stat.S_IMODE(snapshot.stat().st_mode), 0o600)

    def test_failed_post_save_chmod_removes_new_snapshot(self):
        module.secure_dir(self.home)
        snapshot = self.target / "tmux_resurrect_fixture.txt"
        snapshot.write_text("private pane command")
        snapshot.chmod(0o644)
        config = Path(__file__).parents[2] / "config/tmux/tmux.conf"
        hook_line = next(
            line
            for line in config.read_text().splitlines()
            if line.startswith("set -g @resurrect-hook-post-save-layout ")
        )
        hook = shlex.split(hook_line)[-1]
        needle = '/bin/chmod 600 "$1"'
        self.assertEqual(hook.count(needle), 1)
        failed_hook = hook.replace(needle, '/usr/bin/false "$1"')
        result = subprocess.run(
            ("/bin/bash", "-c", f"{failed_hook} {shlex.quote(str(snapshot))}"),
            check=False,
        )
        self.assertEqual(result.returncode, 1)
        self.assertFalse(snapshot.exists())

    @unittest.skipUnless(
        os.environ.get("TMUX_RESURRECT_PLUGIN_SOURCE"), "upstream checkout not supplied"
    )
    def test_actual_upstream_save_stays_inside_private_directory(self):
        plugin = Path(os.environ["TMUX_RESURRECT_PLUGIN_SOURCE"])
        tmux = shutil.which("tmux")
        self.assertIsNotNone(tmux)
        self.assertTrue((plugin / "scripts/save.sh").is_file())
        module.secure_dir(self.home)
        config = Path(__file__).parents[2] / "config/tmux/tmux.conf"
        hook_line = next(
            line
            for line in config.read_text().splitlines()
            if line.startswith("set -g @resurrect-hook-post-save-layout ")
        )
        hook = shlex.split(hook_line)[-1]
        socket = f"resurrect-private-test-{os.getpid()}"
        wrapper_dir = Path(self.temp.name) / "bin"
        wrapper_dir.mkdir()
        wrapper = wrapper_dir / "tmux"
        wrapper.write_text(
            f'#!/bin/sh\nexec {shlex.quote(tmux)} -L {shlex.quote(socket)} "$@"\n'
        )
        wrapper.chmod(0o755)
        env = os.environ.copy()
        env.pop("TMUX", None)
        env.update(HOME=str(self.home), PATH=f"{wrapper_dir}:{env['PATH']}")
        direct = [tmux, "-L", socket]
        try:
            subprocess.run(
                direct
                + [
                    "-f",
                    "/dev/null",
                    "new-session",
                    "-d",
                    "-s",
                    "fixture",
                    "-c",
                    str(self.home),
                    "/bin/sleep",
                    "120",
                ],
                env=env,
                check=True,
            )
            subprocess.run(
                direct + ["set", "-g", "@resurrect-dir", str(self.target)],
                env=env,
                check=True,
            )
            subprocess.run(
                direct + ["set", "-g", "@resurrect-hook-post-save-layout", hook],
                env=env,
                check=True,
            )
            subprocess.run(
                [
                    "/bin/bash",
                    "-c",
                    'umask 022; exec "$1" quiet',
                    "save",
                    str(plugin / "scripts/save.sh"),
                ],
                env=env,
                check=True,
                stdout=subprocess.DEVNULL,
            )
            snapshots = list(self.target.glob("tmux_resurrect_*.txt"))
            self.assertEqual(len(snapshots), 1)
            self.assertEqual(stat.S_IMODE(self.target.stat().st_mode), 0o700)
            self.assertEqual(stat.S_IMODE(snapshots[0].stat().st_mode), 0o600)
            last = self.target / "last"
            self.assertTrue(last.is_symlink())
            self.assertEqual(os.readlink(last), snapshots[0].name)
        finally:
            subprocess.run(
                direct + ["kill-server"],
                env=env,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                check=False,
            )

    def test_wrong_owner_snapshot_is_rejected_without_chmod(self):
        self.target.mkdir(parents=True)
        snapshot = self.target / "tmux_resurrect_fixture.txt"
        snapshot.touch(mode=0o644)
        snapshot.chmod(0o644)
        directory_fd = os.open(self.target, module.DIR_FLAGS)
        self.addCleanup(os.close, directory_fd)
        with self.assertRaisesRegex(RuntimeError, "not an owned regular file"):
            module.tighten_snapshot(directory_fd, snapshot.name, os.geteuid() + 1)
        self.assertEqual(stat.S_IMODE(snapshot.stat().st_mode), 0o644)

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
