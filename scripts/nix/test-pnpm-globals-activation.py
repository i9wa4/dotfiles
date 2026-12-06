"""Run the rendered pnpm activation step under `bash -eu -o pipefail` with stub tools.

Contract under test (see scripts/nix/home-manager-pnpm-globals.sh and
nix/home-manager/modules/pnpm.nix):
  - a missing security guard (safe-chain / aikido-pnpm) fails activation, and no
    install runs before the guard check;
  - any other failure (registry/network, or a child command that happens to exit 3)
    only warns and activation reaches the next step;
  - success is silent and reaches the next step.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ACTIVATION = ""
SCRIPT = Path()
JQ = ""
SENTINEL = "NEXT_ACTIVATION_STEP_REACHED"
WARNING = "warning: pnpm globals step failed"
GUARD_ERROR = "error: pnpm security guard missing; failing activation"

# One stub serves pnpm and the guard binaries; the scenario picks its behaviour.
STUB = r"""#!/usr/bin/env bash
set -eu
tool=${TOOL_NAME:-$(basename "$0")}
printf '%s %s\n' "$tool" "$*" >>"$TEST_ROOT/calls.log"
bin="$HOME/.local/bin"
# A shebang script sees its own path as $0, so wrappers pass the tool name in.
make_tool() {
  printf '#!/usr/bin/env bash\nTOOL_NAME=%s exec "%s" "$@"\n' "$1" "$TEST_ROOT/stub" >"$bin/$1"
  chmod +x "$bin/$1"
}
case "$tool" in
pnpm)
  case "$1" in
  config) exit 0 ;;
  list)
    if [ "$SCENARIO" = "success" ]; then
      echo '[{"dependencies":{"@aikidosec/safe-chain":{},"vde-layout":{},"vde-monitor":{}}}]'
    else
      echo '[{"dependencies":{"@aikidosec/safe-chain":{}}}]'
    fi
    ;;
  outdated) echo '[]' ;;
  add)
    case "$SCENARIO" in
    registry-failure) echo "ERR_PNPM_FETCH_404" >&2; exit 1 ;;
    child-exit-3) exit 3 ;;
    guard-missing) exit 0 ;; # install "succeeds" but installs no binaries
    *)
      make_tool safe-chain
      make_tool aikido-pnpm
      ;;
    esac
    ;;
  *) exit 0 ;;
  esac
  ;;
safe-chain) mkdir -p "$HOME/.safe-chain/scripts"; : >"$HOME/.safe-chain/scripts/init-posix.sh" ;;
aikido-pnpm)
  [ "$SCENARIO" = "guarded-exit-3" ] && exit 3
  [ "$SCENARIO" = "guarded-registry-failure" ] && exit 1
  make_tool vde-layout
  make_tool vde-monitor
  make_tool vde-monitor-hook
  ;;
