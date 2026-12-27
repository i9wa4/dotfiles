package main

import "testing"

func TestGeneratePreservesCodexDecisions(t *testing.T) {
	const base = `model = "new"`
	const saved = `[projects."/home/user/ghq/repo"]
trust_level = "untrusted"

[projects."/tmp/worktree"]
trust_level = "trusted"

[projects."/home/user/ghq/other"]
sandbox_mode = "read-only"

[hooks.state."check-bash"]
enabled = false
trusted_hash = "abc"`
	existing := "model = \"old\"\n" + saved + "\n[obsolete]\nactive = true\n"
	want := "# BEGIN DOTFILES NIX MANAGED CODEX CONFIG\n" + base + "\n\n" + saved + "\n# END DOTFILES NIX MANAGED CODEX CONFIG\n"
	for range 2 {
		existing = generate(base, existing)
		if existing != want {
			t.Fatalf("unexpected config:\n%s", existing)
		}
	}
}
