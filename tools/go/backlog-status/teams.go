package main

import (
	"bytes"
	"regexp"
	"slices"
	"strings"
	"unicode"
)

type assignmentKind uint8

const (
	unassigned assignmentKind = iota
	knownTeam
	ambiguous
	unknown
)

type assignment struct {
	kind assignmentKind
	team string
}

// Team attribution uses explicit committed team labels. An assignee without a
// team label provides no team mapping, and names from assignee are never output.
func taskAssignment(header []byte) assignment {
	lists, err := assignmentFields(header)
	if err != nil {
		return assignment{kind: unknown}
	}
	var team string
	for _, label := range lists["labels"] {
		value, tagged := strings.CutPrefix(label, "team:")
		if !tagged {
			continue
		}
		if value == "" || strings.TrimSpace(value) != value ||
			strings.ContainsFunc(value, unicode.IsControl) {
			return assignment{kind: unknown}
		}
		if team != "" && team != value {
			return assignment{kind: ambiguous}
		}
		team = value
	}
	if team != "" {
		return assignment{kind: knownTeam, team: team}
	}
	if len(lists["assignee"]) > 0 {
		return assignment{kind: unknown}
	}
	return assignment{kind: unassigned}
}

var quotedAssignmentKey = regexp.MustCompile(`^(?:"(?:[^"\\]|\\.)*"|'(?:[^']|'')*')[ \t]*:`)

// These two serializer fields use scalar strings and simple YAML lists.
// Unrecognized or duplicate metadata is unknown and cannot affect aggregates.
func assignmentFields(header []byte) (map[string][]string, error) {
	lists := make(map[string][]string, 2)
	active := ""
	for raw := range bytes.SplitSeq(header, []byte{'\n'}) {
		line := string(raw)
		trimmed := strings.TrimSpace(line)
		if trimmed == "" || strings.HasPrefix(trimmed, "#") {
			continue
		}
		if active != "" {
			if item, ok := strings.CutPrefix(trimmed, "- "); ok {
				value, err := assignmentScalar(item)
				if err != nil {
					return nil, err
				}
				lists[active] = append(lists[active], value)
				continue
			}
			if line[0] == ' ' || line[0] == '\t' || strings.HasPrefix(trimmed, "-") {
				return nil, errIncomplete
			}
			active = ""
		}
		if line[0] == ' ' || line[0] == '\t' {
			continue
		}
		if line == "?" || strings.HasPrefix(line, "? ") || strings.HasPrefix(line, "?\t") {
			return nil, errIncomplete
		}
		key, rawValue, ok := strings.Cut(line, ":")
		key = strings.TrimRight(key, " \t")
		if line[0] == '\'' || line[0] == '"' {
			declaration := quotedAssignmentKey.FindString(line)
			if declaration == "" {
				return nil, errIncomplete
			}
			var err error
			key, err = scalar(strings.TrimSuffix(declaration, ":"), true)
			if err != nil {
				return nil, errIncomplete
			}
			rawValue = line[len(declaration):]
		}
		if key == "<<" {
			return nil, errIncomplete
		}
		if !ok || (key != "labels" && key != "assignee") {
			continue
		}
		if _, exists := lists[key]; exists {
			return nil, errIncomplete
		}
		lists[key] = nil
		rawValue = strings.TrimSpace(rawValue)
		if rawValue == "" || strings.HasPrefix(rawValue, "#") {
			active = key
			continue
		}
		switch rawValue {
		case "null", "Null", "NULL", "~":
			continue
		}
		if inside, ok := strings.CutPrefix(rawValue, "["); ok {
			end := strings.LastIndexByte(inside, ']')
			if end < 0 || !scalarTail(inside[end+1:]) {
				return nil, errIncomplete
			}
			if inner := strings.TrimSpace(inside[:end]); inner != "" {
				for item := range strings.SplitSeq(inner, ",") {
					value, err := assignmentScalar(item)
					if err != nil {
						return nil, err
					}
					lists[key] = append(lists[key], value)
				}
			}
			continue
		}
		if key != "assignee" {
			return nil, errIncomplete
		}
		value, err := assignmentScalar(rawValue)
		if err != nil {
			return nil, err
		}
		lists[key] = []string{value}
	}
	return lists, nil
}

