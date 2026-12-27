package main

import (
	"encoding/json"
	"testing"
)

// Test the argument checks with a minimal policy. Nix tests the deployed list.
func TestPolicy(t *testing.T) {
	p := policy{
		Allow: []string{
			"pwd", "echo", "cat", "git status", "git log", "git diff", "git show",
			"git branch", "grep", "rg", "sort", "uniq", "panepals",
		},
		Deny: map[string]string{"git push": "push denied"},
	}
	for want, commands := range map[bool][]string{
		true: {
			"pwd", "echo 'a; b'", "cat 'a|b'", "cat .envrc .env.example token_bucket.py keybind.md",
			"git --no-pager status", "git -C /tmp log --oneline", "git --git-dir=.git branch --list",
			"git log -- push", "git diff --name-only -- .env", "git log -- .env", "git show -s HEAD -- .env",
			"git diff -- ':(literal)a.txt'", "git show HEAD:README.md", "rg foo .env.example",
			"sort -k1,1 -S 10M file", "sort --stable file", "sort -- -o", "uniq -f 1 file",
			"cat <<-EOF\n\tbody\n\tEOF", "panepals send-heredoc <<'MSG-1.2'\n$(literal) | <data>\nMSG-1.2",
		},
		false: {
			"bash -c 'pwd'", "env pwd", "A=1 pwd", "pwd >file", "cat <file", "cat $file", "cat $'.env'",
			"cat .e''nv", "cat .e\\\nnv", "cat k\\ey.txt", "cat .env.local", "cat ~/.ssh/id_ed25519",
			"cat ~/.kube/config", "cat /etc/shadow", "cat secrets.txt", "cat private_key.txt",
			"grep token src", "rg 'a|b'", "rg foo .env", "rg curl src",
			"backlog task list", "backlog task edit TASK-1", "backlog task delete",
			"git push", "git branch -D x", "git -c alias.x=show x", "git --unknown status",
			"git show HEAD:'.env'", "git show HEAD -- --stat .env", "git diff -- ':(glob)a'",
			"git log -U3 -- .env", "git diff --stat -p -- .env", "git diff --output=out",
			"sort -uo out in", "sort --comp=sh", "sort --temp=/tmp", "sort --key -- -o out",
			"sort -\\o file", "sort {-o,out}", "uniq -f 1 in out", "uniq *.txt", "uniq in${IFS}out",
			"cat <<A+B\nbody\nA+B", "cat <<EOF\n$HOME\nEOF", "cat <<'EOF'\nbody\nEOF\ncat .env",
		},
	} {
		for _, cmd := range commands {
			data, err := json.Marshal(map[string]any{"tool_input": map[string]string{"command": cmd}})
			if err != nil {
				t.Fatal(err)
			}
			stmt, raw := parse(data)
			if got := stmt != nil && p.decide(stmt, raw) == ""; got != want {
				t.Errorf("%q: allowed=%v", cmd, got)
			}
		}
	}
}
