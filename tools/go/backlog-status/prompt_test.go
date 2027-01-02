package main

import (
	"bytes"
	"strings"
	"testing"
)

func TestPromptOutput(t *testing.T) {
	root := startFixture(t)
	fixtureWrite(t, root, "all-projects/tasks/task-1 - fixture.md", "---\nid: TASK-1\nstatus: In Progress\nlabels: [team:alpha]\n---\nPrivate fixture text.\n")
	commitFixture(t, root, 70)
	fixtureWrite(t, root, "all-projects/tasks/task-2 - fixture.md", "---\nid: TASK-2\nstatus: In Review\nlabels: [team:beta]\n---\nPrivate CI wait fixture text.\n")
	commitFixture(t, root, 5)

	const want = "## Backlog status\n\n" +
		"- Board snapshot: 0 to do, 1 in progress, 1 in review, 0 done, 0 other.\n" +
		"- Last 15 minutes: 1 updated, 1 new, 0 reached Done.\n" +
		"- Team alpha: 1 in progress, 0 updated in 15m, 0 updated in 60m, 0 reached Done in 15m.\n" +
		"- Team beta: 0 in progress, 1 updated in 15m, 1 updated in 60m, 0 reached Done in 15m.\n" +
		"- In-progress attribution: 0 unassigned, 0 ambiguous, 0 unknown.\n"

	for range 2 {
		var stdout, stderr bytes.Buffer
		if code := run([]string{"--prompt"}, root, fixtureNow, &stdout, &stderr); code != 0 || stderr.Len() != 0 {
			t.Fatalf("prompt exit %d stderr %q", code, stderr.String())
		}
		if got := stdout.String(); got != want {
			t.Fatalf("prompt mismatch\nwant:\n%s\ngot:\n%s", want, got)
		}
	}
	t.Log("\n" + want)
}

func TestPromptUnknownAndObservedZero(t *testing.T) {
	var output strings.Builder
	if err := writePrompt(&output, report{}); err != nil {
		t.Fatal(err)
	}
	const unknown = "## Backlog status\n\n- Board status: unknown.\n- Last 15 minutes: unknown.\n- Team activity: unknown.\n"
	if output.String() != unknown {
		t.Fatalf("missing observations became known: %q", output.String())
	}

	output.Reset()
	zero := 0
	teams := &teamReport{
		Teams: map[string]teamCounts{
			"alpha": {Updated60: &zero},
			"zeta":  {InProgress: 1},
		},
		StallCandidates: []string{"zeta"},
	}
	if err := writePrompt(&output, report{Teams: teams}); err != nil {
		t.Fatal(err)
	}
	const want = "## Backlog status\n\n- Board status: unknown.\n- Last 15 minutes: unknown.\n" +
		"- Team alpha: 0 in progress, unknown updated in 15m, 0 updated in 60m, unknown reached Done in 15m.\n" +
		"- Team zeta: 1 in progress, unknown updated in 15m, unknown updated in 60m, unknown reached Done in 15m.\n" +
		"- In-progress attribution: 0 unassigned, 0 ambiguous, 0 unknown.\n"
	if output.String() != want {
		t.Fatalf("partial observations mismatch:\n%s", output.String())
	}
}
