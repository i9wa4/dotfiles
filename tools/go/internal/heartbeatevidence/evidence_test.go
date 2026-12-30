package heartbeatevidence

import (
	"bytes"
	"encoding/json"
	"reflect"
	"strings"
	"testing"
	"time"
)

const legacyFixture = "prompt\n\n## Backlog\n\n{\"status\":{\"to_do\":0,\"in_progress\":0,\"in_review\":0,\"done\":0,\"other\":1},\"recent_15m\":null}\n"

const (
	graphFixture     = `{"project":"fixture-project","session":"fixture-session","version":"panepals v0.33.0","state_root":"private-state-id","server":"private-server-id","as_of":"2026-12-30T20:00:00Z","coverage":"partial"}`
	aggregateFixture = `{"project":"fixture-project","session":"fixture-session","revision":"exact-fixture-revision","as_of":"2026-12-30T20:00:00Z",
  "team_activity":{"teams":{"private-team":{"in_progress":0,"updated_15m":0,"updated_60m":null,"done_15m":0}},
  "unassigned":{"in_progress":0},"unknown":{"in_progress":0},"ambiguous":{"in_progress":0},"stall_candidates":null}}`
)

const nativeFixture = `{"project":"fixture-project","session":"fixture-session","revision":"exact-fixture-revision","as_of":"2026-12-30T20:00:00Z","complete":true,
  "tasks":[{"id":"private-task","ready":false,"blocked":true,"wait":"none","open_question_count":2}]}`

const quotaFixture = `{"provider":"fixture-provider","account":"private-account","workspace":"private-workspace","process":"private-process","session":"fixture-session","observed_at":"2026-12-30T20:00:00Z",
  "windows":[{"window":"primary","remaining_percent":0,"resets_at":"2026-12-30T21:00:00Z"}]}`

func verifiedContext() Context {
	scope := Scope{Project: "fixture-project", Session: "fixture-session"}
	now := time.Date(2026, 12, 30, 20, 0, 30, 0, time.UTC)
	snapshot := Snapshot{Revision: "exact-fixture-revision", AsOf: now.Add(-30 * time.Second)}
	zero := 0
	return Context{
		Scope: scope, Revision: "exact-fixture-revision", Now: now, MaxAge: 5 * time.Minute,
		Bindings:      []Binding{{Scope: scope, Team: "private-team", ObservedAt: now}},
		NativeTaskIDs: []string{"private-task"},
		NativeWaits:   map[string]string{"private-task": "none"},
		FeedbackTasks: map[string]bool{"private-task": true},
		Ready:         []ReadyProof{{Scope: scope, Snapshot: snapshot, TaskID: "private-task", Ready: false}},
		TeamSnapshot:  &TeamSnapshotProof{Scope: scope, Snapshot: snapshot, Team: "private-team", InProgress: 0},
		Windows: []WindowProof{{
			Scope: scope, Snapshot: Snapshot{Revision: "exact-fixture-revision", AsOf: now.Add(-30 * time.Second)},
			Team: "private-team", Start: now.Add(-15*time.Minute - 30*time.Second), End: now.Add(-30 * time.Second),
			Complete: true, AttributionKnown: true, Updated: &zero, Done: &zero,
		}},
		Graph:        &GraphIdentity{Scope: scope, Version: "panepals v0.33.0", StateRoot: "private-state-id", Server: "private-server-id"},
		Quota:        &QuotaIdentity{Provider: "fixture-provider", Account: "private-account", Workspace: "private-workspace", Process: "private-process", Session: scope.Session},
		QuotaWindows: []string{"primary"},
	}
}

func TestEntryRejectsEntireInvalidRecord(t *testing.T) {
	cases := []struct{ name, record, reason string }{
		{"absent", "", "absent"},
		{"malformed", `{"version":1,`, "invalid_record"},
		{"null-envelope", "null", "invalid_record"},
		{"missing-version", `{"graph":` + graphFixture + "}", "invalid_record"},
		{"unsupported", `{"version":2,"graph":` + graphFixture + "}", "unsupported_version"},
		{"wrong-version-type", `{"version":"1","graph":` + graphFixture + "}", "invalid_record"},
		{"trailing-document", `{"version":1} {"version":1}`, "invalid_record"},
		{"duplicate-envelope", `{"version":1,"version":1,"graph":` + graphFixture + "}", "invalid_record"},
		{"duplicate-nested", `{"version":1,"graph":` + graphFixture + `,"committed":{"team_activity":{"teams":{"a":{"updated_60m":0,"updated_60m":1}}}}}`, "invalid_record"},
		{"duplicate-in-array", `{"version":1,"graph":` + graphFixture + `,"native":{"tasks":[{"id":"one","id":"two"}]}}`, "invalid_record"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := Consume([]byte(legacyFixture), []byte(tc.record), verifiedContext())
			if !bytes.Equal(got.Legacy, []byte(legacyFixture)) || got.Reason != tc.reason ||
				!reflect.DeepEqual(got.Local, Local{Version: Version}) {
				t.Fatalf("failure behavior drifted: %+v", got)
			}
		})
	}
}

