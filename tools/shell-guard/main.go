// shell-guard checks direct Bash syntax before the existing permission hook.
package main

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"strings"

	"mvdan.cc/sh/v3/syntax"
)

func accepts(input []byte) bool {
	var event struct {
		ToolInput struct {
			Command string `json:"command"`
		} `json:"tool_input"`
	}
	if json.Unmarshal(input, &event) != nil {
		return false
	}
	command := event.ToolInput.Command
	if strings.ContainsRune(command, 0) {
		return false
	}
	parser := syntax.NewParser(syntax.Variant(syntax.LangBash))
	file, err := parser.Parse(strings.NewReader(command), "")
	if err != nil || len(file.Stmts) != 1 {
		return false
	}
	stmt := file.Stmts[0]
	call, ok := stmt.Cmd.(*syntax.CallExpr)
	if !ok || len(call.Args) == 0 || stmt.Background || stmt.Negated || stmt.Semicolon.IsValid() {
		return false
	}

	// Inspect arguments, assignments and redirections, including unquoted heredocs.
	simple := true
	syntax.Walk(stmt, func(node syntax.Node) bool {
		switch n := node.(type) {
		case *syntax.Redirect:
			// Since v3.15, Bash mode also accepts EOF in place of the delimiter.
			if (n.Op == syntax.Hdoc || n.Op == syntax.DashHdoc) && !n.ClosePos.IsValid() {
				simple = false
			}
		case *syntax.CmdSubst, *syntax.ProcSubst:
			simple = false
		}
		return simple
	})
	return simple
}

func main() {
	input, err := io.ReadAll(os.Stdin)
	if err != nil || !accepts(input) {
		fmt.Fprintln(os.Stderr, "Use one simple Bash command per tool call. Split commands into separate calls and avoid substitutions.")
		os.Exit(2)
	}
}
