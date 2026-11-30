"""Isolated PID ownership checks for git-locks; never touches a real checkout."""

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "bin" / "git-locks"


class GitLocksPidTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="git-locks-test-")
        self.addCleanup(self.temporary.cleanup)
        self.repo = Path(self.temporary.name) / "repo"
        self.repo.mkdir()
        subprocess.run([shutil.which("git"), "init", "-q", str(self.repo)], check=True)
        self.git_dir = self.repo / ".git"
        self.lock("index", "123456")
        self.lock("config", "123457")
        self.lock("shallow", "invalid")
        self.lock("packed-refs", None)

        # Bash reads BASH_ENV before the script. Stub only these synthetic PIDs.
        bash_env = Path(self.temporary.name) / "bash-env"
        bash_env.write_text(
            "kill() {\n"
            "  if [[ $1 == -0 && $2 == 123456 ]]; then\n"
            '    printf "Operation not permitted\\n" >&2; return 1\n'
            "  fi\n"
            "  if [[ $1 == -0 && $2 == 123457 ]]; then\n"
            '    printf "No such process\\n" >&2; return 1\n'
            "  fi\n"
            '  builtin kill "$@"\n'
            "}\n"
        )
        self.env = os.environ.copy()
        self.env["BASH_ENV"] = str(bash_env)

    def lock(self, name, pid):
        (self.git_dir / f"{name}.lock").write_text("lock\n")
        if pid is not None:
            (self.git_dir / f"{name}~pid.lock").write_text(f"pid {pid}\n")

    def run_locks(self, *flags):
        result = subprocess.run(
            [str(SCRIPT), "--repo", str(self.repo), "--min-age", "0", *flags],
            env=self.env,
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout

    def test_unverified_pid_stays_while_invalid_sidecars_need_explicit_cleanup(self):
        report = self.run_locks()
        self.assertIn("unknown:pid-unverified", report)
        self.assertIn("stale:pid-not-running", report)
        self.assertIn("unknown:bad-pid-file", report)
        self.assertIn("unknown:no-pid-file", report)
        for name in ("index", "config", "shallow", "packed-refs"):
            self.assertTrue((self.git_dir / f"{name}.lock").exists())

        self.run_locks("--clean-stale")
        self.assertTrue((self.git_dir / "index.lock").exists())
        self.assertTrue((self.git_dir / "index~pid.lock").exists())
        self.assertFalse((self.git_dir / "config.lock").exists())
        self.assertFalse((self.git_dir / "config~pid.lock").exists())

        explicit = self.run_locks("--clean-unknown")
        protected = next(line for line in explicit.splitlines() if "index.lock" in line)
        self.assertTrue(protected.endswith("kept"), protected)
        self.assertTrue((self.git_dir / "index.lock").exists())
        self.assertTrue((self.git_dir / "index~pid.lock").exists())
        self.assertFalse((self.git_dir / "shallow.lock").exists())
        self.assertFalse((self.git_dir / "shallow~pid.lock").exists())
        self.assertFalse((self.git_dir / "packed-refs.lock").exists())


if __name__ == "__main__":
    unittest.main()
