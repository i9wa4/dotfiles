package main

import (
	"fmt"
	"io/fs"
	"log"
	"maps"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/i9wa4/dotfiles/tools/go/internal/atomicfile"
)

func required(name string) string {
	v := os.Getenv("CODEX_" + name)
	if v == "" {
		log.Fatalf("CODEX_%s is required", name)
	}
	return v
}

func main() {
	log.SetFlags(0)
	path := required("OUTPUT")
	base, err := os.ReadFile(required("BASE_CONFIG"))
	if err != nil {
		log.Fatal(err)
	}
	existing, err := os.ReadFile(path)
	if err != nil && !os.IsNotExist(err) {
		log.Fatal(err)
	}
	root := filepath.Clean(required("GHQ_ROOT"))
	repos, err := discover(root)
	if err != nil {
		log.Fatal(err)
	}
	config := generate(string(base), string(existing), root, repos)
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		log.Fatal(err)
	}
	if err := atomicfile.Write(path, []byte(config), 0o644); err != nil {
		log.Fatal(err)
	}
	log.Print("Generated: ", path)
}

func discover(root string) ([]string, error) {
	var repos []string
	err := filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			if path == root && os.IsNotExist(err) {
				return nil
			}
			return err
		}
		if path == root {
			return nil
		}
		// Both repositories and worktrees have a .git entry.
		if d.Name() == ".git" && (d.IsDir() || d.Type().IsRegular()) {
			repo := filepath.Dir(path)
			if utf8.ValidString(repo) && !strings.ContainsAny(repo, "\"\\") && strings.IndexFunc(repo, unicode.IsControl) < 0 {
				repos = append(repos, repo)
			} else {
				log.Print("Skipping unsafe TOML path: ", repo)
			}
		}
		if d.IsDir() && (d.Name() == ".git" || strings.Count(strings.TrimPrefix(path, root), "/") >= 7) {
			return filepath.SkipDir
		}
		return nil
	})
	slices.Sort(repos)
	return repos, err
}

// Preserve project options and hook state across switches. Last duplicate wins.
func generate(base, existing, root string, repos []string) string {
	const start = "# BEGIN DOTFILES NIX MANAGED CODEX CONFIG"
	const end = "# END DOTFILES NIX MANAGED CODEX CONFIG"

	project := regexp.MustCompile(`^\[projects\."([^"]+)"\]\s*(?:#.*)?$`)
	hook := regexp.MustCompile(`^\[hooks\.state(?:\."[^"]+")?\]\s*(?:#.*)?$`)
	table := regexp.MustCompile(`^\[.*\]\s*(?:#.*)?$`)
	trust := regexp.MustCompile(`^trust_level\s*=`)
	projects := map[string][]string{}
	hooks := map[string][]string{}
	var order []string
	var repo, state string
	for line := range strings.SplitSeq(existing, "\n") {
		s := strings.TrimSpace(line)
		switch {
		case s == start || s == end || table.MatchString(s):
			repo, state = "", ""
			if m := project.FindStringSubmatch(s); m != nil {
				repo = m[1]
				projects[repo] = nil
			} else if hook.MatchString(s) {
				state = s
				if _, ok := hooks[state]; !ok {
					order = append(order, state)
				}
				hooks[state] = []string{line}
			}
		case repo != "" && !trust.MatchString(s):
			projects[repo] = append(projects[repo], line)
		case state != "":
			hooks[state] = append(hooks[state], line)
		}
	}
	for _, path := range slices.Sorted(maps.Keys(projects)) {
		if path != root && !strings.HasPrefix(path, root+"/") {
			repos = append(repos, path)
		}
	}
	parts := []string{strings.TrimRight(base, "\n")}
	for _, path := range repos {
		body := strings.TrimRight(strings.Join(projects[path], "\n"), " \t\r\n")
		if body != "" {
			body += "\n"
		}
		parts = append(parts, fmt.Sprintf("[projects.\"%s\"]\n%strust_level = \"trusted\"", path, body))
	}
	for _, key := range order {
		parts = append(parts, strings.TrimRight(strings.Join(hooks[key], "\n"), "\n"))
	}
	return start + "\n" + strings.Join(parts, "\n\n") + "\n" + end + "\n"
}
