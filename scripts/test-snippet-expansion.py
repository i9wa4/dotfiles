"""Isolated checks for snippet.zsh. Run: python3 scripts/test-snippet-expansion.py."""

import os
import pathlib
import subprocess
import tempfile
import unittest

SOURCE = pathlib.Path(__file__).resolve().parents[1] / "config/zsh/snippet.zsh"


class SnippetExpansionTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="snippet-expansion-")
        self.addCleanup(temporary.cleanup)
        self.root = pathlib.Path(temporary.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        fzf = self.bin / "fzf"
        fzf.write_text(
            "#!/bin/sh\n"
            'if [ "$FZF_FIXTURE" = cancel ]; then exit 1; fi\n'
            "printf '9\\tvp\\t(vde-layout) preset-p\\n'\n"
        )
        fzf.chmod(0o755)
        self.env = os.environ.copy()
        self.env.update(
            HOME=str(self.root),
            XDG_CONFIG_HOME=str(self.root / "config"),
            XDG_DATA_HOME=str(self.root / "data"),
            PATH=str(self.bin) + os.pathsep + self.env["PATH"],
            SOURCE=str(SOURCE),
        )

    def run_zsh(self, body, **environment):
        prelude = (
            'zle() { [[ "$1" == -N ]] || print -r -- "ZLE:$1"; }\n'
            "bindkey() { :; }\n"
            'source "$SOURCE"\n'
        )
        return subprocess.run(
            ["zsh", "-f", "-c", prelude + body],
            env=self.env | environment,
            text=True,
            check=False,
            capture_output=True,
        )

    def test_all_retained_entries_expand_to_existing_commands(self):
        commands = (
            "for input in 'll' 'aws p' 'git la' 'git lo' 'gup' "
            "'caffeinate' 'vd' 'vm' 'vp' 'vw'; do\n"
            '  LBUFFER="$input"; __snippet_expand || exit 8\n'
            '  print -r -- "$input => $LBUFFER"\n'
            "done\n"
        )
        result = self.run_zsh(commands)
        self.assertEqual(result.returncode, 0, result.stderr)
        lines = result.stdout.splitlines()
        self.assertEqual(len(lines), 10)
        self.assertTrue(lines[0].startswith("ll => "))
        self.assertIn("ls -aFlv", lines[0])
        self.assertEqual(
            lines[1], "aws p => aws --profile $(aws configure list-profiles | fzf)"
        )
        self.assertIn("git la => git log --graph --format=", lines[2])
        self.assertTrue(lines[2].endswith(" --name-status --all"))
        self.assertIn("git lo => git log --graph --format=", lines[3])
        self.assertTrue(lines[3].endswith(" --name-status"))
        self.assertEqual(
            lines[4], "gup => ghq list | ghq get --update --parallel && ghq-repo-status"
        )
        self.assertEqual(lines[5], "caffeinate => sudo pmset disablesleep")
        self.assertEqual(
            lines[6:],
            [
                "vd => vde-layout dev",
                "vm => vde-layout main",
                "vp => vde-layout preset-p",
                "vw => vde-layout preset-w",
            ],
        )

    def test_space_and_enter_keep_context_and_literal_text(self):
        result = self.run_zsh(
            "LBUFFER='git la'; __snippet_magic_space; print -r -- \"BUFFER:$LBUFFER\"\n"
            "LBUFFER='echo p'; __snippet_magic_space; print -r -- \"BUFFER:$LBUFFER\"\n"
            "LBUFFER='aws p'; __snippet_accept_line; print -r -- \"BUFFER:$LBUFFER\"\n"
            "LBUFFER='vp'; __snippet_accept_line; print -r -- \"BUFFER:$LBUFFER\"\n"
            "LBUFFER='literal '; __snippet_magic_space; "
            'print -r -- "BUFFER:$LBUFFER"\n'
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        lines = result.stdout.splitlines()
        self.assertEqual(lines[0], "ZLE:redisplay")
        self.assertTrue(lines[1].startswith("BUFFER:git log --graph --format="))
        self.assertTrue(lines[1].endswith(" --name-status --all "))
        self.assertEqual(lines[2:4], ["ZLE:self-insert", "BUFFER:echo p"])
        self.assertEqual(
            lines[4:6],
            [
                "ZLE:accept-line",
                "BUFFER:aws --profile $(aws configure list-profiles | fzf)",
            ],
        )
        self.assertEqual(lines[6:8], ["ZLE:accept-line", "BUFFER:vde-layout preset-p"])
        self.assertEqual(lines[8:10], ["ZLE:self-insert", "BUFFER:literal "])

    def test_picker_selection_and_cancel_preserve_buffer(self):
        selected = self.run_zsh(
            "LBUFFER='prefix '; __snippet_insert; print -r -- \"BUFFER:$LBUFFER\"\n",
            FZF_FIXTURE="select",
        )
        self.assertEqual(selected.returncode, 0, selected.stderr)
        self.assertEqual(
            selected.stdout.splitlines(),
            [
                "ZLE:reset-prompt",
                "BUFFER:prefix vde-layout preset-p",
            ],
        )
        cancelled = self.run_zsh(
            "LBUFFER='prefix '; __snippet_insert; print -r -- \"BUFFER:$LBUFFER\"\n",
            FZF_FIXTURE="cancel",
        )
        self.assertEqual(cancelled.returncode, 0, cancelled.stderr)
        self.assertEqual(
            cancelled.stdout.splitlines(), ["ZLE:reset-prompt", "BUFFER:prefix "]
        )


if __name__ == "__main__":
    unittest.main()