func TestEntryKeepsIndependentQualifiedSections(t *testing.T) {
	ctx := verifiedContext()
	record := `{"version":1,"graph":` + graphFixture + `,"committed":{"as_of":false},"native":[], "quota":` + quotaFixture + "}"
	result := Consume([]byte(legacyFixture), []byte(record), ctx)
	if result.Reason != "" || result.Local.AsOf != nil || result.Local.Team != nil ||
		result.Local.Native != nil || result.Local.Graph == nil || result.Local.Graph.Coverage != "partial" ||
		len(result.Local.Quota) != 1 || *result.Local.Quota[0].RemainingPercent != 0 {
		t.Fatalf("optional section failure contaminated another section: %+v", result.Local)
	}
}

func TestEntryProjectsZeroNullAndPrivateMetadata(t *testing.T) {
	ctx := verifiedContext()
	record := `{"version":1,"committed":` + aggregateFixture + `,"native":` + nativeFixture + `,"graph":` + graphFixture + `,"quota":` + quotaFixture + "}"
	result := Consume([]byte(legacyFixture), []byte(record), ctx)
	l := result.Local
	if l.Team == nil || !observedZero(l.Team.Updated15) || l.Team.Updated60 != nil || l.Team.StallCandidate != nil ||
		l.LastUpdate != nil || l.Native == nil || !observedZero(l.Native.Ready) ||
		l.Native.Blocked == nil || *l.Native.Blocked != 1 || !observedZero(l.Native.WaitingOwner) ||
		l.Native.FeedbackTasks == nil || *l.Native.FeedbackTasks != 1 || l.Native.OpenQuestions == nil ||
		*l.Native.OpenQuestions != 2 || l.Graph == nil || l.Graph.Freshness != "fresh" || len(l.Quota) != 1 {
		t.Fatalf("projection failed: %+v", l)
	}
	serialized, err := json.Marshal(l)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(result.Legacy, []byte(legacyFixture)) || bytes.Contains(serialized, []byte("private-")) ||
		bytes.Contains(serialized, []byte("fixture-session")) {
		t.Fatal("private identifiers crossed the projection")
	}

	bad := verifiedContext()
	bad.Bindings = append(bad.Bindings, Binding{
		Scope: Scope{Project: bad.Project, Session: "other-session"}, Team: "another", ObservedAt: bad.Now,
	})
	result = Consume([]byte(legacyFixture), []byte(record), bad)
	if result.Reason != "unverified_binding" || result.Local.Team != nil || result.Local.LastUpdate != nil ||
		result.Local.Graph == nil || result.Local.Quota == nil || result.Local.Native == nil {
		t.Fatal("ambiguous team mapping suppressed independent evidence or admitted a team join")
	}
	stale := strings.Replace(graphFixture, "20:00:00Z", "19:00:00Z", 1)
	unprovedOwner := strings.Replace(nativeFixture, `"wait":"none"`, `"wait":"owner"`, 1)
	result = Consume([]byte(legacyFixture), []byte(`{"version":1,"committed":`+aggregateFixture+
		`,"native":`+unprovedOwner+`,"graph":`+stale+`,"quota":`+
		strings.Replace(quotaFixture, "private-account", "wrong-account", 1)+"}"), ctx)
	l = result.Local
	if l.Graph == nil || l.Graph.Freshness != "stale" || l.Graph.Coverage != "" || l.Quota != nil ||
		l.Native == nil || l.Native.WaitingOwner != nil {
		t.Fatal("stale or unproved evidence became known")
	}
}

