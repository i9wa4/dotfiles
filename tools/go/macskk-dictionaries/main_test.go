package main

import (
	"errors"
	"os"
	"path/filepath"
	"testing"
)

func TestInstall(t *testing.T) {
	dir := t.TempDir()
	path := func(name string) string { return filepath.Join(dir, "SKK-JISYO."+name) }
	if err := os.Symlink("missing", path("assoc")); err != nil {
		t.Fatal(err)
	}
	write := func(file, body string) {
		t.Helper()
		if err := os.WriteFile(file, []byte(body), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	write(path("jinmei"), "user")
	failed := errors.New("interrupted clone")
	if err := install(dir, func(_, tmp string) error {
		write(filepath.Join(tmp, "SKK-JISYO.L"), "partial")
		return failed
	}); !errors.Is(err, failed) {
		t.Fatal(err)
	}
	if entries, err := os.ReadDir(dir); err != nil || len(entries) != 2 {
		t.Fatal(entries, err)
	}

	if err := install(dir, func(repo, tmp string) error {
		if repo == "skk-dev/dict" {
			write(path("L"), "other writer")
			write(filepath.Join(tmp, "SKK-JISYO.L"), "new")
		} else {
			write(filepath.Join(tmp, "SKK-JISYO.emoji.utf8"), "emoji")
		}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	if err := install(dir, func(string, string) error { return errors.New("unexpected clone") }); err != nil {
		t.Fatal(err)
	}
	for name, want := range map[string]string{"L": "other writer", "jinmei": "user", "emoji.utf8": "emoji"} {
		if got, err := os.ReadFile(path(name)); err != nil || string(got) != want {
			t.Fatal(name, string(got), err)
		}
	}
	if dest, err := os.Readlink(path("assoc")); err != nil || dest != "missing" {
		t.Fatal(dest, err)
	}
	if entries, err := os.ReadDir(dir); err != nil || len(entries) != 4 {
		t.Fatal(entries, err)
	}
}
