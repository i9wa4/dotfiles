package main

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

func teamFixture(t *testing.T, root, path, id, status, assignment, body string) {
	t.Helper()
	fixtureWrite(t, root, path, "---\nid: "+id+"\nstatus: "+status+"\n"+assignment+"---\n"+body+"\n")
}

func checkTeamCount(t *testing.T, got teamCounts, inProgress, updated15, updated60, done15 int) {
	t.Helper()
	if got.InProgress != inProgress || got.Updated15 == nil || *got.Updated15 != updated15 ||
		got.Updated60 == nil || *got.Updated60 != updated60 || got.Done15 == nil || *got.Done15 != done15 {
		t.Fatalf("team counts = %+v; want %d, %d, %d, %d", got, inProgress, updated15, updated60, done15)
	}
}

func TestTeamActivityAndCutoffs(t *testing.T) {
	root := startFixture(t)
	move := "all-projects/tasks/task-1 - moving.md"
	still := "all-projects/tasks/task-2 - still.md"
	active := "all-projects/tasks/task-3 - active.md"
	open := "all-projects/tasks/task-4 - unassigned.md"
	teamFixture(t, root, move, "TASK-1", "In Progress", "labels:\n  - team:alpha\n", "baseline")
	teamFixture(t, root, still, "TASK-2", "In Progress", "labels:\n- 'team:quiet'\n", "baseline")
	teamFixture(t, root, active, "TASK-3", "In Progress", "labels: [team:active, ordinary]\n", "baseline")
	teamFixture(t, root, open, "TASK-4", "To Do", "assignee: []\nlabels: []\n", "baseline")
	commitFixture(t, root, 70)
	teamFixture(t, root, still, "TASK-2", "In Progress", "labels:\n- 'team:quiet'\n", "at 60-minute cutoff")
	commitFixture(t, root, 60)
	teamFixture(t, root, active, "TASK-3", "In Progress", "labels: [team:active, ordinary]\n", "at 15-minute cutoff")
	commitFixture(t, root, 15)
	teamFixture(t, root, move, "TASK-1", "Done", "labels: [team:beta]\n", "reassigned and completed")
	teamFixture(t, root, open, "TASK-4", "In Progress", "assignee: []\nlabels: []\n", "unassigned")
	commitFixture(t, root, 14)
	teamFixture(t, root, move, "TASK-1", "Done", "labels: [team:beta]\n", "same task updated again")
	commitFixture(t, root, 5)

	got := fixtureRun(t, root)
	if !reflect.DeepEqual(got.Status, &statusCounts{InProgress: 3, Done: 1}) ||
		!reflect.DeepEqual(got.Recent, &recentCounts{Updated: 2, ReachedDone: 1}) {
		t.Fatalf("aggregate behavior changed: %+v", got)
	}
	checkTeamCount(t, got.Teams.Teams["alpha"], 0, 1, 1, 0)
	checkTeamCount(t, got.Teams.Teams["beta"], 0, 1, 1, 1)
	checkTeamCount(t, got.Teams.Teams["quiet"], 1, 0, 0, 0)
	checkTeamCount(t, got.Teams.Teams["active"], 1, 0, 1, 0)
	checkTeamCount(t, got.Teams.Unassigned, 1, 1, 1, 0)
	if !reflect.DeepEqual(got.Teams.StallCandidates, []string{"quiet"}) {
		t.Fatalf("stall candidates = %v", got.Teams.StallCandidates)
	}
}

func TestTeamActivityUnresolvedAndIncomplete(t *testing.T) {
	root := startFixture(t)
	known := "all-projects/tasks/task-1 - known.md"
	unresolved := "all-projects/tasks/task-2 - example.md"
	ambiguous := "all-projects/tasks/task-3 - example.md"
	teamFixture(t, root, known, "TASK-1", "In Progress", "labels: [team:alpha]\n", "baseline")
	commitFixture(t, root, 30)
	got := fixtureRun(t, root)
	if got.Recent == nil || got.Teams.Teams["alpha"].Updated15 == nil ||
		got.Teams.Teams["alpha"].Updated60 != nil || got.Teams.StallCandidates != nil {
		t.Fatalf("missing 60m baseline was treated as known: %+v", got.Teams)
	}

	root = startFixture(t)
	teamFixture(t, root, known, "TASK-1", "In Progress", "labels: [team:alpha]\n", "baseline")
	commitFixture(t, root, 70)
	teamFixture(t, root, unresolved, "TASK-2", "In Progress", "assignee:\n  - '@fixture'\n", "unknown team")
	teamFixture(t, root, ambiguous, "TASK-3", "In Progress", "labels: [team:alpha, team:beta]\n", "multiple teams")
	commitFixture(t, root, 10)
	got = fixtureRun(t, root)
	checkTeamCount(t, got.Teams.Unknown, 1, 1, 1, 0)
	checkTeamCount(t, got.Teams.Ambiguous, 1, 1, 1, 0)
	if got.Teams.StallCandidates != nil {
		t.Fatalf("unresolved attribution produced stall candidates: %v", got.Teams.StallCandidates)
	}
}