func TestConsumerIsSeparateFromSingleEnqueue(t *testing.T) {
	// The consumer has no callback. An adapter can forward the returned
	// legacy payload through its one existing dispatch even on bad input.
	legacy := []byte(legacyFixture)
	calls := 0
	enqueue := func(payload []byte) {
		calls++
		if !bytes.Equal(payload, []byte(legacyFixture)) {
			t.Fatal("different legacy payload")
		}
	}
	result := Consume(legacy, []byte(`{"version":2}`), verifiedContext())
	if calls != 0 {
		t.Fatal("consumer performed external work")
	}
	legacy[0] = 'X'
	enqueue(result.Legacy)
	if calls != 1 {
		t.Fatal("adapter fixture did not enqueue exactly once")
	}
}

func TestEntryRequiresFirstParentAndCompleteAttributedWindows(t *testing.T) {
	ctx := verifiedContext()
	asOf := ctx.Now.Add(-30 * time.Second)
	update := asOf.Add(-10 * time.Minute)
	proof := FirstParentUpdate{
		Scope: ctx.Scope, Snapshot: Snapshot{Revision: ctx.Revision, AsOf: asOf},
		TaskID: "TASK-fixture", RevisionAtUpdate: "contributing-commit", CommittedAt: update,
	}
	zero, stalled := 0, true
	full := WindowProof{
		Scope: ctx.Scope, Snapshot: proof.Snapshot, Team: "private-team",
		Start: asOf.Add(-time.Hour), End: asOf, Complete: true, AttributionKnown: true,
		Updated: &zero, StallCandidate: &stalled,
	}
	ctx.TeamSnapshot.InProgress = 1
	// TEAM quiet in the retained #844 cutoff and archive-migration fixtures
	// keeps one in-progress task and three observed zero counters. The same
	// stable task ID survives the producer's rename/archive continuity.
	activity := `{"teams":{"private-team":{"in_progress":1,"updated_15m":0,"updated_60m":0,"done_15m":0}},
	  "unassigned":{"in_progress":0,"updated_60m":0},"ambiguous":{"in_progress":0,"updated_60m":0},
	  "unknown":{"in_progress":0,"updated_60m":0},"stall_candidates":["private-team"]}`
	source := `{"version":1,"committed":{"project":"fixture-project","session":"fixture-session",
	  "revision":"exact-fixture-revision","as_of":"2026-12-30T20:00:00Z","team_activity":` + activity +
		`,"last_update":{"task_id":"TASK-fixture","revision":"contributing-commit","committed_at":"2026-12-30T19:50:00Z"}},"graph":` + graphFixture + "}"
	ctx.Windows = append(ctx.Windows, full)
	ctx.LastUpdate = &proof
	result := Consume([]byte(legacyFixture), []byte(source), ctx).Local
	if result.LastUpdate == nil || !result.LastUpdate.Equal(update) || result.Team == nil ||
		!observedZero(result.Team.Updated60) || result.Team.StallCandidate == nil || !*result.Team.StallCandidate {
		t.Fatalf("qualified first-parent evidence lost: %+v", result)
	}
	for _, tc := range []struct {
		name  string
		alter func(*Context)
	}{
		{"no first-parent witness", func(c *Context) { c.LastUpdate = nil }},
		{"different stable task", func(c *Context) { p := *c.LastUpdate; p.TaskID = "other"; c.LastUpdate = &p }},
		{"different revision", func(c *Context) { p := *c.LastUpdate; p.RevisionAtUpdate = "other"; c.LastUpdate = &p }},
		{"different commit time", func(c *Context) { p := *c.LastUpdate; p.CommittedAt = update.Add(time.Second); c.LastUpdate = &p }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := ctx
			tc.alter(&c)
			got := Consume([]byte(legacyFixture), []byte(source), c).Local
			if got.LastUpdate != nil || got.Team == nil || got.Graph == nil {
				t.Fatalf("failed provenance contaminated independent fields: %+v", got)
			}
		})
	}
	for _, tc := range []struct {
		name  string
		alter func(*WindowProof)
	}{
		{"incomplete", func(w *WindowProof) { w.Complete = false }},
		{"unattributed", func(w *WindowProof) { w.AttributionKnown = false }},
		{"wrong anchor", func(w *WindowProof) { w.Start = w.Start.Add(time.Second) }},
		{"wrong team", func(w *WindowProof) { w.Team = "another" }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := ctx
			last := full
			tc.alter(&last)
			c.Windows = []WindowProof{ctx.Windows[0], last}
			got := Consume([]byte(legacyFixture), []byte(source), c).Local
			if got.Team == nil || got.Team.Updated60 != nil || got.Team.StallCandidate != nil ||
				!observedZero(got.Team.Updated15) || got.LastUpdate == nil || got.Graph == nil {
				t.Fatalf("bad long window was accepted or suppressed independent evidence: %+v", got)
			}
		})
	}
}

