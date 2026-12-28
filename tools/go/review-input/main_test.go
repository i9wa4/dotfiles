package main

import (
	"bytes"
	"encoding/json"
	"slices"
	"strconv"
	"strings"
	"testing"
)

func invoke(t *testing.T, input fixture) result {
	t.Helper()
	data, err := json.Marshal(input)
	if err != nil {
		t.Fatal(err)
	}
	var output bytes.Buffer
	if err := run([]string{"--fixture"}, bytes.NewReader(data), &output); err != nil {
		t.Fatal(err)
	}
	var got result
	if err := json.Unmarshal(output.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	return got
}

func TestFixtureBaselineAndIdle(t *testing.T) {
	collection := scope{Source: "gmail", Collection: "fictional-inbox"}
	old := change{ObjectID: "m17", Revision: "g1", SourceRef: "fixture:gmail/m17"}
	input := fixture{Scope: collection, Pages: map[string]page{
		"": {Changes: []change{old, old}, NextCursor: "initial"},
	}}
	got := invoke(t, input)
	if got.Coverage != "empty" || got.PageReads != 1 || len(got.Changes) != 0 || got.LastSafeCheckpoint != nil {
		t.Fatalf("baseline should emit no old work: %+v", got)
	}
	if got.CandidateCheckpoint == nil || *got.CandidateCheckpoint != (checkpoint{Scope: collection, Cursor: "initial"}) {
		t.Fatalf("baseline checkpoint: %+v", got.CandidateCheckpoint)
	}

	input.LastSafeCheckpoint = got.CandidateCheckpoint
	input.StartCursor = "initial"
	input.Pages[""] = page{NextCursor: "idle"}
	got = invoke(t, input)
	if got.Coverage != "empty" || got.PageReads != 1 || len(got.Changes) != 0 ||
		got.LastSafeCheckpoint == nil || got.LastSafeCheckpoint.Cursor != "initial" ||
		got.CandidateCheckpoint == nil || got.CandidateCheckpoint.Cursor != "idle" {
		t.Fatalf("idle fixture: %+v", got)
	}
}

func TestFixturePagingRetryAndRestart(t *testing.T) {
	collection := scope{Source: "calendar", Collection: "fictional-shared"}
	original := change{ObjectID: "e7", Revision: "c1", SourceRef: "fixture:calendar/e7"}
	edited := change{ObjectID: "e7", Revision: "c2", SourceRef: "fixture:calendar/e7", Context: "event cancelled"}
	input := fixture{
		Scope: collection, StartCursor: "old", LastSafeCheckpoint: &checkpoint{Scope: collection, Cursor: "old"},
		Pages: map[string]page{
			"":       {Changes: []change{original}, NextPage: "second"},
			"second": {Failure: "read_failed"},
		},
	}
	partial := invoke(t, input)
	if partial.Coverage != "partial" || partial.Reason != "read_failed" || partial.PageReads != 2 ||
		partial.LastSafeCheckpoint == nil || *partial.LastSafeCheckpoint != *input.LastSafeCheckpoint ||
		partial.CandidateCheckpoint != nil || !slices.Equal(partial.Changes, []change{original}) {
		t.Fatalf("interrupted read: %+v", partial)
	}

	input.LastSafeCheckpoint = partial.LastSafeCheckpoint
	input.Pages["second"] = page{Changes: []change{original, edited}, NextCursor: "complete"}
	for range 2 {
		got := invoke(t, input)
		if got.Coverage != "changed" || got.PageReads != 2 || got.Reason != "" ||
			got.LastSafeCheckpoint == nil || got.LastSafeCheckpoint.Cursor != "old" ||
			got.CandidateCheckpoint == nil || *got.CandidateCheckpoint != (checkpoint{Scope: collection, Cursor: "complete"}) ||
			!slices.Equal(got.Changes, []change{original, edited}) {
			t.Fatalf("retry must replay the same identity once and preserve the edit: %+v", got)
		}
	}
}

func TestFixtureIncompleteCoverage(t *testing.T) {
	collection := scope{Source: "gmail", Collection: "fictional-inbox"}
	many := map[string]page{"": {NextPage: "1"}}
	for i := 1; i < maxPages; i++ {
		many[strconv.Itoa(i)] = page{NextPage: strconv.Itoa(i + 1)}
	}
	many[strconv.Itoa(maxPages)] = page{NextCursor: "too-far"}
	cases := []struct {
		reason string
		pages  map[string]page
		reads  int
	}{
		{"expired", map[string]page{"": {Failure: "expired"}}, 1},
		{"missing_page", map[string]page{"": {NextPage: "absent"}}, 2},
		{"repeated_page", map[string]page{"": {NextPage: "loop"}, "loop": {NextPage: "loop"}}, 2},
		{"invalid_page", map[string]page{"": {Changes: []change{{ObjectID: "m17", Revision: "g2"}}, NextCursor: "new"}}, 1},
		{"invalid_page", map[string]page{"": {NextPage: "page", NextCursor: "new"}}, 1},
		{"page_limit", many, maxPages},
	}
	for _, tc := range cases {
		t.Run(tc.reason, func(t *testing.T) {
			safe := checkpoint{Scope: collection, Cursor: "old"}
			input := fixture{Scope: collection, LastSafeCheckpoint: &safe, StartCursor: "old", Pages: tc.pages}
			got := invoke(t, input)
			if got.Coverage != "partial" || got.Reason != tc.reason || got.PageReads != tc.reads ||
				got.LastSafeCheckpoint == nil || *got.LastSafeCheckpoint != safe || got.CandidateCheckpoint != nil ||
				len(got.Changes) != 0 {
				t.Fatalf("incomplete coverage: %+v", got)
			}
		})
	}
}

func TestFixtureScopeAndInput(t *testing.T) {
	collection := scope{Source: "gmail", Collection: "fictional-inbox"}
	for _, foreign := range []scope{
		{Source: "calendar", Collection: collection.Collection},
		{Source: collection.Source, Collection: "another"},
	} {
		data, err := json.Marshal(fixture{Scope: collection, LastSafeCheckpoint: &checkpoint{Scope: foreign, Cursor: "old"}})
		if err != nil {
			t.Fatal(err)
		}
		var output bytes.Buffer
		if err := run([]string{"--fixture"}, bytes.NewReader(data), &output); err == nil || output.Len() != 0 {
			t.Fatalf("accepted foreign checkpoint: %v %q", err, output.String())
		}
	}

	safe := checkpoint{Scope: collection, Cursor: "old"}
	got := invoke(t, fixture{Scope: collection, LastSafeCheckpoint: &safe, StartCursor: "other"})
	if got.Coverage != "partial" || got.Reason != "cursor_mismatch" || got.PageReads != 0 ||
		got.LastSafeCheckpoint == nil || *got.LastSafeCheckpoint != safe || got.CandidateCheckpoint != nil {
		t.Fatalf("unexpected checkpoint on fixture mismatch: %+v", got)
	}
	var output bytes.Buffer
	if err := run(nil, strings.NewReader(""), &output); err == nil {
		t.Fatal("accepted invocation without explicit fixture mode")
	}
	for _, input := range []string{
		strings.Repeat(" ", maxFixtureBytes+1),
		`{"scope":{"source":"gmail","collection":"inbox"},"authority":"owner"}`,
		`{"scope":{"source":"gmail","collection":"inbox"}} {}`,
	} {
		if err := run([]string{"--fixture"}, strings.NewReader(input), &output); err == nil || output.Len() != 0 {
			t.Fatalf("accepted invalid fixture: %v %q", err, output.String())
		}
	}
}

func TestFixtureConflictingRevision(t *testing.T) {
	collection := scope{Source: "gmail", Collection: "fictional-inbox"}
	safe := checkpoint{Scope: collection, Cursor: "old"}
	original := change{ObjectID: "m17", Revision: "g2", SourceRef: "fixture:gmail/m17", Context: "original"}
	prefix := change{ObjectID: "m18", Revision: "g3", SourceRef: "fixture:gmail/m18"}
	later := change{ObjectID: "m19", Revision: "g4", SourceRef: "fixture:gmail/m19"}
	cases := []struct {
		name     string
		conflict change
	}{
		{"source_reference", change{ObjectID: "m17", Revision: "g2", SourceRef: "fixture:gmail/other", Context: "original"}},
		{"context", change{ObjectID: "m17", Revision: "g2", SourceRef: "fixture:gmail/m17", Context: "different"}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			input := fixture{
				Scope: collection, StartCursor: "old", LastSafeCheckpoint: &safe,
				Pages: map[string]page{
					"":       {Changes: []change{original}, NextPage: "second"},
					"second": {Changes: []change{original, prefix, tc.conflict, later}, NextCursor: "new"},
				},
			}
			got := invoke(t, input)
			if got.Coverage != "partial" || got.Reason != "conflicting_revision" || got.PageReads != 2 ||
				got.LastSafeCheckpoint == nil || *got.LastSafeCheckpoint != safe || got.CandidateCheckpoint != nil ||
				!slices.Equal(got.Changes, []change{original, prefix}) {
				t.Fatalf("conflict must preserve the safe checkpoint and valid prefix: %+v", got)
			}

			input.StartCursor = ""
			input.LastSafeCheckpoint = nil
			got = invoke(t, input)
			if got.Coverage != "partial" || got.Reason != "conflicting_revision" || got.PageReads != 2 ||
				got.LastSafeCheckpoint != nil || got.CandidateCheckpoint != nil || len(got.Changes) != 0 {
				t.Fatalf("a conflicting baseline must stay silent and withhold its checkpoint: %+v", got)
			}
		})
	}
}
