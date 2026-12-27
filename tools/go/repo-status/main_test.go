package main

import (
	"strings"
	"testing"
)

func TestMerged(t *testing.T) {
	dir := t.TempDir()
	runGit := func(args ...string) {
		t.Helper()
		if _, code := git(dir, args...); code != 0 {
			t.Fatalf("git %v exited %d", args, code)
		}
	}
	t.Setenv("GIT_DIR", dir+"/.git")
	t.Setenv("GIT_WORK_TREE", dir)
	t.Setenv("GIT_INDEX_FILE", dir+"/.git/index")
	t.Setenv("GIT_CONFIG_GLOBAL", "/dev/null")
	t.Setenv("GIT_CONFIG_NOSYSTEM", "1")
	runGit("init", "-b", "main")
	runGit("config", "user.name", "Test")
	runGit("config", "user.email", "test@example.invalid")
	runGit("commit", "--allow-empty", "-m", "base")
	runGit("branch", "fixXone")
	runGit("switch", "-c", "fix.one")
	runGit("commit", "--allow-empty", "-m", "pending")
	if strings.Contains(aggregateRow(dir, "", 0), "[M]") {
		t.Error("fix.one matched merged branch fixXone")
	}
	runGit("branch", "-f", "main", "HEAD")
	if !strings.Contains(aggregateRow(dir, "", 0), "[M]") {
		t.Error("merged fix.one missing marker")
	}
	runGit("switch", "main")
	if strings.Contains(aggregateRow(dir, "", 0), "[M]") {
		t.Error("main marked as merged")
	}
	runGit("branch", "-m", "master")
	runGit("switch", "fix.one")
	if !strings.Contains(aggregateRow(dir, "", 0), "[M]") {
		t.Error("missing marker with master as base")
	}
	runGit("switch", "--detach")
	if strings.Contains(aggregateRow(dir, "", 0), "[M]") {
		t.Error("detached HEAD marked as merged")
	}
}