func TestEntryRequiresIndependentNativeWaitAndFeedbackEvidence(t *testing.T) {
	ctx := verifiedContext()
	ctx.NativeTaskIDs = []string{"ready", "ci-wait", "assignee-wait"}
	ctx.NativeWaits = map[string]string{"ready": "none", "ci-wait": "ci", "assignee-wait": "assignee"}
	ctx.FeedbackTasks = map[string]bool{"ready": false, "ci-wait": false, "assignee-wait": true}
	snapshot := Snapshot{Revision: ctx.Revision, AsOf: ctx.Now.Add(-30 * time.Second)}
	ctx.Ready = []ReadyProof{
		{Scope: ctx.Scope, Snapshot: snapshot, TaskID: "ready", Ready: true},
		{Scope: ctx.Scope, Snapshot: snapshot, TaskID: "ci-wait", Ready: false},
		{Scope: ctx.Scope, Snapshot: snapshot, TaskID: "assignee-wait", Ready: false},
	}
	native := `{"project":"fixture-project","session":"fixture-session","revision":"exact-fixture-revision","as_of":"2026-12-30T20:00:00Z","complete":true,
	  "tasks":[{"id":"ready","ready":true,"blocked":false,"wait":"none","open_question_count":0},
	  {"id":"ci-wait","ready":false,"blocked":true,"wait":"ci","open_question_count":4},
	  {"id":"assignee-wait","ready":false,"blocked":true,"wait":"assignee","open_question_count":0}]}`
	expired := strings.Replace(quotaFixture, "21:00:00Z", "20:00:00Z", 1)
	record := `{"version":1,"committed":` + aggregateFixture + `,"native":` + native +
		`,"graph":` + graphFixture + `,"quota":` + expired + "}"
	got := Consume([]byte(legacyFixture), []byte(record), ctx).Local
	if got.Native == nil || got.Native.Ready == nil || *got.Native.Ready != 1 ||
		got.Native.WaitingCI == nil || *got.Native.WaitingCI != 1 ||
		got.Native.WaitingAssignee == nil || *got.Native.WaitingAssignee != 1 ||
		got.Native.FeedbackTasks == nil || *got.Native.FeedbackTasks != 1 ||
		got.Native.OpenQuestions == nil || *got.Native.OpenQuestions != 4 ||
		got.Quota != nil || got.Graph == nil {
		t.Fatalf("wrong native authority or expiry projection: %+v", got)
	}
	for _, id := range []string{"ci-wait", "assignee-wait"} {
		t.Run(id, func(t *testing.T) {
			c := ctx
			c.NativeWaits = map[string]string{"ready": "none", "ci-wait": "ci", "assignee-wait": "assignee"}
			delete(c.NativeWaits, id)
			c.FeedbackTasks = nil
			got := Consume([]byte(legacyFixture), []byte(record), c).Local
			if got.Native == nil || got.Native.WaitingCI != nil || got.Native.WaitingAssignee != nil ||
				got.Native.FeedbackTasks != nil || got.Native.OpenQuestions == nil ||
				*got.Native.OpenQuestions != 4 || got.Native.Ready == nil || *got.Native.Ready != 1 ||
				got.Graph == nil || got.Team == nil {
				t.Fatalf("unproved wait/feedback became known or suppressed verified data: %+v", got)
			}
		})
	}
}

