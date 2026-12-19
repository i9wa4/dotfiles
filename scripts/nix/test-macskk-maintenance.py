"""Exercise the dedicated macSKK entry script with stub Homebrew and dictionaries."""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("macskk-maintenance.sh")


class MacSKKTest(unittest.TestCase):
    def run_policy(self, scenario):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            brew = root / "brew"
            brew.write_text(
                f"#!{sys.executable}\n"
                + r"""
import json, os, pathlib, signal, sys
root = pathlib.Path(os.environ['TEST_ROOT'])
args = sys.argv[1:]
log = root / 'calls.jsonl'
with log.open('a') as f: f.write(json.dumps(args) + '\n')
calls = [json.loads(s) for s in log.read_text().splitlines()]
scenario = os.environ['TEST_SCENARIO']
if args == ['pin', '--cask', 'macskk']:
    count = calls.count(args)
    if scenario == 'pin-error': sys.exit(13)
    if count == 2 and 'repin-error' in scenario: sys.exit(23)
elif args == ['unpin', '--cask', 'macskk']:
    if scenario == 'unpin-error': sys.exit(11)
elif args == ['upgrade', '--cask', 'macskk']:
    if scenario.startswith('upgrade-error'): sys.exit(17)
    signals = {'term': signal.SIGTERM, 'int': signal.SIGINT, 'hup': signal.SIGHUP}
    if scenario in signals: os.kill(os.getppid(), signals[scenario])
else:
    raise AssertionError(args)
"""
            )
            brew.chmod(0o755)
            dictionaries = root / "dictionaries.sh"
            dictionaries.write_text(
                "#!/usr/bin/env bash\n"
                'printf \'[\\"dictionary\\"]\\n\' >> "$TEST_ROOT/calls.jsonl"\n'
                "if [[ $TEST_SCENARIO == dictionary-error* ]]; then exit 18; fi\n"
            )
            dictionaries.chmod(0o755)
            env = os.environ | {"TEST_ROOT": str(root), "TEST_SCENARIO": scenario}
            result = subprocess.run(
                ["bash", str(SCRIPT), "maintain", str(brew), str(dictionaries)],
                env=env,
                capture_output=True,
                text=True,
                check=False,
                timeout=10,
            )
            calls = [
                json.loads(s) for s in (root / "calls.jsonl").read_text().splitlines()
            ]
            return result, calls

    def test_maintenance_order_and_pin_recovery(self):
        for scenario, expected in (
            ("installed", 0),
            ("already-current", 0),
            ("dictionary-error", 18),
            ("upgrade-error", 17),
            ("unpin-error", 11),
            ("pin-error", 13),
            ("repin-error", 1),
            ("upgrade-error-repin-error", 17),
            ("dictionary-error-repin-error", 18),
            ("term", 143),
            ("int", 130),
            ("hup", 129),
        ):
            with self.subTest(scenario=scenario):
                result, calls = self.run_policy(scenario)
                self.assertEqual(result.returncode, expected, result.stderr)
                self.assertEqual(calls[0], ["pin", "--cask", "macskk"])
                if scenario == "pin-error":
                    self.assertEqual(len(calls), 1)
                    continue
                self.assertEqual(calls[1], ["unpin", "--cask", "macskk"])
                self.assertEqual(calls[-1], ["pin", "--cask", "macskk"])
                if scenario == "unpin-error":
                    self.assertNotIn(["upgrade", "--cask", "macskk"], calls)
                else:
                    self.assertIn(["upgrade", "--cask", "macskk"], calls)
                if scenario in (
                    "installed",
                    "already-current",
                    "dictionary-error",
                    "dictionary-error-repin-error",
                    "repin-error",
                ):
                    self.assertIn(["dictionary"], calls)
                    self.assertIn("restart your Mac manually", result.stdout)
                else:
                    self.assertNotIn(["dictionary"], calls)
                if "repin-error" in scenario:
                    self.assertIn("could not restore", result.stderr)


if __name__ == "__main__":
    unittest.main()
