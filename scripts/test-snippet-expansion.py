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

GIT_LOG = "log --graph --format="
LL = "-aFlv --color=always"  # the ls path differs per platform; the flags do not

# (LBUFFER before, return code, expected). expected is the exact LBUFFER after,
# or (prefix, contains, ending) when the body is long or platform-dependent.
CASES = (
    # Every keyword expands (context keywords are given their command).
    ("ll", 0, ("", LL, " -h")),
    ("aws p", 0, "aws --profile $(aws configure list-profiles | fzf)"),
    ("git la", 0, ("git " + GIT_LOG, GIT_LOG, " --name-status --all")),
    ("git lo", 0, ("git " + GIT_LOG, GIT_LOG, " --name-status")),
    ("gup", 0, "ghq list | ghq get --update --parallel && ghq-repo-status"),
    ("caffeinate", 0, "sudo pmset disablesleep"),
    ("vd", 0, "vde-layout dev"),
    ("vm", 0, "vde-layout main"),
    ("vp", 0, "vde-layout preset-p"),
    ("vw", 0, "vde-layout preset-w"),
    # The keyword is the last word; the text before it is kept as typed.
    ("sudo vp", 0, "sudo vde-layout preset-p"),
    ("  vw", 0, "  vde-layout preset-w"),
    ("echo ll", 0, ("echo ", LL, " -h")),
    ("echo foo; ll", 0, ("echo foo; ", LL, " -h")),
    ('echo "foo ll', 0, ('echo "foo ', LL, " -h")),
    ("git -C r lo", 0, ("git -C r " + GIT_LOG, GIT_LOG, " --name-status")),
    # Context mismatch: fall through and leave the buffer alone.
    ("echo p", 1, "echo p"),
    ("echo lo", 1, "echo lo"),
    ("p", 1, "p"),
    ("xgit la", 1, "xgit la"),
    # Not a snippet, or no keyword at the cursor.
    ("unknown", 1, "unknown"),
    ("git ", 1, "git "),
    ("gup ", 1, "gup "),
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
                if isinstance(expected, str):
                    self.assertEqual(after, expected)
                else:
                    prefix, contains, ending = expected
                    self.assertTrue(after.startswith(prefix), after)
                    self.assertIn(contains, after)
                    self.assertTrue(after.endswith(ending), after)
                    # `la` ends with --all; `lo` must not contain it at all.
                    self.assertEqual("--all" in after, ending.endswith("--all"))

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