func TestReadyRequiresIndependentTaskScopeRevisionAndValue(t *testing.T) {
	ctx := verifiedContext()
	snap := Snapshot{Revision: ctx.Revision, AsOf: ctx.Now.Add(-30 * time.Second)}
	expected := ReadyProof{Scope: ctx.Scope, Snapshot: snap, TaskID: "private-task", Ready: true}
	native := strings.Replace(strings.Replace(nativeFixture, `"ready":false`, `"ready":true`, 1), `"blocked":true`, `"blocked":false`, 1)
	record := `{"version":1,"committed":` + aggregateFixture + `,"native":` + native +
		`,"graph":` + graphFixture + `,"quota":` + quotaFixture + "}"
	for _, tc := range []struct {
		name  string
		proof []ReadyProof
		known bool
	}{
		{"exact positive", []ReadyProof{expected}, true},
		{"missing", nil, false},
		{"wrong task", []ReadyProof{{Scope: ctx.Scope, Snapshot: snap, TaskID: "unrelated", Ready: true}}, false},
		{"wrong scope", []ReadyProof{{Scope: Scope{Project: ctx.Project, Session: "other"}, Snapshot: snap, TaskID: expected.TaskID, Ready: true}}, false},
		{"wrong revision", []ReadyProof{{Scope: ctx.Scope, Snapshot: Snapshot{Revision: "other", AsOf: snap.AsOf}, TaskID: expected.TaskID, Ready: true}}, false},
		{"wrong observation", []ReadyProof{{Scope: ctx.Scope, Snapshot: Snapshot{Revision: snap.Revision, AsOf: snap.AsOf.Add(-time.Second)}, TaskID: expected.TaskID, Ready: true}}, false},
		{"wrong value", []ReadyProof{{Scope: ctx.Scope, Snapshot: snap, TaskID: expected.TaskID, Ready: false}}, false},
		{"duplicate", []ReadyProof{expected, expected}, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := ctx
			c.Ready = tc.proof
			got := Consume([]byte(legacyFixture), []byte(record), c)
			if got.Local.Native == nil || (got.Local.Native.Ready != nil) != tc.known ||
				(tc.known && *got.Local.Native.Ready != 1) || got.Local.Native.FeedbackTasks == nil ||
				got.Local.Graph == nil || got.Local.Quota == nil || string(got.Legacy) != legacyFixture {
				t.Fatalf("wrong Ready or independent result: %+v", got.Local)
			}
		})
	}
}

func TestTeamObservationRejectsAlteredValuesWithUnchangedMetadata(t *testing.T) {
	ctx := verifiedContext()
	zero, one, yes := 0, 1, true
	w := ctx.Windows[0]
	w.Start = w.End.Add(-time.Hour)
	w.Updated, w.StallCandidate = &zero, &yes
	ctx.Windows = append(ctx.Windows, w)
	ctx.TeamSnapshot.InProgress = one
	values := `{"project":"fixture-project","session":"fixture-session","revision":"exact-fixture-revision","as_of":"2026-12-30T20:00:00Z",
	  "team_activity":{"teams":{"private-team":{"in_progress":1,"updated_15m":0,"updated_60m":0,"done_15m":0}},
	  "unassigned":{"in_progress":0,"updated_60m":0},"unknown":{"in_progress":0,"updated_60m":0},
	  "ambiguous":{"in_progress":0,"updated_60m":0},"stall_candidates":["private-team"]}}`
	for _, tc := range []struct {
		name, old, new string
	}{
		{"verified", "", ""},
		{"in-progress", `"in_progress":1`, `"in_progress":2`},
		{"short updates", `"updated_15m":0`, `"updated_15m":7`},
		{"short Done", `"done_15m":0`, `"done_15m":7`},
		{"long updates", `"updated_60m":0`, `"updated_60m":7`},
		{"stall candidate", `["private-team"]`, `[]`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			committed := values
			if tc.old != "" {
				committed = strings.Replace(committed, tc.old, tc.new, 1)
			}
			record := `{"version":1,"committed":` + committed + `,"graph":` + graphFixture + `,"quota":` + quotaFixture + "}"
			result := Consume([]byte(legacyFixture), []byte(record), ctx)
			team := result.Local.Team
			if result.Local.Graph == nil || result.Local.Quota == nil || string(result.Legacy) != legacyFixture {
				t.Fatal("tampering affected an independent section or the legacy bytes")
			}
			if tc.name == "in-progress" {
				if team != nil {
					t.Fatal("altered InProgress admitted")
				}
				return
			}
			if team == nil || team.InProgress == nil || *team.InProgress != 1 ||
				(team.Updated15 == nil) != (tc.name == "short updates") ||
				(team.Done15 == nil) != (tc.name == "short Done") ||
				(team.Updated60 == nil) != (tc.name == "long updates") ||
				(team.StallCandidate == nil) != (tc.name == "long updates" || tc.name == "stall candidate") {
				t.Fatalf("altered values admitted or independent values lost: %+v", team)
			}
		})
	}
}
