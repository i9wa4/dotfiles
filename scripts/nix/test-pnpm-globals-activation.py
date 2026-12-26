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

# Stub scripts need an absolute interpreter path: a build sandbox has no
# /usr/bin/env, so `#!/usr/bin/env bash` fails there with "bad interpreter".
BASH = shutil.which("bash")
if BASH is None:
    sys.exit("error: bash not found on PATH; the stub scripts need its absolute path")

# One stub serves pnpm and the guard binaries; the scenario picks its behaviour.
# @BASH@ is replaced with the absolute bash path when the stub is written.
STUB = r"""#!@BASH@
set -eu
tool=${TOOL_NAME:-$(basename "$0")}
printf '%s %s\n' "$tool" "$*" >>"$TEST_ROOT/calls.log"
bin="$HOME/.local/bin"
# A shebang script sees its own path as $0, so wrappers pass the tool name in.
make_tool() {
  printf '#!@BASH@\nTOOL_NAME=%s exec "%s" "$@"\n' "$1" "$TEST_ROOT/stub" >"$bin/$1"
  chmod +x "$bin/$1"
}
case "$tool" in
pnpm)
  case "$1" in
  config) exit 0 ;;
  list)
    echo '[{"dependencies":{"@aikidosec/safe-chain":{},"cf":{},"vde-layout":{},"vde-monitor":{},"other":{}}}]'
    ;;
  add)
    case "$SCENARIO" in
    registry-failure) echo "ERR_PNPM_FETCH_404" >&2; exit 1 ;;
    child-exit-3) exit 3 ;;
    guard-missing) exit 0 ;; # install "succeeds" but installs no binaries
    *)
      make_tool safe-chain
      [ "$SCENARIO" = "aikido-missing" ] || make_tool aikido-pnpm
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
  exit 0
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
        stub.write_text(STUB.replace("@BASH@", BASH))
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

    def preinstall_safe_chain(self):
        """Leave a safe-chain shim from an earlier switch in ~/.local/bin."""
        shim = self.home / ".local/bin/safe-chain"
        shim.write_text(
            f'#!{BASH}\nTOOL_NAME=safe-chain exec "{self.root}/stub" "$@"\n'
        )
        shim.chmod(0o755)

    def reset_home(self):
        shutil.rmtree(self.home / ".local/bin", ignore_errors=True)
        (self.home / ".local/bin").mkdir(parents=True)
        (self.root / "calls.log").unlink(missing_ok=True)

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
        self.assertCountEqual(
            [c for c in self.calls() if c.startswith("aikido-pnpm")],
            [
                f"aikido-pnpm remove -g {pkg}"
                for pkg in ("cf", "vde-layout", "vde-monitor")
            ],
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(SENTINEL, result.stdout)
        self.assertNotIn(WARNING, result.stderr)
        self.assertNotIn(GUARD_ERROR, result.stderr)

    def test_first_install_without_network_fails_activation(self):
        # safe-chain was never installed and the add fails: the guard is missing.
        result = self.run_activation("registry-failure")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn(SENTINEL, result.stdout)
        self.assertIn(GUARD_ERROR, result.stderr)
        self.assertIn("failed and no", result.stderr)
        self.assertNotIn(WARNING, result.stderr)
        adds = [c for c in self.calls() if c.startswith("pnpm add")]
        self.assertEqual(adds, ["pnpm add -g @aikidosec/safe-chain"])
        self.assertFalse(any(c.startswith("aikido-pnpm") for c in self.calls()))

    def test_failed_update_with_installed_safe_chain_stops_script_and_warns(self):
        for scenario in ("registry-failure", "child-exit-3"):
            with self.subTest(scenario=scenario):
                self.reset_home()
                self.preinstall_safe_chain()
                result = self.run_activation(scenario)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(SENTINEL, result.stdout)
                self.assertIn(
                    f"{WARNING} (exit 1); activation continues", result.stderr
                )
                self.assertNotIn(GUARD_ERROR, result.stderr)
                # The script stopped: no further pnpm or guarded calls.
                adds = [c for c in self.calls() if c.startswith("pnpm add")]
                self.assertEqual(adds, ["pnpm add -g @aikidosec/safe-chain"])
                self.assertFalse(any(c.startswith("aikido-pnpm") for c in self.calls()))

    def test_safe_chain_present_but_aikido_pnpm_missing_fails_activation(self):
        result = self.run_activation("aikido-missing")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn(SENTINEL, result.stdout)
        self.assertIn(GUARD_ERROR, result.stderr)
        self.assertNotIn(WARNING, result.stderr)
        self.assertFalse(any(c.startswith("aikido-pnpm") for c in self.calls()))

    def test_guarded_remove_failure_warns_and_continues(self):
        result = self.run_activation("guarded-registry-failure")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(SENTINEL, result.stdout)
        self.assertIn(f"{WARNING} (exit 1); activation continues", result.stderr)

    def test_child_exit_3_is_not_mistaken_for_a_missing_guard(self):
        # The guarded removal (aikido-pnpm) exiting 3 on its own is an ordinary
        # failure: the trap reports it as exit 1, so activation only warns.
        result = self.run_activation("guarded-exit-3")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(SENTINEL, result.stdout)
        self.assertIn(f"{WARNING} (exit 1); activation continues", result.stderr)
        self.assertNotIn(GUARD_ERROR, result.stderr)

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
        for scenario, preinstalled, expected in (
            ("guard-missing", False, 3),
            ("registry-failure", False, 3),
            ("aikido-missing", False, 3),
            ("registry-failure", True, 1),
            ("child-exit-3", True, 1),
            ("guarded-exit-3", False, 1),
            ("guarded-registry-failure", False, 1),
            ("success", False, 0),
        ):
            with self.subTest(scenario=scenario, preinstalled=preinstalled):
                self.reset_home()
                if preinstalled:
                    self.preinstall_safe_chain()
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
