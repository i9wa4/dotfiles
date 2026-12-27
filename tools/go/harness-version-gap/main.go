// harness-version-gap compares installed CLIs with the last full reviews.
package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
)

const version = `([0-9]+)\.([0-9]+)\.([0-9]+)`

func gap(installed, checked []string) (string, int) {
	for i := 1; i <= 3; i++ {
		a, errA := strconv.Atoi(installed[i])
		b, errB := strconv.Atoi(checked[i])
		if errA != nil || errB != nil {
			return "ERROR invalid version", 2
		}
		if a < b {
			return "up to date (the installed version is older than the last checked one)", 0
		}
		if a == b {
			continue
		}
		switch i {
		case 1:
			return "behind (the major version changed, so a count is not meaningful)", 1
		case 2:
			unit := "minor versions"
			if a-b == 1 {
				unit = "minor version"
			}
			return fmt.Sprintf("behind by %d %s (minor %d to %d)", a-b, unit, b, a), 1
		default:
			return fmt.Sprintf("behind by %d (patch number difference; releases may skip numbers)", a-b), 1
		}
	}
	return "up to date", 0
}

func run(path string) int {
	notes, err := os.ReadFile(path)
	if err != nil {
		fmt.Fprintln(os.Stderr, "harness-version-gap: cannot read notes file:", path)
		return 2
	}
	status := 0
	for _, tool := range []struct{ label, cmd, prefix, url string }{
		{"Claude Code", "claude", "", "https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md"},
		{"Codex CLI", "codex", "codex-cli ", "https://github.com/openai/codex/releases"},
	} {
		label := "Last checked " + tool.label + " version: "
		checked := regexp.MustCompile(`(?m)^[ \t]*(?:-[ \t]+)?` + label + `v?` + version + `([ \t]+\([^)]*\))?[ \t]*\r?$`).FindStringSubmatch(string(notes))
		fmt.Print(tool.label, ": ")
		if checked == nil {
			fmt.Printf("ERROR no '%svX.Y.Z (date)' line in %s\n", label, path)
			status = 2
		} else {
			out, err := exec.Command(tool.cmd, "--version").Output()
			installed := regexp.MustCompile("^" + tool.prefix + version).FindStringSubmatch(string(out))
			last := checked[1] + "." + checked[2] + "." + checked[3] + checked[4]
			if err != nil || installed == nil {
				fmt.Printf("ERROR cannot read the installed version from '%s --version'\n  last checked: %s\n", tool.cmd, last)
				status = 2
			} else {
				detail, code := gap(installed, checked)
				fmt.Printf("installed %s.%s.%s, last checked %s, %s\n", installed[1], installed[2], installed[3], last, detail)
				status = max(status, code)
			}
		}
		fmt.Println("  release notes:", tool.url)
	}
	return status
}

func main() {
	path := filepath.Join(os.Getenv("HOME"), "ghq/github.com/i9wa4/dotfiles/.agents/skills/dotfiles/references/harness-updates.md")
	if len(os.Args) > 1 && os.Args[1] != "" {
		path = os.Args[1]
	}
	os.Exit(run(path))
}
