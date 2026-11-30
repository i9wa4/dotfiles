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

        # Bash reads BASH_ENV before the script. Stub only these synthetic PIDs.
        bash_env = Path(self.temporary.name) / "bash-env"
        bash_env.write_text(
            'kill() {\n'
            '  if [[ $1 == -0 && $2 == 123456 ]]; then\n'
            '    printf "Operation not permitted\\n" >&2; return 1\n'
            '  fi\n'
            '  if [[ $1 == -0 && $2 == 123457 ]]; then\n'
            '    printf "No such process\\n" >&2; return 1\n'
            '  fi\n'
            '  builtin kill "$@"\n'
            '}\n'
        )
        self.env = os.environ.copy()
        self.env["BASH_ENV"] = str(bash_env)

    def lock(self, name, pid):
        (self.git_dir / f"{name}.lock").write_text("lock\n")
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

    def test_permission_denial_is_unknown_and_stale_cleanup_retains_it(self):
        report = self.run_locks()
        self.assertIn("unknown:pid-unverified", report)
        self.assertIn("stale:pid-not-running", report)
        for name in ("index", "config"):
            self.assertTrue((self.git_dir / f"{name}.lock").exists())

        self.run_locks("--clean-stale")
        self.assertTrue((self.git_dir / "index.lock").exists())
        self.assertTrue((self.git_dir / "index~pid.lock").exists())
        self.assertFalse((self.git_dir / "config.lock").exists())
        self.assertFalse((self.git_dir / "config~pid.lock").exists())

        self.run_locks("--clean-unknown")
        self.assertFalse((self.git_dir / "index.lock").exists())
        self.assertFalse((self.git_dir / "index~pid.lock").exists())


if __name__ == "__main__":
    unittest.main()
