// Package heartbeatevidence projects supplied evidence for a local reminder.
package heartbeatevidence

import (
	"bytes"
	"encoding/json/jsontext"
	"math"
	"slices"
	"time"

	json "encoding/json/v2"
)

const Version = 1

type Scope struct {
	Project string `json:"project"`
	Session string `json:"session"`
}

type Binding struct {
	Scope
	Team       string
	ObservedAt time.Time
}

// Context is populated by the caller from independently verified evidence.
// The input record cannot create or relax any of these bindings.
type Context struct {
	Scope
	Revision      string
	Now           time.Time
	MaxAge        time.Duration
	Bindings      []Binding
	NativeTaskIDs []string
	NativeWaits   map[string]string
	FeedbackTasks map[string]bool
	LastUpdate    *FirstParentUpdate
	Windows       []WindowProof
	TeamSnapshot  *TeamSnapshotProof
	Ready         []ReadyProof
	Graph         *GraphIdentity
	Quota         *QuotaIdentity
	QuotaWindows  []string
}

type Snapshot struct {
	Revision string    `json:"revision"`
	AsOf     time.Time `json:"as_of"`
}

type TeamCounts struct {
	InProgress *int `json:"in_progress"`
	Updated15  *int `json:"updated_15m"`
	Updated60  *int `json:"updated_60m"`
	Done15     *int `json:"done_15m"`
}

type TeamActivity struct {
	Teams           map[string]TeamCounts `json:"teams"`
	Unassigned      TeamCounts            `json:"unassigned"`
	Ambiguous       TeamCounts            `json:"ambiguous"`
	Unknown         TeamCounts            `json:"unknown"`
	StallCandidates []string              `json:"stall_candidates"`
}

// FirstParentUpdate is the independently verified last qualifying task
// update for a scoped snapshot, including continuity across a move.
type FirstParentUpdate struct {
	Scope
	Snapshot
	TaskID, RevisionAtUpdate string
	CommittedAt              time.Time
}

// WindowProof binds an independently checked, complete, attributable
// first-parent window to the selected team and committed snapshot.
type TeamSnapshotProof struct {
	Scope
	Snapshot
	Team       string
	InProgress int
}

type ReadyProof struct {
	Scope
	Snapshot
	TaskID string
	Ready  bool
}

type WindowProof struct {
	Scope
	Snapshot
	Team             string
	Start, End       time.Time
	Complete         bool
	AttributionKnown bool
	Updated          *int
	Done             *int
	StallCandidate   *bool
}

type committedRecord struct {
	Snapshot
	Scope
	Activity   *TeamActivity `json:"team_activity"`
	LastUpdate *commitUpdate `json:"last_update"`
}

type commitUpdate struct {
	TaskID      string    `json:"task_id"`
	Revision    string    `json:"revision"`
	CommittedAt time.Time `json:"committed_at"`
}

type nativeRecord struct {
	Snapshot
	Scope
	Complete bool        `json:"complete"`
	Tasks    []nativeRow `json:"tasks"`
}

type nativeRow struct {
	ID                string `json:"id"`
	Ready             *bool  `json:"ready"`
	Blocked           *bool  `json:"blocked"`
	Wait              string `json:"wait"`
	OpenQuestionCount *int   `json:"open_question_count"`
}

type GraphIdentity struct {
	Scope
	Version   string `json:"version"`
	StateRoot string `json:"state_root"`
	Server    string `json:"server"`
}

type graphRecord struct {
	GraphIdentity
	AsOf     time.Time `json:"as_of"`
	Coverage string    `json:"coverage"`
}

type QuotaIdentity struct {
	Provider  string `json:"provider"`
	Account   string `json:"account"`
	Workspace string `json:"workspace"`
	Process   string `json:"process"`
	Session   string `json:"session"`
}

type quotaRecord struct {
	QuotaIdentity
	ObservedAt time.Time     `json:"observed_at"`
	Windows    []QuotaWindow `json:"windows"`
}

type QuotaWindow struct {
	Name             string    `json:"window"`
	RemainingPercent *float64  `json:"remaining_percent"`
	ResetsAt         time.Time `json:"resets_at"`
}

type TeamSummary struct {
	TeamCounts
	StallCandidate *bool `json:"stall_candidate"`
}

