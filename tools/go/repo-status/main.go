package main

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
)

func run(input io.Reader, stderr io.Writer, name string, args ...string) (string, int) {
	var output bytes.Buffer
	cmd := exec.Command(name, args...)
	cmd.Stdin, cmd.Stdout, cmd.Stderr = input, &output, stderr
	err := cmd.Run()
	if err == nil {
		return output.String(), 0
	}
	var exit *exec.ExitError
	if errors.As(err, &exit) && exit.ExitCode() >= 0 {
		return output.String(), exit.ExitCode()
	}
	if errors.Is(err, exec.ErrNotFound) {
		if stderr != nil {
			_, _ = fmt.Fprintf(stderr, "%s: command not found\n", name)
		}
		return output.String(), 127
	}
	if stderr != nil {
		_, _ = fmt.Fprintln(stderr, err)
	}
	return output.String(), 1
}

func git(dir string, args ...string) (string, int) {
	prefix := []string{"--no-optional-locks"}
	if dir != "" {
		prefix = append(prefix, "-C", dir)
	}
	return run(nil, nil, "git", append(prefix, args...)...)
}

func gitText(dir string, args ...string) string {
	text, _ := git(dir, args...)
	return strings.TrimRight(text, "\n")
}

func status(dir string) []string {
	return strings.Split(gitText(dir, "status", "--porcelain=v1"), "\n")
}

func exists(path string, directory bool) bool {
	info, err := os.Stat(path)
	if err != nil {
		return false
	}
	if directory {
		return info.IsDir()
	}
	return info.Mode().IsRegular()
}

func shorten(text string) string {
	for _, name := range []string{"LC_ALL", "LC_CTYPE", "LANG"} {
		if locale := os.Getenv(name); locale != "" {
			if strings.Contains(strings.ReplaceAll(strings.ToLower(locale), "-", ""), "utf8") {
				runes := []rune(text)
				if len(runes) > 15 {
					return string(runes[:12]) + "..."
				}
				return text
			}
			break
		}
	}
	if len(text) > 15 {
		return text[:12] + "..."
	}
	return text
}

func action(dir string) string {
	for _, marker := range []struct {
		file, label string
		dir         bool
	}{
		{"rebase-merge", "rebase", true},
		{"rebase-apply", "rebase", true},
		{"MERGE_HEAD", "merge", false},
		{"CHERRY_PICK_HEAD", "cherry-pick", false},
		{"REVERT_HEAD", "revert", false},
		{"BISECT_LOG", "bisect", false},
	} {
		if exists(filepath.Join(dir, marker.file), marker.dir) {
			return "|" + marker.label
		}
	}
	return ""
}

func count(text string) int {
	n, _ := strconv.Atoi(strings.TrimSpace(text))
	return n
}

func single() int {
	if _, code := git("", "rev-parse", "--git-dir"); code != 0 {
		return 0
	}
	dir := gitText("", "rev-parse", "--path-format=absolute", "--git-dir")
	common := gitText("", "rev-parse", "--path-format=absolute", "--git-common-dir")
	branch := gitText("", "branch", "--show-current")
	if branch == "" {
		if text, code := git("", "symbolic-ref", "--short", "HEAD"); code == 0 {
			branch = strings.TrimRight(text, "\n")
		} else {
			branch = gitText("", "rev-parse", "--short", "HEAD")
		}
	}
	context := "br:" + shorten(branch)
	if common != "" && dir != common {
		top := gitText("", "rev-parse", "--show-toplevel")
		context = "wt:" + shorten(filepath.Base(top)) + " " + context
	}
	context += action(dir)

	var untracked, staged, unstaged, additions, deletions int
	for _, line := range status("") {
		if strings.HasPrefix(line, "??") {
			untracked++
			continue
		}
		if len(line) < 2 {
			continue
		}
		if strings.ContainsRune("MADRC", rune(line[0])) {
			staged++
		}
		if line[1] == 'M' || line[1] == 'D' {
			unstaged++
		}
	}
	if unstaged > 0 {
		for _, line := range strings.Split(gitText("", "diff", "--numstat"), "\n") {
			fields := strings.Fields(line)
			if len(fields) >= 2 {
				additions += count(fields[0])
				deletions += count(fields[1])
			}
		}
	}
	upstream := "@{u}"
	if _, code := git("", "rev-parse", upstream); code != 0 {
		upstream = "origin/" + branch
	}
	ahead := count(gitText("", "rev-list", "--count", upstream+"..HEAD"))
	fmt.Printf("%s [%s]", context, gitText("", "rev-parse", "--short=8", "HEAD"))
	printCount("?", untracked)
	printCount("+", staged)
	printCount("~", unstaged)
	if additions > 0 || deletions > 0 {
		fmt.Printf(" (+%d -%d)", additions, deletions)
	}
	printCount(">", ahead)
	fmt.Println()
	return 0
}

