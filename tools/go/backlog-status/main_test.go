package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"testing"
	"time"
)

var fixtureNow = time.Date(2099, 12, 28, 7, 0, 0, 0, time.UTC)

func gitFixture(t *testing.T, root string, args ...string) string {
	t.Helper()
	b := board{root: root}
	out, err := b.git(nil, args...)
	if err != nil {
		t.Fatalf("fixture Git operation %s: %v", args[0], err)
	}
	return string(out)
}

func commitFixture(t *testing.T, root string, minutesAgo int) {
	t.Helper()
	date := fixtureNow.Add(-time.Duration(minutesAgo) * time.Minute).Format(time.RFC3339)
	gitFixture(t, root, "add", "--all")
	b := board{root: root}
	cmd := b.gitCommand(nil, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
		"commit", "--date="+date, "--no-gpg-sign", "-qm", "Fictional task update")
	cmd.Env = append(cmd.Env, "GIT_COMMITTER_DATE="+date)
	if err := cmd.Run(); err != nil {
		t.Fatalf("fixture commit: %v", err)
	}
}

func fixtureWrite(t *testing.T, root, name, text string) {
	t.Helper()
	p := filepath.Join(root, name)
	if err := os.MkdirAll(filepath.Dir(p), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(text), 0o600); err != nil {
		t.Fatal(err)
	}
}

func startFixture(t *testing.T) string {
	t.Helper()
	root := t.TempDir()
	gitFixture(t, root, "init", "-q", "-b", "main")
	fixtureWrite(t, root, "backlog.config.yml", "project_name: Fictional\nbacklog_directory: all-projects\n")
	return root
}

func fixtureTask(t *testing.T, root, name, id, status, body string) {
	t.Helper()
	fixtureWrite(t, root, name, fmt.Sprintf("---\nid: %s\nstatus: %s\ntitle: Fictional private title\n---\n%s\n", id, status, body))
}

func fixtureRun(t *testing.T, root string) report {
	t.Helper()
	var stdout, stderr bytes.Buffer
	if code := run(nil, root, fixtureNow, &stdout, &stderr); code != 0 || stderr.Len() != 0 {
		t.Fatalf("run exit %d stderr %q", code, stderr.String())
	}
	var result report
	if err := json.Unmarshal(stdout.Bytes(), &result); err != nil {
		t.Fatal(err)
	}
	roundTrip, err := json.Marshal(result)
	if err != nil || !bytes.Equal(bytes.TrimSpace(stdout.Bytes()), roundTrip) {
		t.Fatalf("unexpected output fields: %q", stdout.String())
	}
	return result
}

// Legacy assertions compare only the two aggregate fields.
func fixtureAggregate(t *testing.T, root string) report {
	t.Helper()
	result := fixtureRun(t, root)
	return report{Status: result.Status, Recent: result.Recent}
}