type NativeSummary struct {
	Ready           *int `json:"ready"`
	Blocked         *int `json:"blocked"`
	FeedbackTasks   *int `json:"feedback_tasks"`
	OpenQuestions   *int `json:"open_questions"`
	WaitingCI       *int `json:"waiting_ci"`
	WaitingOwner    *int `json:"waiting_owner"`
	WaitingAssignee *int `json:"waiting_assignee"`
}

type GraphSummary struct {
	AsOf      time.Time `json:"as_of"`
	Coverage  string    `json:"coverage"`
	Freshness string    `json:"freshness"`
}

type Local struct {
	Version    int            `json:"version"`
	AsOf       *time.Time     `json:"as_of"`
	LastUpdate *time.Time     `json:"last_update"`
	Team       *TeamSummary   `json:"team"`
	Native     *NativeSummary `json:"native"`
	Graph      *GraphSummary  `json:"graph"`
	Quota      []QuotaWindow  `json:"quota"`
}

type Result struct {
	Legacy []byte
	Local  Local
	Reason string // Local only. Never append to the legacy payload.
}

type envelope struct {
	Version   *int           `json:"version"`
	Committed jsontext.Value `json:"committed"`
	Native    jsontext.Value `json:"native"`
	Graph     jsontext.Value `json:"graph"`
	Quota     jsontext.Value `json:"quota"`
}

// Consume preserves the legacy bytes for the caller's existing delivery
// route. It performs no acquisition, filesystem access or delivery.
func Consume(legacy, evidence []byte, ctx Context) Result {
	out := Result{Legacy: bytes.Clone(legacy), Local: Local{Version: Version}}
	if len(bytes.TrimSpace(evidence)) == 0 {
		out.Reason = "absent"
		return out
	}

	var record *envelope
	// Validate the entire JSON value before any section is decoded. A
	// duplicate name anywhere invalidates the complete record.
	if !jsontext.Value(evidence).IsValid() ||
		json.Unmarshal(evidence, &record, json.RejectUnknownMembers(true)) != nil ||
		record == nil || record.Version == nil {
		out.Reason = "invalid_record"
		return out
	}
	if *record.Version != Version {
		out.Reason = "unsupported_version"
		return out
	}

	team, bound := ctx.team()
	if !bound {
		out.Reason = "unverified_binding"
	}
	if committed := section[committedRecord](record.Committed); committed != nil &&
		ctx.Project != "" && ctx.Session != "" && committed.Scope == ctx.Scope &&
		ctx.Revision != "" && committed.Revision == ctx.Revision && ctx.fresh(committed.AsOf) {
		asOf := committed.AsOf.UTC()
		out.Local.AsOf = &asOf
		if bound {
			out.Local.LastUpdate = ctx.lastUpdate(committed)
			out.Local.Team = ctx.teamSummary(committed, team)
		}
		if native := section[nativeRecord](record.Native); native != nil && native.Scope == ctx.Scope &&
			native.Complete && native.Revision == ctx.Revision && native.AsOf.Equal(asOf) {
			out.Local.Native = nativeSummary(native, ctx)
		}
	}
	out.Local.Graph = ctx.graph(section[graphRecord](record.Graph))
	out.Local.Quota = ctx.quota(section[quotaRecord](record.Quota))
	return out
}

func section[T any](raw jsontext.Value) *T {
	var value *T
	if len(raw) == 0 || json.Unmarshal(raw, &value, json.RejectUnknownMembers(true)) != nil {
		return nil
	}
	return value
}

func (ctx Context) fresh(t time.Time) bool {
	return !ctx.Now.IsZero() && ctx.MaxAge > 0 && !t.IsZero() &&
		!t.After(ctx.Now) && ctx.Now.Sub(t) <= ctx.MaxAge
}

func (ctx Context) team() (string, bool) {
	if ctx.Project == "" || ctx.Session == "" {
		return "", false
	}
	team := ""
	for _, binding := range ctx.Bindings {
		if !ctx.fresh(binding.ObservedAt) {
			continue
		}
		if binding.Scope != ctx.Scope {
			if binding.Project == ctx.Project || binding.Session == ctx.Session {
				return "", false
			}
			continue
		}
		if binding.Team == "" || (team != "" && team != binding.Team) {
			return "", false
		}
		team = binding.Team
	}
	return team, team != ""
}