esac
"""


class PnpmActivationTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.home = self.root / "home"
        (self.home / ".local/bin").mkdir(parents=True)
        tools = self.root / "tools"
        tools.mkdir()
        stub = self.root / "stub"
        stub.write_text(STUB)
        stub.chmod(0o755)
        for name in ("pnpm", "node"):
            (tools / name).symlink_to(stub)
        source = ACTIVATION
        source, bash_count = re.subn(
            r"/nix/store/[^\s/]+/bin/bash\b", shutil.which("bash"), source
        )
        source, script_count = re.subn(
            r"/nix/store/[^\s]+home-manager-pnpm-globals\.sh", str(SCRIPT), source
        )
        for var, value in (
            ("DOTFILES_HOME_DIR", self.home),
            ("DOTFILES_JQ", JQ),
            ("DOTFILES_NODE", tools / "node"),
            ("DOTFILES_PNPM", tools / "pnpm"),
        ):
            source, count = re.subn(rf"{var}=\S+", f"{var}={value}", source)
            self.assertEqual(count, 1, f"{var} assignment not found in rendering")
        self.assertEqual(
            (bash_count, script_count),
            (1, 1),
            "rendered tool boundaries changed; review the fixture",
        )
        self.script = self.root / "activation.sh"
        self.script.write_text(source + f"\necho {SENTINEL}\n")

    def run_activation(self, scenario):
        env = {
            "PATH": os.environ["PATH"],
            "HOME": str(self.home),
            "TEST_ROOT": str(self.root),
            "SCENARIO": scenario,
        }
        return subprocess.run(
            [shutil.which("bash"), "-eu", "-o", "pipefail", str(self.script)],
            env=env,
            capture_output=True,
            text=True,
            timeout=30,
            check=False,
        )

    def calls(self):
        log = self.root / "calls.log"
        return log.read_text().splitlines() if log.exists() else []

    def test_success_is_silent_and_reaches_next_step(self):
        result = self.run_activation("success")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(SENTINEL, result.stdout)
        self.assertNotIn(WARNING, result.stderr)
        self.assertNotIn(GUARD_ERROR, result.stderr)

    def test_registry_failure_warns_with_exit_code_and_continues(self):
        result = self.run_activation("registry-failure")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(SENTINEL, result.stdout)
        self.assertIn(f"{WARNING} (exit 1); activation continues", result.stderr)
        self.assertNotIn(GUARD_ERROR, result.stderr)

    def test_guarded_install_failure_warns_and_continues(self):
        result = self.run_activation("guarded-registry-failure")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(SENTINEL, result.stdout)
        self.assertIn(f"{WARNING} (exit 1); activation continues", result.stderr)

    def test_child_exit_3_is_not_mistaken_for_a_missing_guard(self):
        for scenario in ("child-exit-3", "guarded-exit-3"):
            with self.subTest(scenario=scenario):
                result = self.run_activation(scenario)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(SENTINEL, result.stdout)
                self.assertIn(
                    f"{WARNING} (exit 1); activation continues", result.stderr
                )
                self.assertNotIn(GUARD_ERROR, result.stderr)
                shutil.rmtree(self.home / ".local/bin")
                (self.home / ".local/bin").mkdir(parents=True)
                (self.root / "calls.log").unlink(missing_ok=True)

    def test_missing_guard_fails_activation_and_installs_nothing(self):
        result = self.run_activation("guard-missing")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn(SENTINEL, result.stdout)
        self.assertIn(GUARD_ERROR, result.stderr)
        self.assertNotIn(WARNING, result.stderr)
        adds = [c for c in self.calls() if c.startswith("pnpm add")]
        self.assertEqual(adds, ["pnpm add -g @aikidosec/safe-chain"])
        self.assertFalse(any(c.startswith("aikido-pnpm") for c in self.calls()))

    def test_script_alone_exits_3_only_for_a_missing_guard(self):
        base = {
            "PATH": os.environ["PATH"],
            "HOME": str(self.home),
            "TEST_ROOT": str(self.root),
            "DOTFILES_HOME_DIR": str(self.home),
            "DOTFILES_JQ": JQ,
            "DOTFILES_NODE": str(self.root / "tools/node"),
            "DOTFILES_PNPM": str(self.root / "tools/pnpm"),
            "DOTFILES_PNPM_MINIMUM_RELEASE_AGE_HOURS": "72",
            "DOTFILES_PNPM_MINIMUM_RELEASE_AGE_MINUTES": "4320",
        }
        for scenario, expected in (
            ("guard-missing", 3),
            ("child-exit-3", 1),
            ("registry-failure", 1),
            ("success", 0),
        ):
            with self.subTest(scenario=scenario):
                shutil.rmtree(self.home / ".local/bin", ignore_errors=True)
                (self.home / ".local/bin").mkdir(parents=True)
                result = subprocess.run(
                    [shutil.which("bash"), str(SCRIPT)],
                    env=base | {"SCENARIO": scenario},
                    capture_output=True,
                    text=True,
                    timeout=30,
                    check=False,
                )
                self.assertEqual(result.returncode, expected, result.stderr)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--activation", type=Path, required=True)
    parser.add_argument("--script", type=Path, required=True)
    parser.add_argument("--jq", required=True)
    options, remaining = parser.parse_known_args()
    ACTIVATION = options.activation.read_text()
    SCRIPT = options.script.resolve()
    JQ = options.jq
    unittest.main(argv=[sys.argv[0], *remaining])