func TestStatusAndRecentTransitions(t *testing.T) {
	root := startFixture(t)
	first := "all-projects/tasks/task-1 - old.md"
	renamed := "all-projects/tasks/task-1 - renamed.md"
	second := "all-projects/tasks/task-2 - example.md"
	third := "all-projects/tasks/task-3 - example.md"
	archived := "all-projects/archive/tasks/task-3 - example.md"
	fourth := "all-projects/tasks/task-4 - example.md"
	fixtureTask(t, root, first, "TASK-1", "To Do", "Initial")
	fixtureTask(t, root, third, "TASK-3", "'Done'", "Completed earlier")
	fixtureTask(t, root, fourth, "TASK-4", "In Review", "Initial")
	commitFixture(t, root, 30)

	if err := os.Rename(filepath.Join(root, first), filepath.Join(root, renamed)); err != nil {
		t.Fatal(err)
	}
	commitFixture(t, root, 12)
	if got := fixtureAggregate(t, root).Recent; !reflect.DeepEqual(got, &recentCounts{}) {
		t.Fatalf("pure rename changed counts: %+v", got)
	}

	fixtureTask(t, root, renamed, "TASK-1", "Done", "Completed")
	fixtureTask(t, root, second, "TASK-2", "\"To Do\"", "New")
	if err := os.MkdirAll(filepath.Dir(filepath.Join(root, archived)), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.Rename(filepath.Join(root, third), filepath.Join(root, archived)); err != nil {
		t.Fatal(err)
	}
	commitFixture(t, root, 9)

	fixtureTask(t, root, renamed, "TASK-1", "In Progress", "Reopened")
	fixtureTask(t, root, second, "TASK-2", "In Review", "Updated")
	commitFixture(t, root, 6)

	if err := os.Rename(filepath.Join(root, archived), filepath.Join(root, third)); err != nil {
		t.Fatal(err)
	}
	commitFixture(t, root, 3)

	fixtureTask(t, root, renamed, "TASK-1", "Done", "Dirty")
	gitFixture(t, root, "add", "--", renamed)
	fixtureTask(t, root, third, "TASK-3", "To Do", "Unstaged")
	fixtureTask(t, root, "all-projects/tasks/task-5 - private.md", "TASK-5", "To Do", "Untracked")
	got := fixtureAggregate(t, root)
	want := report{
		Status: &statusCounts{InProgress: 1, InReview: 2, Done: 1},
		Recent: &recentCounts{Updated: 3, New: 1, ReachedDone: 1},
	}
	if !reflect.DeepEqual(got.Status, want.Status) || !reflect.DeepEqual(got.Recent, want.Recent) {
		t.Fatalf("status %+v, recent %+v", got.Status, got.Recent)
	}
}

func TestIncompleteHistoryAndTaskMetadata(t *testing.T) {
	root := startFixture(t)
	name := "all-projects/tasks/task-1 - example.md"
	fixtureTask(t, root, name, "TASK-1", "Waiting", "Initial")
	commitFixture(t, root, 3)
	got := fixtureAggregate(t, root)
	if !reflect.DeepEqual(got.Status, &statusCounts{Other: 1}) || got.Recent != nil {
		t.Fatalf("status %+v, recent %+v", got.Status, got.Recent)
	}
	fixtureWrite(t, root, name, "---\nid: TASK-1\nstatus: [Done]\n---\n")
	commitFixture(t, root, 1)
	if got := fixtureAggregate(t, root); got.Status != nil || got.Recent != nil {
		t.Fatalf("ambiguous metadata produced counts: %+v", got)
	}
}

func TestExplicitRootAndBoundaries(t *testing.T) {
	root := startFixture(t)
	name := "all-projects/tasks/task-1 - example.md"
	fixtureTask(t, root, name, "TASK-1", "To Do", "Initial")
	commitFixture(t, root, 30)

	link := filepath.Join(t.TempDir(), "board")
	if err := os.Symlink(root, link); err != nil {
		t.Fatal(err)
	}
	if got := fixtureAggregate(t, link); !reflect.DeepEqual(got.Status, &statusCounts{ToDo: 1}) {
		t.Fatalf("status via selected root symlink: %+v", got.Status)
	}

	for _, tc := range []struct {
		args []string
		root string
		code int
	}{
		{root: "", code: 2},
		{args: []string{"private argument"}, root: root, code: 2},
		{root: filepath.Join(root, "all-projects"), code: 1},
	} {
		var stdout, stderr bytes.Buffer
		if code := run(tc.args, tc.root, fixtureNow, &stdout, &stderr); code != tc.code {
			t.Fatalf("exit %d, want %d", code, tc.code)
		}
		if stdout.Len() != 0 || bytes.Contains(stderr.Bytes(), []byte(root)) ||
			bytes.Contains(stderr.Bytes(), []byte("private argument")) {
			t.Fatalf("unsanitized failure: %q %q", stdout.String(), stderr.String())
		}
	}

	if err := os.Remove(filepath.Join(root, name)); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(filepath.Join(t.TempDir(), "outside"), filepath.Join(root, name)); err != nil {
		t.Fatal(err)
	}
	commitFixture(t, root, 1)
	if got := fixtureAggregate(t, root); got.Status != nil || got.Recent != nil {
		t.Fatalf("task symlink produced counts: %+v", got)
	}
}

func TestCanonicalIDsAndNullStatus(t *testing.T) {
	root := startFixture(t)
	name := "all-projects/tasks/task-1.2 - example.md"
	duplicate := "all-projects/archive/tasks/task-001.02 - duplicate.md"
	fixtureTask(t, root, name, "TASK-1.2", "'null'", "A literal custom status")
	commitFixture(t, root, 30)
	fixtureTask(t, root, name, "TASK-001.02", "Waiting", "Same task")
	commitFixture(t, root, 10)
	got := fixtureAggregate(t, root)
	if !reflect.DeepEqual(got.Status, &statusCounts{Other: 1}) ||
		!reflect.DeepEqual(got.Recent, &recentCounts{Updated: 1}) {
		t.Fatalf("canonical ID or custom status was lost: %+v %+v", got.Status, got.Recent)
	}
	fixtureTask(t, root, duplicate, "TASK-001.02", "Done", "Duplicate identity")
	commitFixture(t, root, 8)
	if got := fixtureAggregate(t, root); got.Status != nil || got.Recent != nil {
		t.Fatalf("canonical duplicate produced counts: %+v", got)
	}
	if err := os.Remove(filepath.Join(root, duplicate)); err != nil {
		t.Fatal(err)
	}
	for i, null := range []string{"null", "Null # comment", "NULL", "~"} {
		fixtureTask(t, root, name, "TASK-1.2", null, "Missing status")
		commitFixture(t, root, 7-i)
		if got := fixtureAggregate(t, root); got.Status != nil || got.Recent != nil {
			t.Fatalf("YAML null produced counts: %+v", got)
		}
	}
}

func TestRecentLossAndArchiveIdentity(t *testing.T) {
	root := startFixture(t)
	active := "all-projects/tasks/task-1 - tracked.md"
	archived := "all-projects/archive/tasks/task-1 - tracked.md"
	fixtureTask(t, root, active, "TASK-1", "Done", "Initial")
	commitFixture(t, root, 30)
	if err := os.MkdirAll(filepath.Dir(filepath.Join(root, archived)), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.Rename(filepath.Join(root, active), filepath.Join(root, archived)); err != nil {
		t.Fatal(err)
	}
	fixtureTask(t, root, "all-projects/archive/tasks/task-2 - new.md", "TASK-2", "Done", "First observed in archive")
	commitFixture(t, root, 10)
	got := fixtureAggregate(t, root)
	if !reflect.DeepEqual(got.Status, &statusCounts{}) ||
		!reflect.DeepEqual(got.Recent, &recentCounts{Updated: 2, New: 1}) {
		t.Fatalf("archive identity or first observation incorrect: %+v %+v", got.Status, got.Recent)
	}
	if err := os.Remove(filepath.Join(root, archived)); err != nil {
		t.Fatal(err)
	}
	commitFixture(t, root, 7)
	fixtureTask(t, root, active, "TASK-1", "To Do", "Reappeared after loss")
	commitFixture(t, root, 4)
	got = fixtureAggregate(t, root)
	if !reflect.DeepEqual(got.Status, &statusCounts{ToDo: 1}) || got.Recent != nil {
		t.Fatalf("current known status and historical loss were conflated: %+v %+v", got.Status, got.Recent)
	}
}

func TestCommittedLayoutAndDiscovery(t *testing.T) {
	for _, tc := range []struct {
		name       string
		configPath string
		config     string
		files      map[string]string
		want       *statusCounts
	}{
		{
			name:       "ordinary Markdown is ignored",
			configPath: "backlog/config.yml",
			config:     "project_name: Fictional\n",
			files:      map[string]string{"backlog/tasks/README.md": "Notes\n"},
			want:       &statusCounts{},
		},
		{
			name:       "hidden folder and custom task prefix",
			configPath: ".backlog/config.yaml",
			config:     "\xef\xbb\xbftask_prefix: WORK\nproject_name: Fictional\n",
			files: map[string]string{
				".backlog/tasks/task-1 - ignored.md":  "Unrelated Markdown\n",
				".backlog/tasks/work-1 - selected.md": "---\nid: WORK-0001\nstatus: In Review\n---\n",
			},
			want: &statusCounts{InReview: 1},
		},
		{
			name:       "root aliases select a committed directory",
			configPath: "backlog.config.yml",
			config:     "projectName: Fictional\nbacklogDirectory: nested/board\n",
			files:      map[string]string{"nested/board/tasks/.keep": ""},
			want:       &statusCounts{},
		},
		{
			name:       "root directory hash is ambiguous",
			configPath: "backlog.config.yml",
			config:     "project_name: Fictional\nbacklogDirectory: board # retained by root resolver\n",
			files:      map[string]string{"board/tasks/.keep": ""},
		},
		{
			name:       "root config must have a project name",
			configPath: "backlog.config.yml",
			config:     "backlog_directory: board\n",
			files:      map[string]string{"board/tasks/.keep": ""},
		},
		{
			name:       "folder config must have a project name",
			configPath: "backlog/config.yml",
			config:     "task_prefix: task\n",
		},
		{
			name:       "custom directory must be committed",
			configPath: "backlog.config.yml",
			config:     "project_name: Fictional\nbacklog_directory: board\n",
		},
		{
			name:       "escaping custom path",
			configPath: "backlog.config.yml",
			config:     "project_name: Fictional\nbacklog_directory: ../board\n",
		},
		{
			name:       "ambiguous built-ins",
			configPath: "backlog/config.yml",
			config:     "project_name: Fictional\n",
			files:      map[string]string{".backlog/config.yml": "project_name: Also fictional\n"},
		},
		{
			name:       "unsupported prefix",
			configPath: "backlog/config.yml",
			config:     "project_name: Fictional\ntask_prefix: 'not-supported'\n",
		},
		{
			name:       "completed tasks are archived",
			configPath: "backlog/config.yml",
			config:     "project_name: Fictional\n",
			files:      map[string]string{"backlog/completed/task-1 - legacy.md": "---\nid: TASK-1\nstatus: Done\n---\n"},
			want:       &statusCounts{},
		},
	} {
		t.Run(tc.name, func(t *testing.T) {
			root := t.TempDir()
			gitFixture(t, root, "init", "-q", "-b", "main")
			fixtureWrite(t, root, tc.configPath, tc.config)
			for name, contents := range tc.files {
				fixtureWrite(t, root, name, contents)
			}
			commitFixture(t, root, 30)
			got := fixtureAggregate(t, root)
			if !reflect.DeepEqual(got.Status, tc.want) || (got.Recent == nil) != (tc.want == nil) {
				t.Fatalf("unexpected layout result: %+v %+v", got.Status, got.Recent)
			}
		})
	}
}

func TestGitLogSkipsConfiguredSignatureProgram(t *testing.T) {
	root := startFixture(t)
	fixtureWrite(t, root, "all-projects/tasks/.keep", "")
	commitFixture(t, root, 30)
	data := gitFixture(t, root, "cat-file", "commit", "HEAD")
	header, body, ok := bytes.Cut([]byte(data), []byte("\n\n"))
	if !ok {
		t.Fatal("fixture commit has no message separator")
	}
	fakeSignature := "\ngpgsig -----BEGIN PGP SIGNATURE-----\n dummy fixture\n -----END PGP SIGNATURE-----\n\n"
	data = string(header) + fakeSignature + string(body)
	b := board{root: root}
	object, err := b.git([]byte(data), "hash-object", "-t", "commit", "-w", "--stdin")
	if err != nil {
		t.Fatal(err)
	}
	gitFixture(t, root, "update-ref", "HEAD", string(bytes.TrimSpace(object)))

	program := filepath.Join(t.TempDir(), "verify-fixture")
	if err := os.WriteFile(program, []byte("#!/bin/sh\n: > \"$0.called\"\nexit 1\n"), 0o700); err != nil {
		t.Fatal(err)
	}
	gitFixture(t, root, "config", "--local", "gpg.program", program)
	gitFixture(t, root, "config", "--local", "log.showSignature", "true")
	gitFixture(t, root, "log", "-1", "--format=%H %ct")
	marker := program + ".called"
	if err := os.Remove(marker); err != nil {
		t.Fatalf("positive control did not observe verifier: %v", err)
	}
	got := fixtureAggregate(t, root)
	if got.Status == nil || !reflect.DeepEqual(got.Recent, &recentCounts{}) {
		t.Fatalf("unexpected counts: %+v %+v", got.Status, got.Recent)
	}
	if _, err := os.Stat(marker); !os.IsNotExist(err) {
		t.Fatalf("counting ran the configured verifier or could not check the marker: %v", err)
	}
}

func TestStatusScalarsAndInlineComments(t *testing.T) {
	for _, tc := range []struct {
		scalar string
		want   *statusCounts
	}{
		{"Done\t# comment", &statusCounts{Done: 1}},
		{"'In Review'\t# comment", &statusCounts{InReview: 1}},
		{"\"Waiting\"\t# comment", &statusCounts{Other: 1}},
		{"FaLsE", &statusCounts{Other: 1}},
		{"'false'", &statusCounts{Other: 1}},
		{"\"0\"", &statusCounts{Other: 1}},
		{"false", nil},
		{"False\t# comment", nil},
		{"0", nil},
		{"0b0", nil},
		{"-0x0", nil},
		{"+0o0", nil},
		{"-0.0e+19", nil},
		{"1.5", nil},
		{".5", nil},
		{"+.5", &statusCounts{Other: 1}},
		{"-.5", &statusCounts{Other: 1}},
		{".nan", nil},
		{".NaN\t# comment", nil},
		{"+.Inf", nil},
		{"'0b0'", &statusCounts{Other: 1}},
		{"\"-0x0\"", &statusCounts{Other: 1}},
		{"'.nan'", &statusCounts{Other: 1}},
		{"0b0 review", &statusCounts{Other: 1}},
		{"0x-ready", &statusCounts{Other: 1}},
		{"null\t# comment", nil},
	} {
		t.Run(tc.scalar, func(t *testing.T) {
			root := startFixture(t)
			fixtureTask(t, root, "all-projects/tasks/task-1 - scalar.md", "TASK-1", tc.scalar, "Scalar metadata")
			commitFixture(t, root, 30)
			got := fixtureAggregate(t, root)
			if !reflect.DeepEqual(got.Status, tc.want) || (got.Recent == nil) != (tc.want == nil) {
				t.Fatalf("unexpected scalar result: %+v %+v", got.Status, got.Recent)
			}
		})
	}
}

func TestCompletedMigration(t *testing.T) {
	for _, mixed := range []bool{false, true} {
		t.Run(fmt.Sprintf("mixed=%t", mixed), func(t *testing.T) {
			root := startFixture(t)
			archived := "all-projects/archive/tasks/task-1 - moved.md"
			completed := "all-projects/completed/task-1 - moved.md"
			active := "all-projects/tasks/task-2 - active.md"
			fixtureTask(t, root, archived, "TASK-1", "Done", "Unchanged migration blob")
			var baseline statusCounts
			if mixed {
				fixtureTask(t, root, active, "TASK-2", "In Review", "Prior")
				baseline.InReview = 1
			}
			commitFixture(t, root, 30)
			want := report{Status: &baseline, Recent: &recentCounts{}}
			if got := fixtureAggregate(t, root); !reflect.DeepEqual(got, want) {
				t.Fatalf("v1 baseline: status %+v recent %+v", got.Status, got.Recent)
			}
			before := gitFixture(t, root, "rev-parse", "HEAD:"+archived)
			if err := os.MkdirAll(filepath.Dir(filepath.Join(root, completed)), 0o700); err != nil {
				t.Fatal(err)
			}
			if err := os.Rename(filepath.Join(root, archived), filepath.Join(root, completed)); err != nil {
				t.Fatal(err)
			}
			if mixed {
				fixtureTask(t, root, active, "TASK-2", "Done", "Same active task changed")
				want = report{Status: &statusCounts{Done: 1}, Recent: &recentCounts{Updated: 1, ReachedDone: 1}}
			}
			commitFixture(t, root, 5)
			if after := gitFixture(t, root, "rev-parse", "HEAD:"+completed); after != before {
				t.Fatal("fixture migration changed the blob")
			}
			if got := fixtureAggregate(t, root); !reflect.DeepEqual(got, want) {
				t.Fatalf("v2 migration: status %+v recent %+v", got.Status, got.Recent)
			}
			fixtureTask(t, root, "all-projects/tasks/task-1 - duplicate.md", "TASK-1", "To Do", "Staged duplicate")
			gitFixture(t, root, "add", "--all")
			fixtureTask(t, root, completed, "TASK-1", "Waiting", "Dirty archived task")
			fixtureTask(t, root, "all-projects/tasks/task-99 - untracked.md", "TASK-99", "To Do", "Untracked")
			if got := fixtureAggregate(t, root); !reflect.DeepEqual(got, want) {
				t.Fatalf("v2 repeated with dirty state: status %+v recent %+v", got.Status, got.Recent)
			}
		})
	}
}

func TestCompletedValidation(t *testing.T) {
	const completed = "all-projects/completed/task-1 - completed.md"
	for _, kind := range []string{"duplicate archive", "duplicate active", "invalid metadata", "linked folder", "linked task", "file as folder"} {
		t.Run(kind, func(t *testing.T) {
			root := startFixture(t)
			switch kind {
			case "duplicate archive":
				fixtureTask(t, root, completed, "TASK-001", "Done", "Archived")
				fixtureTask(t, root, "all-projects/archive/tasks/task-1 - duplicate.md", "TASK-1", "Done", "Archived twice")
			case "duplicate active":
				fixtureTask(t, root, completed, "TASK-001", "Done", "Archived")
				fixtureTask(t, root, "all-projects/tasks/task-1 - duplicate.md", "TASK-1", "To Do", "Also active")
			case "invalid metadata":
				fixtureTask(t, root, completed, "TASK-1", "null", "Unknown status")
			case "linked folder", "linked task":
				link := filepath.Join(root, completed)
				if kind == "linked folder" {
					link = filepath.Dir(link)
				}
				if err := os.MkdirAll(filepath.Dir(link), 0o700); err != nil {
					t.Fatal(err)
				}
				if err := os.Symlink(t.TempDir(), link); err != nil {
					t.Fatal(err)
				}
			case "file as folder":
				fixtureWrite(t, root, "all-projects/completed", "Not a directory")
			}
			commitFixture(t, root, 30)
			if got := fixtureAggregate(t, root); got.Status != nil || got.Recent != nil {
				t.Fatalf("invalid completed layout produced counts: %+v", got)
			}
		})
	}
}

func TestCompletedEmptyAndMissingBaseline(t *testing.T) {
	for _, folder := range []string{"archive/tasks", "completed"} {
		t.Run(folder, func(t *testing.T) {
			root := startFixture(t)
			fixtureWrite(t, root, "all-projects/"+folder+"/.keep", "")
			commitFixture(t, root, 30)
			want := report{Status: &statusCounts{}, Recent: &recentCounts{}}
			if got := fixtureAggregate(t, root); !reflect.DeepEqual(got, want) {
				t.Fatalf("empty layout: status %+v recent %+v", got.Status, got.Recent)
			}
		})
	}
	root := startFixture(t)
	fixtureTask(t, root, "all-projects/completed/task-1 - completed.md", "TASK-1", "Done", "Archived")
	fixtureTask(t, root, "all-projects/tasks/task-2 - active.md", "TASK-2", "In Review", "Active")
	commitFixture(t, root, 5)
	if got := fixtureAggregate(t, root); !reflect.DeepEqual(got.Status, &statusCounts{InReview: 1}) || got.Recent != nil {
		t.Fatalf("without baseline: status %+v recent %+v", got.Status, got.Recent)
	}
}
