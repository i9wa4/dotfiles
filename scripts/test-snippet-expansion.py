"""Regression check for __snippet_expand. Run: python3 scripts/test-snippet-expansion.py."""

import os
import pathlib
import subprocess
import unittest

# SNIPPET_SOURCE lets a reviewer run the same cases against an older snippet.zsh.
SOURCE = pathlib.Path(
    os.environ.get("SNIPPET_SOURCE")
    or pathlib.Path(__file__).resolve().parents[1] / "config/zsh/snippet.zsh"
)

# (LBUFFER before, return code, LBUFFER after). None means "contains check only".
CASES = (
    # Context-free keyword, any position in the line.
    ("gup", 0, "ghq list | ghq get --update --parallel && ghq-repo-status"),
    ("sudo vp", 0, "sudo vde-layout preset-p"),
    ("  vw", 0, "  vde-layout preset-w"),
    # Context keywords expand only after their command and whitespace.
    ("aws p", 0, "aws --profile $(aws configure list-profiles | fzf)"),
    ("git la", 0, None),
    ("git lo", 0, None),
    # Context mismatch: the lookup must fall through and leave the buffer alone.
    ("echo p", 1, "echo p"),
    ("p", 1, "p"),
    ("xgit la", 1, "xgit la"),
    # Not a snippet, or no keyword at the cursor.
    ("unknown", 1, "unknown"),
    ("git ", 1, "git "),
    ("", 1, ""),
)


class SnippetExpansionTest(unittest.TestCase):
    def expand(self, buffer, suffix=""):
        script = (
            f'source "{SOURCE}"\n'
            "zle() { :; }; bindkey() { :; }\n"
            'LBUFFER="$1"; __snippet_expand "$2"; rc=$?\n'
            'print -r -- "$rc"; print -r -- "$LBUFFER"\n'
        )
        result = subprocess.run(
            ["zsh", "-f", "-c", script, "zsh", buffer, suffix],
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        rc, _, after = result.stdout.rstrip("\n").partition("\n")
        return int(rc), after

    def test_expansion_matches_expected_buffer(self):
        for before, expected_rc, expected in CASES:
            with self.subTest(before=before):
                rc, after = self.expand(before)
                self.assertEqual(rc, expected_rc)
                if expected is not None:
                    self.assertEqual(after, expected)
                else:
                    self.assertTrue(after.startswith("git log --graph --format="))
                    self.assertTrue(
                        after.endswith(" --name-status --all") == (before == "git la")
                    )

    def test_ll_expands_on_any_platform(self):
        rc, after = self.expand("ll")
        self.assertEqual(rc, 0)
        self.assertIn("ls -aFlv --color=always", after)

    def test_suffix_is_appended_after_the_body(self):
        rc, after = self.expand("vm", " ")
        self.assertEqual((rc, after), (0, "vde-layout main "))

    def test_all_ten_keywords_are_registered(self):
        script = f'source "{SOURCE}"\nzle() {{ :; }}\nprint -r -- "${{(j: :)__snippet_keywords}}"\n'
        result = subprocess.run(
            ["zsh", "-f", "-c", script], text=True, capture_output=True, check=False
        )
        self.assertEqual(
            result.stdout.split(),
            ["ll", "p", "la", "lo", "gup", "caffeinate", "vd", "vm", "vp", "vw"],
        )


if __name__ == "__main__":
    unittest.main()