func (ctx Context) lastUpdate(committed *committedRecord) *time.Time {
	got, proof := committed.LastUpdate, ctx.LastUpdate
	if got == nil || proof == nil || proof.Scope != ctx.Scope ||
		proof.Revision != committed.Revision || !proof.AsOf.Equal(committed.AsOf) ||
		got.TaskID == "" || got.TaskID != proof.TaskID || got.Revision == "" ||
		got.Revision != proof.RevisionAtUpdate || got.CommittedAt.IsZero() ||
		!got.CommittedAt.Equal(proof.CommittedAt) || got.CommittedAt.After(committed.AsOf) {
		return nil
	}
	utc := got.CommittedAt.UTC()
	return &utc
}

func (ctx Context) completeWindow(committed *committedRecord, team string, duration time.Duration) *WindowProof {
	var matched *WindowProof
	for _, proof := range ctx.Windows {
		if proof.Scope == ctx.Scope && proof.Team == team && proof.Revision == committed.Revision &&
			proof.AsOf.Equal(committed.AsOf) && proof.End.Equal(committed.AsOf) &&
			proof.Start.Equal(committed.AsOf.Add(-duration)) &&
			proof.Complete && proof.AttributionKnown {
			if matched != nil {
				return nil
			}
			matched = &proof
		}
	}
	return matched
}

func (ctx Context) teamSummary(committed *committedRecord, team string) *TeamSummary {
	activity, snapshot := committed.Activity, ctx.TeamSnapshot
	if activity == nil || snapshot == nil || snapshot.Scope != ctx.Scope || snapshot.Team != team ||
		snapshot.Revision != committed.Revision || !snapshot.AsOf.Equal(committed.AsOf) {
		return nil
	}
	counts, ok := activity.Teams[team]
	if !ok || counts.InProgress == nil || snapshot.InProgress != *counts.InProgress ||
		!validCounts(counts) || !validCounts(activity.Ambiguous) ||
		!validCounts(activity.Unknown) || !validCounts(activity.Unassigned) {
		return nil
	}

	short := ctx.completeWindow(committed, team, 15*time.Minute)
	if short == nil {
		counts.Updated15, counts.Done15 = nil, nil
	} else {
		counts.Updated15 = matchingCount(counts.Updated15, short.Updated)
		counts.Done15 = matchingCount(counts.Done15, short.Done)
	}
	long := ctx.completeWindow(committed, team, time.Hour)
	if long == nil {
		counts.Updated60 = nil
	} else {
		counts.Updated60 = matchingCount(counts.Updated60, long.Updated)
	}
	out := &TeamSummary{TeamCounts: counts}
	if long == nil || long.StallCandidate == nil || activity.StallCandidates == nil ||
		counts.Updated60 == nil || !observedZero(activity.Unknown.InProgress) ||
		!observedZero(activity.Ambiguous.InProgress) || !observedZero(activity.Unknown.Updated60) ||
		!observedZero(activity.Ambiguous.Updated60) {
		return out
	}
	stall := slices.Contains(activity.StallCandidates, team)
	if stall == *long.StallCandidate && stall == (*counts.InProgress > 0 && observedZero(counts.Updated60)) {
		out.StallCandidate = &stall
	}
	return out
}

func matchingCount(value, trusted *int) *int {
	if value == nil || trusted == nil || *value != *trusted {
		return nil
	}
	return value
}

func observedZero(n *int) bool { return n != nil && *n == 0 }

func validCounts(c TeamCounts) bool {
	for _, n := range []*int{c.InProgress, c.Updated15, c.Updated60, c.Done15} {
		if n != nil && *n < 0 {
			return false
		}
	}
	return true
}

func (ctx Context) readyProofs(n *nativeRecord) map[string]*ReadyProof {
	proofs := make(map[string]*ReadyProof, len(ctx.Ready))
	for _, proof := range ctx.Ready {
		if proof.TaskID == "" || proof.Scope != n.Scope || proof.Revision != n.Revision || !proof.AsOf.Equal(n.AsOf) {
			continue
		}
		if _, duplicate := proofs[proof.TaskID]; duplicate {
			proofs[proof.TaskID] = nil
			continue
		}
		proofs[proof.TaskID] = &proof
	}
	return proofs
}

