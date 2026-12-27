package main

import (
	"log"
	"os"
	"path/filepath"
	"regexp"
	"strings"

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
	config := generate(string(base), string(existing))
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		log.Fatal(err)
	}
	if err := atomicfile.Write(path, []byte(config), 0o644); err != nil {
		log.Fatal(err)
	}
	log.Print("Generated: ", path)
}

// Keep Codex's project decisions and hook reviews. Last duplicate wins.
func generate(base, existing string) string {
	const start = "# BEGIN DOTFILES NIX MANAGED CODEX CONFIG"
	const end = "# END DOTFILES NIX MANAGED CODEX CONFIG"

	table := regexp.MustCompile(`^\[(.*)\]\s*(?:#.*)?$`)
	sections := map[string][]string{}
	var order []string
	var key string
	for line := range strings.SplitSeq(existing, "\n") {
		s := strings.TrimSpace(line)
		if s == start || s == end {
			key = ""
		} else if match := table.FindStringSubmatch(s); match != nil {
			key = ""
			name := strings.TrimSpace(match[1])
			if name == "projects" || strings.HasPrefix(name, "projects.") ||
				name == "hooks.state" || strings.HasPrefix(name, "hooks.state.") {
				key = name
				if _, ok := sections[key]; !ok {
					order = append(order, key)
				}
				sections[key] = []string{line}
			}
		} else if key != "" {
			sections[key] = append(sections[key], line)
		}
	}
	parts := []string{strings.TrimRight(base, "\n")}
	for _, key := range order {
		parts = append(parts, strings.TrimRight(strings.Join(sections[key], "\n"), "\n"))
	}
	return start + "\n" + strings.Join(parts, "\n\n") + "\n" + end + "\n"
}
