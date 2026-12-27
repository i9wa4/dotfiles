package main

import (
	"fmt"
	"testing"
)

func TestCommands(t *testing.T) {
	for want, commands := range map[bool][]string{
		true: {
			"pwd", "git status", "rg 'a|b'", "echo 'x && y'",
			"cat <<<word", "cat <<END\nEND\n", "cat <<-END\n\tbody\n\tEND\n",
			"ls\n", "panepals send-heredoc <<'BODY'\na | b; $(date)\nBODY\n",
		},
		false: {
			"", "# comment", "x=1", "pwd && ls", "pwd || ls", "pwd | cat",
			"pwd; ls", "pwd\nls", "pwd &", "pwd;", "! pwd", "(pwd)", "{ pwd; }", "ls '",
			"echo $(date)", "echo `date`", "echo \"$(date)\"", "x=$(pwd) ls",
			"cat <(pwd)", "cat > >(wc)", "cat <<END\n$(date)\nEND\n", "cat <<END\nmissing",
			"cat <<END", "cat <<-'END'\nmissing\n", "cat <<A <<B\nA\nmissing\n",
		},
	} {
		for _, command := range commands {
			input := fmt.Appendf(nil, `{"tool_input":{"command":%q}}`, command)
			if stmt, _ := parse(input); (stmt != nil) != want {
				t.Errorf("command %q: want %t", command, want)
			}
		}
	}
}

func TestInvalidEvent(t *testing.T) {
	for _, input := range []string{"", "{", "{}", "{}{}", `{"tool_input":{"command":false}}`, `{"tool_input":{"command":"pwd\u0000"}}`} {
		if stmt, _ := parse([]byte(input)); stmt != nil {
			t.Errorf("accepted %q", input)
		}
	}
}