func assignmentScalar(raw string) (string, error) {
	value, err := scalar(raw, true)
	if err != nil || strings.TrimSpace(value) == "" || strings.ContainsFunc(value, unicode.IsControl) {
		return "", errIncomplete
	}
	trimmed := strings.TrimSpace(raw)
	if trimmed[0] != '\'' && trimmed[0] != '"' &&
		(strings.EqualFold(value, "true") || strings.ContainsAny(value, "[]{}") || strings.Contains(value, ": ")) {
		return "", errIncomplete
	}
	return value, nil
}

type teamCounts struct {
	InProgress int  `json:"in_progress"`
	Updated15  *int `json:"updated_15m"`
	Updated60  *int `json:"updated_60m"`
	Done15     *int `json:"done_15m"`
}

type teamReport struct {
	Teams           map[string]teamCounts `json:"teams"`
	Unassigned      teamCounts            `json:"unassigned"`
	Ambiguous       teamCounts            `json:"ambiguous"`
	Unknown         teamCounts            `json:"unknown"`
	StallCandidates []string              `json:"stall_candidates"`
}

type changeKey struct {
	assignment assignment
	id         string
}

type attributedChanges map[changeKey]bool

// An update credits both explicit assignments on reassignment. Completion
// credits the destination only. Dedupe by task and assignment within each window.
func (changes attributedChanges) record(id string, before, after taskRecord, existed bool) {
	key := changeKey{after.assignment, id}
	changes[key] = changes[key] || becameDone(before, after, existed)
	if existed && before.assignment != after.assignment {
		previous := changeKey{before.assignment, id}
		if _, present := changes[previous]; !present {
			changes[previous] = false
		}
	}
}

func summarizeTeams(current map[string]taskRecord, short, long attributedChanges) *teamReport {
	result := &teamReport{Teams: make(map[string]teamCounts)}
	inProgress := make(map[assignment]int)
	updated15, updated60, done15 := make(map[assignment]int), make(map[assignment]int), make(map[assignment]int)
	groups := map[assignment]bool{
		{kind: unassigned}: true, {kind: ambiguous}: true, {kind: unknown}: true,
	}
	for _, task := range current {
		groups[task.assignment] = true
		if !task.archived && task.status == "in progress" {
			inProgress[task.assignment]++
		}
	}
	for key, done := range short {
		groups[key.assignment] = true
		updated15[key.assignment]++
		if done {
			done15[key.assignment]++
		}
	}
	for key := range long {
		groups[key.assignment] = true
		updated60[key.assignment]++
	}
	// A complete history is still insufficient if unresolved work could
	// belong to any candidate. A nil list makes this distinct from no stalls.
	ambiguity := assignment{kind: ambiguous}
	unresolved := assignment{kind: unknown}
	if long != nil && inProgress[ambiguity]+inProgress[unresolved]+updated60[ambiguity]+updated60[unresolved] == 0 {
		result.StallCandidates = []string{}
	}
	for group := range groups {
		counts := teamCounts{InProgress: inProgress[group]}
		if short != nil {
			updates, done := updated15[group], done15[group]
			counts.Updated15, counts.Done15 = &updates, &done
		}
		if long != nil {
			updates := updated60[group]
			counts.Updated60 = &updates
		}
		switch group.kind {
		case knownTeam:
			result.Teams[group.team] = counts
			if result.StallCandidates != nil && counts.InProgress > 0 && updated60[group] == 0 {
				result.StallCandidates = append(result.StallCandidates, group.team)
			}
		case unassigned:
			result.Unassigned = counts
		case ambiguous:
			result.Ambiguous = counts
		case unknown:
			result.Unknown = counts
		}
	}
	slices.Sort(result.StallCandidates)
	return result
}