func nativeSummary(n *nativeRecord, ctx Context) *NativeSummary {
	if n.Tasks == nil || len(n.Tasks) != len(ctx.NativeTaskIDs) {
		return nil
	}
	var out NativeSummary
	ready, blocked, ci, owner, assignee, feedback, questions := 0, 0, 0, 0, 0, 0, 0
	readyKnown, blockedKnown, waitsKnown, feedbackKnown, questionsKnown := true, true, true, true, true
	seen := make(map[string]bool, len(n.Tasks))
	readyProofs := ctx.readyProofs(n)
	for _, row := range n.Tasks {
		if row.ID == "" || seen[row.ID] || !slices.Contains(ctx.NativeTaskIDs, row.ID) {
			return nil
		}
		seen[row.ID] = true
		proof := readyProofs[row.ID]
		if row.Ready == nil || proof == nil || *row.Ready != proof.Ready ||
			(row.Blocked != nil && *row.Ready && *row.Blocked) {
			readyKnown = false
		} else if *row.Ready {
			ready++
		}
		if row.Blocked == nil {
			blockedKnown = false
		} else if *row.Blocked {
			blocked++
		}
		if needsFeedback, known := ctx.FeedbackTasks[row.ID]; !known {
			feedbackKnown = false
		} else if needsFeedback {
			feedback++
		}
		if row.OpenQuestionCount == nil || *row.OpenQuestionCount < 0 ||
			(*row.OpenQuestionCount > 0 && questions > math.MaxInt-*row.OpenQuestionCount) {
			questionsKnown = false
		} else {
			questions += *row.OpenQuestionCount
		}
		wait, known := ctx.NativeWaits[row.ID]
		if !known || row.Wait != wait {
			waitsKnown = false
			continue
		}
		switch wait {
		case "none":
		case "ci":
			ci++
		case "assignee":
			assignee++
		case "owner":
			owner++
		default:
			waitsKnown = false
		}
	}
	if readyKnown {
		out.Ready = &ready
	}
	if blockedKnown {
		out.Blocked = &blocked
	}
	if feedbackKnown {
		out.FeedbackTasks = &feedback
	}
	if questionsKnown {
		out.OpenQuestions = &questions
	}
	if waitsKnown {
		out.WaitingCI, out.WaitingOwner, out.WaitingAssignee = &ci, &owner, &assignee
	}
	return &out
}

func (ctx Context) graph(g *graphRecord) *GraphSummary {
	want := ctx.Graph
	if g == nil || want == nil || want.Scope != ctx.Scope || g.GraphIdentity != *want ||
		want.Version == "" || want.StateRoot == "" || want.Server == "" || ctx.Now.IsZero() ||
		g.AsOf.IsZero() || g.AsOf.After(ctx.Now) || (g.Coverage != "complete" && g.Coverage != "partial") {
		return nil
	}
	if !ctx.fresh(g.AsOf) {
		// Report the stale observation without joining its coverage to this scope.
		return &GraphSummary{AsOf: g.AsOf.UTC(), Freshness: "stale"}
	}
	return &GraphSummary{AsOf: g.AsOf.UTC(), Coverage: g.Coverage, Freshness: "fresh"}
}

func (ctx Context) quota(q *quotaRecord) []QuotaWindow {
	want := ctx.Quota
	if q == nil || want == nil || want.Session != ctx.Session || q.QuotaIdentity != *want ||
		want.Provider == "" || want.Account == "" || want.Workspace == "" || want.Process == "" ||
		!ctx.fresh(q.ObservedAt) || len(q.Windows) == 0 {
		return nil
	}
	seen := make(map[string]bool, len(q.Windows))
	for _, w := range q.Windows {
		pct := w.RemainingPercent
		if w.Name == "" || !slices.Contains(ctx.QuotaWindows, w.Name) || seen[w.Name] ||
			!w.ResetsAt.After(ctx.Now) || pct == nil || math.IsNaN(*pct) || *pct < 0 || *pct > 100 {
			return nil
		}
		seen[w.Name] = true
	}
	return q.Windows
}