func TestQuotedTeamLabelPreventsFalseStall(t *testing.T) {
	root := startFixture(t)
	quoted := "all-projects/tasks/task-1 - quoted.md"
	bare := "all-projects/tasks/task-2 - bare.md"
	teamFixture(t, root, quoted, "TASK-1", "In Progress", "\"labels\": [team:alpha]\n", "baseline")
	teamFixture(t, root, bare, "TASK-2", "In Progress", "labels: [team:alpha]\n", "baseline")
	commitFixture(t, root, 70)
	teamFixture(t, root, quoted, "TASK-1", "In Progress", "\"labels\": [team:alpha]\n", "recent activity")
	commitFixture(t, root, 5)

	got := fixtureRun(t, root)
	if got.Recent == nil || got.Recent.Updated != 1 {
		t.Fatalf("aggregate updated count = %+v, want 1", got.Recent)
	}
	checkTeamCount(t, got.Teams.Teams["alpha"], 2, 1, 1, 0)
	if len(got.Teams.StallCandidates) != 0 {
		t.Fatalf("recently active alpha reported as stalled: %v", got.Teams.StallCandidates)
	}
}

func TestTaskAssignment(t *testing.T) {
	cases := []struct {
		header string
		want   assignment
	}{
		{"labels:\n  - team:first\n  - team:first\n", assignment{knownTeam, "first"}},
		{"labels: ['team:first', 'team:second']\n", assignment{kind: ambiguous}},
		{"labels: {broken: true}\n", assignment{kind: unknown}},
		{"labels: [team:first]\nlabels: []\n", assignment{kind: unknown}},
		{"\"labels\": [team:first]\n", assignment{knownTeam, "first"}},
		{"'labels': [team:first]\n", assignment{knownTeam, "first"}},
		{"\"title: with punctuation\": fixture\nlabels: [team:first]\n", assignment{knownTeam, "first"}},
		{"labels: [team:first]\n'labels': []\n", assignment{kind: unknown}},
		{"\"assignee\": '@fixture'\n", assignment{kind: unknown}},
		{"<<: *fixture\n", assignment{kind: unknown}},
		{"? labels\n: [team:first]\n", assignment{kind: unknown}},
		{"assignee: '@fixture'\n", assignment{kind: unknown}},
		{"assignee: []\nlabels: []\n", assignment{kind: unassigned}},
	}
	for _, test := range cases {
		if got := taskAssignment([]byte(test.header)); got != test.want {
			t.Errorf("assignment for %q = %+v, want %+v", test.header, got, test.want)
		}
	}
}

func TestTeamActivityAcrossArchiveLayouts(t *testing.T) {
	root := startFixture(t)
	oldPath := "all-projects/archive/tasks/task-1 - finished.md"
	newPath := "all-projects/completed/task-1 - finished.md"
	active := "all-projects/tasks/task-2 - active.md"
	teamFixture(t, root, oldPath, "TASK-1", "Done", "labels:\n- team:alpha\n", "preserved")
	teamFixture(t, root, active, "TASK-2", "In Progress", "labels: [team:alpha]\n", "quiet")
	commitFixture(t, root, 70)
	before := fixtureRun(t, root)
	if err := os.MkdirAll(filepath.Dir(filepath.Join(root, newPath)), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.Rename(filepath.Join(root, oldPath), filepath.Join(root, newPath)); err != nil {
		t.Fatal(err)
	}
	commitFixture(t, root, 5)
	after := fixtureRun(t, root)
	if !reflect.DeepEqual(before, after) {
		t.Fatalf("archive layout migration changed counts: before=%+v after=%+v", before, after)
	}
	checkTeamCount(t, after.Teams.Teams["alpha"], 1, 0, 0, 0)
	if !reflect.DeepEqual(after.Teams.StallCandidates, []string{"alpha"}) {
		t.Fatalf("stall candidates = %v", after.Teams.StallCandidates)
	}
}
