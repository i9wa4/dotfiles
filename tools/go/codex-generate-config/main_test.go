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
	want := "# start\n" + base + "\n\n" + saved + "\n# end\n"
	for range 2 {
		existing = generate(base, existing, "# start", "# end")
		if existing != want {
			t.Fatalf("unexpected config:\n%s", existing)
		}
	}
}