func printCount(marker string, n int) {
	if n > 0 {
		fmt.Printf(" %s%d", marker, n)
	}
}

var (
	insertionsPattern = regexp.MustCompile("([0-9]+) insertion")
	deletionsPattern  = regexp.MustCompile("([0-9]+) deletion")
)

func shortCount(pattern *regexp.Regexp, text string) int {
	fields := pattern.FindStringSubmatch(text)
	if len(fields) == 2 {
		return count(fields[1])
	}
	return 0
}

func merged(dir, branch string) bool {
	main := "main"
	if _, code := git(dir, "show-ref", "--verify", "--quiet", "refs/heads/main"); code != 0 {
		main = "master"
		if _, code = git(dir, "show-ref", "--verify", "--quiet", "refs/heads/master"); code != 0 {
			return false
		}
	}
	if branch == main {
		return false
	}
	list, code := git(dir, "branch", "--merged", main)
	if code != 0 {
		return false
	}
	_, code = run(strings.NewReader(strings.TrimRight(list, "\n")+"\n"), nil, "grep", "-q", "^\\*\\?\\s*"+branch+"$")
	return code == 0
}

func aggregateRow(dir, root string, width int) string {
	marker := dir + "/.git"
	worktree := exists(marker, false)
	if !worktree && !exists(marker, true) {
		return ""
	}
	var untracked, modified int
	for _, line := range status(dir) {
		if strings.HasPrefix(line, "??") {
			untracked++
		} else if len(line) >= 2 && line[0] == ' ' && line[1] == 'M' {
			modified++
		}
	}
	branch := gitText(dir, "symbolic-ref", "--short", "HEAD")
	if branch == "" {
		branch = gitText(dir, "describe", "--tags", "--exact-match", "HEAD")
		if branch == "" {
			branch = gitText(dir, "rev-parse", "--short", "HEAD")
		}
		if branch == "" {
			branch = "-"
		}
	}
	name := strings.TrimPrefix(dir, root)
	var row strings.Builder
	row.WriteString(name)
	if len(name) < width {
		row.WriteString(strings.Repeat(" ", width-len(name)))
	}
	fmt.Fprintf(&row, " (%s)", branch)
	var tags string
	if worktree {
		if _, code := run(nil, nil, "grep", "-q", "^gitdir:", marker); code == 0 {
			tags = "[W]"
		}
	}
	if merged(dir, branch) {
		tags += "[M]"
	}
	if tags != "" {
		fmt.Fprintf(&row, " %s", tags)
	}
	var additions, deletions int
	if modified > 0 {
		text := gitText(dir, "diff", "--shortstat")
		additions = shortCount(insertionsPattern, text)
		deletions = shortCount(deletionsPattern, text)
	}
	for _, part := range []struct {
		marker string
		n      int
	}{{"?", untracked}, {"~", modified}, {"+", additions}, {"-", deletions}} {
		if part.n > 0 {
			fmt.Fprintf(&row, " %s%d", part.marker, part.n)
		}
	}
	return row.String() + "\n"
}

func aggregate() int {
	root, code := run(nil, nil, "ghq", "root")
	if code != 0 {
		return code
	}
	root = strings.TrimRight(root, "\n")
	if root == "" {
		fmt.Fprintln(os.Stderr, "Error: Could not determine ghq root. Make sure ghq is installed and configured.")
		return 1
	}
	if !strings.HasSuffix(root, "/") {
		root += "/"
	}

	list, listCode := run(nil, os.Stderr, "ghq", "list")
	width, widthCode := run(strings.NewReader(list), os.Stderr, "wc", "-L")
	if widthCode != 0 {
		return widthCode
	}
	if listCode != 0 {
		return listCode
	}
	paths, pathCode := run(nil, os.Stderr, "ghq", "list", "-p")
	lines := strings.Split(paths, "\n")
	var rows strings.Builder
	for _, path := range lines[:len(lines)-1] {
		rows.WriteString(aggregateRow(path, root, count(width)))
	}
	result, sortCode := run(strings.NewReader(rows.String()), os.Stderr, "sort")
	fmt.Print(result)
	if sortCode != 0 {
		return sortCode
	}
	return pathCode
}

func main() {
	switch filepath.Base(os.Args[0]) {
	case "repo-status":
		os.Exit(single())
	case "ghq-repo-status":
		os.Exit(aggregate())
	default:
		os.Exit(2)
	}
}
