package main

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

func TestGap(t *testing.T) {
	parse := regexp.MustCompile(version).FindStringSubmatch
	for _, tc := range []struct {
		installed string
		code      int
		text      string
	}{
		{"0.167.1", 0, "up to date"},
		{"0.166.9", 0, "installed version is older"},
		{"0.167.3", 1, "behind by 2 "},
		{"0.168.0", 1, "1 minor version "},
		{"0.177.5", 1, "10 minor versions"},
		{"1.0.0", 1, "major version changed"},
	} {
		got, code := gap(parse(tc.installed), parse("0.167.1"))
		if code != tc.code || !strings.Contains(got, tc.text) {
			t.Errorf("%s: got %q (%d)", tc.installed, got, code)
		}
	}
}

func TestReviewStatus(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("PATH", dir)
	write := func(name, text string) {
		t.Helper()
		if err := os.WriteFile(filepath.Join(dir, name), []byte(text), 0o700); err != nil {
			t.Fatal(err)
		}
	}
	path := filepath.Join(dir, "notes")
	write("notes", "Last checked Claude Code version: 2.1.325\nTargeted review of v0.179.0 (2026-12-20):\nLast checked Codex CLI version: v0.167.1 (2026-11-16)\n")
	write("claude", "#!/bin/sh\necho '2.1.325 (Claude Code)'\n")
	write("codex", "#!/bin/sh\necho 'codex-cli 0.179.0'\n")
	if run(path) != 1 {
		t.Fatal("targeted review must not advance the baseline")
	}
	write("claude", "#!/bin/sh\nexit 1\n")
	if run(path) != 2 {
		t.Fatal("CLI error must take precedence over version gap")
	}
}
