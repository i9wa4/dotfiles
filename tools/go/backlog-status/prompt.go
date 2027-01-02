package main

import (
	"fmt"
	"io"
	"regexp"
	"slices"
	"strconv"
	"strings"
)

const maxPromptTeams = 10

var promptTeamName = regexp.MustCompile("^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$")

func promptCount(count *int) string {
	if count == nil {
		return "unknown"
	}
	return strconv.Itoa(*count)
}

func writePrompt(w io.Writer, observation report) error {
	var body strings.Builder
	body.WriteString("## Backlog status\n\n")
	if status := observation.Status; status != nil {
		fmt.Fprintf(&body, "- Board snapshot: %d to do, %d in progress, %d in review, %d done, %d other.\n",
			status.ToDo, status.InProgress, status.InReview, status.Done, status.Other)
	} else {
		body.WriteString("- Board status: unknown.\n")
	}
	if recent := observation.Recent; recent != nil {
		fmt.Fprintf(&body, "- Last 15 minutes: %d updated, %d new, %d reached Done.\n",
			recent.Updated, recent.New, recent.ReachedDone)
	} else {
		body.WriteString("- Last 15 minutes: unknown.\n")
	}
	if teams := observation.Teams; teams != nil {
		writePromptTeams(&body, teams)
	} else {
		body.WriteString("- Team activity: unknown.\n")
	}
	_, err := io.WriteString(w, body.String())
	return err
}

func writePromptTeams(body *strings.Builder, observation *teamReport) {
	var names []string
	for name := range observation.Teams {
		if promptTeamName.MatchString(name) {
			names = append(names, name)
		}
	}
	slices.Sort(names)
	for _, name := range names[:min(len(names), maxPromptTeams)] {
		counts := observation.Teams[name]
		fmt.Fprintf(body, "- Team %s: %d in progress, %s updated in 15m, %s updated in 60m, %s reached Done in 15m.\n",
			name, counts.InProgress, promptCount(counts.Updated15), promptCount(counts.Updated60), promptCount(counts.Done15))
	}
	if omitted := len(observation.Teams) - min(len(names), maxPromptTeams); omitted > 0 {
		fmt.Fprintf(body, "- Team rows omitted: %d.\n", omitted)
	} else if len(names) == 0 {
		body.WriteString("- Team activity: no attributed teams.\n")
	}

	fmt.Fprintf(body, "- In-progress attribution: %d unassigned, %d ambiguous, %d unknown.\n",
		observation.Unassigned.InProgress, observation.Ambiguous.InProgress, observation.Unknown.InProgress)
}
