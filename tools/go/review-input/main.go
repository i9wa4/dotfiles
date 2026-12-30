// Command review-input exercises incremental acquisition with offline fixtures.
package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"slices"
	"strings"
)

const (
	maxFixtureBytes = 1 << 20
	maxPages        = 16
)

type scope struct {
	Source     string `json:"source"`
	Collection string `json:"collection"`
}

type checkpoint struct {
	Scope  scope  `json:"scope"`
	Cursor string `json:"cursor"`
}

type change struct {
	ObjectID  string `json:"object_id"`
	Revision  string `json:"revision"`
	SourceRef string `json:"source_ref"`
	Context   string `json:"context,omitempty"`
}

type page struct {
	Changes    []change `json:"changes"`
	NextPage   string   `json:"next_page"`
	NextCursor string   `json:"next_cursor"`
	Failure    string   `json:"failure"`
}

type fixture struct {
	Scope              scope           `json:"scope"`
	LastSafeCheckpoint *checkpoint     `json:"last_safe_checkpoint"`
	StartCursor        string          `json:"start_cursor"`
	Pages              map[string]page `json:"pages"`
}

type result struct {
	Scope               scope       `json:"scope"`
	Coverage            string      `json:"coverage"`
	Reason              string      `json:"reason,omitempty"`
	LastSafeCheckpoint  *checkpoint `json:"last_safe_checkpoint"`
	CandidateCheckpoint *checkpoint `json:"candidate_checkpoint,omitempty"`
	Changes             []change    `json:"changes"`
	PageReads           int         `json:"page_reads"`
}

func main() {
	if err := run(os.Args[1:], os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(args []string, input io.Reader, output io.Writer) error {
	if !slices.Equal(args, []string{"--fixture"}) {
		return errors.New("usage: review-input --fixture < fixture.json")
	}
	data, err := io.ReadAll(io.LimitReader(input, maxFixtureBytes+1))
	if err != nil {
		return fmt.Errorf("read fixture: %w", err)
	}
	if len(data) > maxFixtureBytes {
		return errors.New("fixture exceeds 1 MiB")
	}
	decoder := json.NewDecoder(bytes.NewReader(data))
	decoder.DisallowUnknownFields()
	var f fixture
	if err := decoder.Decode(&f); err != nil {
		return fmt.Errorf("decode fixture: %w", err)
	}
	if decoder.Decode(new(json.RawMessage)) != io.EOF {
		return errors.New("expected one JSON fixture")
	}
	if strings.TrimSpace(f.Scope.Collection) == "" || (f.Scope.Source != "gmail" && f.Scope.Source != "calendar") {
		return errors.New("fixture requires gmail or calendar and a collection")
	}
	if safe := f.LastSafeCheckpoint; safe != nil && (safe.Scope != f.Scope || safe.Cursor == "") {
		return errors.New("checkpoint must have a cursor and match the fixture scope")
	}
	return json.NewEncoder(output).Encode(scan(f))
}

func scan(f fixture) result {
	report := result{
		Scope: f.Scope, Coverage: "partial",
		LastSafeCheckpoint: f.LastSafeCheckpoint, Changes: []change{},
	}
	baseline := f.LastSafeCheckpoint == nil
	var cursor string
	if !baseline {
		cursor = f.LastSafeCheckpoint.Cursor
	}
	if f.StartCursor != cursor {
		report.Reason = "cursor_mismatch"
		return report
	}

	seenPages := make(map[string]bool)
	seenChanges := make(map[[2]string]change)
	var nextPage string
	for report.PageReads < maxPages {
		if seenPages[nextPage] {
			report.Reason = "repeated_page"
			return report
		}
		seenPages[nextPage] = true
		report.PageReads++
		p, found := f.Pages[nextPage]
		if report.Reason = pageProblem(p, found); report.Reason != "" {
			return report
		}
		for _, item := range p.Changes {
			key := [2]string{item.ObjectID, item.Revision}
			if previous, found := seenChanges[key]; found {
				if previous != item {
					report.Reason = "conflicting_revision"
					return report
				}
				continue
			}
			seenChanges[key] = item
			if !baseline {
				report.Changes = append(report.Changes, item)
			}
		}
		if p.NextCursor != "" {
			report.Coverage = "empty"
			if len(report.Changes) > 0 {
				report.Coverage = "changed"
			}
			report.CandidateCheckpoint = &checkpoint{Scope: f.Scope, Cursor: p.NextCursor}
			return report
		}
		nextPage = p.NextPage
	}
	report.Reason = "page_limit"
	return report
}

func pageProblem(p page, found bool) string {
	if !found {
		return "missing_page"
	}
	switch p.Failure {
	case "expired", "read_failed":
		return p.Failure
	case "":
	default:
		return "invalid_page"
	}
	if (p.NextPage == "") == (p.NextCursor == "") {
		return "invalid_page"
	}
	for _, item := range p.Changes {
		if item.ObjectID == "" || item.Revision == "" || item.SourceRef == "" {
			return "invalid_page"
		}
	}
	return ""
}
