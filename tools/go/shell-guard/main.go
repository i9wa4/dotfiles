// Command shell-guard checks a direct Bash tool call. It never runs the input.
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"unicode/utf8"

	"mvdan.cc/sh/v3/syntax"
)

type policy struct {
	Allow []string
	Deny  map[string]string
}

func parse(input []byte) (*syntax.Stmt, string) {
	var event struct {
		ToolInput struct {
			Command string `json:"command"`
		} `json:"tool_input"`
	}
	if !utf8.Valid(input) || json.Unmarshal(input, &event) != nil {
		return nil, ""
	}
	raw := event.ToolInput.Command
	if strings.ContainsRune(raw, 0) {
		return nil, ""
	}
	f, err := syntax.NewParser(syntax.Variant(syntax.LangBash)).Parse(strings.NewReader(raw), "")
	if err != nil || len(f.Stmts) != 1 {
		return nil, raw
	}
	stmt := f.Stmts[0]
	call, ok := stmt.Cmd.(*syntax.CallExpr)
	if !ok || len(call.Args) == 0 || stmt.Background || stmt.Negated || stmt.Semicolon.IsValid() {
		return nil, raw
	}
	simple := true
	syntax.Walk(stmt, func(node syntax.Node) bool {
		switch n := node.(type) {
		case *syntax.Redirect:
			if (n.Op == syntax.Hdoc || n.Op == syntax.DashHdoc) && !n.ClosePos.IsValid() {
				simple = false
			}
		case *syntax.CmdSubst, *syntax.ProcSubst:
			simple = false
		}
		return simple
	})
	if !simple {
		return nil, raw
	}
	return stmt, raw
}

// Read literal arguments without evaluating shell expressions.
func literal(parts []syntax.WordPart, quoted bool) (string, bool) {
	var b strings.Builder
	for _, part := range parts {
		switch x := part.(type) {
		case *syntax.Lit:
			s := x.Value
			for i := 0; i < len(s); i++ {
				if s[i] == '\\' && i+1 < len(s) && (!quoted || strings.ContainsRune("\\\"$\x60\n", rune(s[i+1]))) {
					i++
					if s[i] == '\n' {
						continue
					}
				}
				b.WriteByte(s[i])
			}
		case *syntax.SglQuoted:
			if x.Dollar {
				return "", false
			}
			b.WriteString(x.Value)
		case *syntax.DblQuoted:
			v, ok := literal(x.Parts, true)
			if x.Dollar || !ok {
				return "", false
			}
			b.WriteString(v)
		default:
			return "", false
		}
	}
	return b.String(), true
}

var delimiter = regexp.MustCompile(`^([A-Za-z0-9_.-]+|'[A-Za-z0-9_.-]+'|"[A-Za-z0-9_.-]+"|\\[A-Za-z0-9_.-]+)$`)

func safeRedirect(r *syntax.Redirect, raw string) bool {
	if r.N != nil {
		return false
	}
	switch r.Op {
	case syntax.WordHdoc:
		_, ok := literal(r.Word.Parts, false)
		return ok
	case syntax.Hdoc, syntax.DashHdoc:
		start, end := r.Word.Pos().Offset(), r.Word.End().Offset()
		if end > uint(len(raw)) || start >= end || !delimiter.MatchString(raw[start:end]) {
			return false
		}
		// Quoted bodies are a single literal. Reject live expansions in other bodies.
		return r.Hdoc == nil || r.Hdoc.Lit() != ""
	}
	return false
}

func (p policy) decide(stmt *syntax.Stmt, raw string) string {
	call := stmt.Cmd.(*syntax.CallExpr)
	args := make([]string, len(call.Args))
	for i, word := range call.Args {
		arg, ok := literal(word.Parts, false)
		if !ok || strings.ContainsRune(arg, '\r') {
			return "Use literal arguments for automatic execution."
		}
		args[i] = arg
	}
	for _, r := range stmt.Redirs {
		if !safeRedirect(r, raw) {
			return "Redirection is not allowed. Use a quoted heredoc for literal input."
		}
	}
	if len(call.Assigns) > 0 || call.Args[0].Lit() != args[0] {
		return "Run the command directly."
	}
	cmd := args[0]
	if cmd == "git" {
		args = gitArgs(args[1:])
	}
	if len(args) == 0 {
		return "Unsupported Git options."
	}
	for _, entry := range p.Allow {
		prefix := strings.Fields(entry)
		if len(prefix) > 0 && len(args) >= len(prefix) && slices.Equal(args[:len(prefix)], prefix) {
			if reason := checkArgs(cmd, args[1:], raw); reason != "" {
				return p.denialOr(args, reason)
			}
			return ""
		}
	}
	return p.denialOr(args, unlisted)
}

const unlisted = "Command is not on the allowlist for automatic execution."

func (p policy) denialOr(args []string, fallback string) string {
	// A quoted commit message is one argument, never a set of option tokens.
	best := ""
	for key := range p.Deny {
		words := strings.Fields(key)
		if len(words) == 0 || words[0] != args[0] || len(key) <= len(best) {
			continue
		}
		rest := args[1:]
		for _, w := range words[1:] {
			i := slices.Index(rest, w)
			if i < 0 {
				rest = nil
				break
			}
			rest = rest[i+1:]
		}
		if rest != nil {
			best = key
		}
	}
	if best != "" && p.Deny[best] != "" {
		return p.Deny[best]
	}
	return fallback
}

const example = `panepals execute-heredoc --reason 'Run the denied command' <<'PANEPALS_COMMAND_EXAMPLE'
pwd
PANEPALS_COMMAND_EXAMPLE
Replace pwd with the exact denied command`

func run(input []byte, dir string, out io.Writer) error {
	stmt, raw := parse(input)
	if stmt == nil {
		return errors.New("use one simple Bash command per tool call. Split commands into separate calls and avoid substitutions")
	}
	data, err := os.ReadFile(filepath.Join(dir, "policy.json"))
	var p policy
	if err != nil || json.Unmarshal(data, &p) != nil || len(p.Allow) == 0 || len(p.Deny) == 0 {
		return errors.New("command policy unavailable. Restore with nix run '.#switch'")
	}
	reason := p.decide(stmt, raw)
	if reason == "" {
		return nil
	}
	// A direct send must never be routed through execute-heredoc.
	if strings.Contains(raw, "send-heredoc") && strings.Contains(raw, "panepals") {
		reason += "\nUse panepals send-heredoc directly with a quoted, noncolliding delimiter. See panepals help send-heredoc."
	} else if reason == unlisted {
		reason += "\nAllowed without approval: " + strings.Join(p.Allow, ", ") + "\nTo see the limits, cat " + filepath.Join(dir, "allowed-bash-commands.txt") + "\n" + example
	}
	return json.NewEncoder(out).Encode(map[string]any{"hookSpecificOutput": map[string]string{
		"hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": reason,
	}})
}

func main() {
	data, err := io.ReadAll(os.Stdin)
	if err == nil && len(os.Args) == 2 {
		err = run(data, os.Args[1], os.Stdout)
	} else {
		err = errors.New("expected a policy directory and hook input")
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(2)
	}
}
