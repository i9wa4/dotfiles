package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"reflect"
	"strings"
	"testing"
)

const (
	fixtureNow      int64 = 1798473300
	fixtureObserved int64 = fixtureNow - 60
)

type fixtureObject = map[string]any

func quotaFixtures() (fixtureObject, fixtureObject) {
	common := func(provider string) fixtureObject {
		return fixtureObject{
			"provider": provider, "approved": true, "process": "synthetic-qualified",
			"expected_process": "synthetic-qualified", "observed_at": fixtureObserved,
			"now": fixtureNow, "max_age_seconds": 900,
		}
	}
	claude := common("claude")
	claude["expected_session"] = "synthetic-session"
	claude["payload"] = fixtureObject{
		"session_id": "synthetic-session",
		"rate_limits": fixtureObject{
			"five_hour": fixtureObject{"used_percentage": 23.5, "resets_at": fixtureNow + 90},
			"seven_day": fixtureObject{"used_percentage": 41.2, "resets_at": fixtureNow + 200},
		},
	}
	codex := common("codex")
	codex["expected_email"] = "fixture@example.invalid"
	codex["expected_workspace"] = "fixture-workspace"
	codex["expected_account_id"] = "fixture-account"
	codex["account_request_id"], codex["usage_request_id"] = 11, 12
	codex["account"] = fixtureObject{
		"id": 11,
		"result": fixtureObject{"requiresOpenaiAuth": true, "account": fixtureObject{
			"type": "chatgpt", "email": "fixture@example.invalid", "planType": "pro", "workspaceName": "fixture-workspace",
		}},
	}
	bucket := fixtureObject{
		"limitId":   "codex",
		"primary":   fixtureObject{"usedPercent": 25, "windowDurationMins": 300, "resetsAt": fixtureNow + 90},
		"secondary": nil,
	}
	codex["payload"] = fixtureObject{
		"id":     12,
		"result": fixtureObject{"rateLimits": bucket, "rateLimitsByLimitId": fixtureObject{"codex": bucket}},
	}
	return claude, codex
}

func editedFixture(t *testing.T, sample fixtureObject, value any, path ...string) fixtureObject {
	t.Helper()
	encoded, err := json.Marshal(sample)
	if err != nil {
		t.Fatal(err)
	}
	var root fixtureObject
	if err := json.Unmarshal(encoded, &root); err != nil {
		t.Fatal(err)
	}
	target := root
	for _, key := range path[:len(path)-1] {
		target = target[key].(fixtureObject)
	}
	target[path[len(path)-1]] = value
	return root
}

func checkQuotaProcess(t *testing.T, sample any, expected result, wantExit int) {
	t.Helper()
	raw, ok := sample.(string)
	if !ok {
		encoded, err := json.Marshal(sample)
		if err != nil {
			t.Fatal(err)
		}
		raw = string(encoded)
	}
	binary, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	child := exec.CommandContext(t.Context(), binary, "-test.run=^TestQuotaFixtureChild$")
	child.Env = append(os.Environ(), "AGENT_QUOTA_FIXTURE_CHILD=1")
	child.Stdin = strings.NewReader(raw)
	var stderr bytes.Buffer
	child.Stderr = &stderr
	stdout, err := child.Output()
	exit := 0
	if err != nil {
		var failure *exec.ExitError
		if !errors.As(err, &failure) {
			t.Fatal(err)
		}
		exit = failure.ExitCode()
	}
	var actual result
	if err := json.Unmarshal(stdout, &actual); err != nil {
		t.Fatalf("invalid stdout %q: %v", stdout, err)
	}
	if exit != wantExit || !reflect.DeepEqual(expected, actual) || stderr.Len() != 0 {
		t.Fatalf("exit %d, stdout %s, stderr %q; expected exit %d, output %+v", exit, stdout, stderr.String(), wantExit, expected)
	}
}

func TestQuotaFixtureChild(t *testing.T) {
	if os.Getenv("AGENT_QUOTA_FIXTURE_CHILD") == "1" {
		main()
	}
}

func expectedCurrent(provider string, observed int64, windows []window) result {
	return result{Provider: provider, Status: "current", ObservedAt: observed, Windows: windows}
}

func TestQuotaFrozenProviderFixtures(t *testing.T) {
	claude, codex := quotaFixtures()
	minutesFiveHour, minutesSevenDay := int64(300), int64(10080)
	firstReset, secondReset := fixtureNow+90, fixtureNow+200
	claudeWindows := []window{
		{"five_hour", 76.5, &minutesFiveHour, &firstReset},
		{"seven_day", 58.8, &minutesSevenDay, &secondReset},
	}
	codexWindows := []window{{"primary", 75, &minutesFiveHour, &firstReset}}
	for _, provider := range []struct {
		name     string
		sample   fixtureObject
		windows  []window
		ratePath []string
	}{
		{"claude", claude, claudeWindows, []string{"payload", "rate_limits"}},
		{"codex", codex, codexWindows, []string{"payload", "result", "rateLimitsByLimitId", "codex"}},
	} {
		t.Run(provider.name, func(t *testing.T) {
			p := provider.sample
			current := expectedCurrent(provider.name, fixtureObserved, provider.windows)
			unavailable := unknown(provider.name)
			absent := unavailable
			absent.ObservedAt = fixtureObserved
			stale := absent
			stale.Status = "stale"
			edge := current
			edge.ObservedAt = fixtureNow - 900
			past := stale
			past.ObservedAt = fixtureNow - 901
			for _, tc := range []struct {
				name   string
				input  fixtureObject
				output result
				code   int
			}{
				{"current", p, current, exitCurrent},
				{"cutoff inclusive", editedFixture(t, p, edge.ObservedAt, "observed_at"), edge, exitCurrent},
				{"absent", editedFixture(t, p, nil, provider.ratePath...), absent, exitUnknown},
				{"malformed", editedFixture(t, p, []any{}, provider.ratePath...), unknown(""), exitUnknown},
				{"unauthorized", editedFixture(t, p, false, "approved"), unavailable, exitUnknown},
				{"process mismatch", editedFixture(t, p, "synthetic-other", "process"), unavailable, exitUnknown},
				{"future observation", editedFixture(t, p, fixtureNow+1, "observed_at"), unavailable, exitUnknown},
				{"reset boundary", editedFixture(t, p, fixtureNow+200, "now"), stale, exitStale},
				{"stale", editedFixture(t, p, past.ObservedAt, "observed_at"), past, exitStale},
			} {
				t.Run(tc.name, func(t *testing.T) { checkQuotaProcess(t, tc.input, tc.output, tc.code) })
			}
		})
	}
	codexRatePath := []string{"payload", "result", "rateLimitsByLimitId", "codex"}
	partial := fixtureObject{
		"limitId": "codex",
		"primary": fixtureObject{
			"usedPercent":        25,
			"windowDurationMins": nil,
			"resetsAt":           nil,
		},
	}
	aliasOnly := editedFixture(t, claude, true, "APPROVED")
	delete(aliasOnly, "approved")
	badProvider := editedFixture(t, claude, "claude", "PROVIDER")
	delete(badProvider, "provider")
	unapproved, err := json.Marshal(editedFixture(t, claude, false, "approved"))
	if err != nil {
		t.Fatal(err)
	}
	aliasLast := strings.TrimSuffix(string(unapproved), "}") + `,"APPROVED":true}`
	duplicate := json.RawMessage(`{"session_id":"synthetic-session","rate_limits":{"five_hour":{"used_percentage":23.5}},"rate_limits":null}`)
	wrongCase := fixtureObject{"USED_PERCENTAGE": 23.5, "resets_at": firstReset}
	for _, tc := range []struct {
		name   string
		input  any
		output result
		code   int
	}{
		{"claude session mismatch", editedFixture(t, claude, "synthetic-other", "payload", "session_id"), unknown("claude"), exitUnknown},
		{"claude surviving window", editedFixture(t, claude, fixtureNow+90, "now"), expectedCurrent("claude", fixtureObserved, claudeWindows[1:]), exitCurrent},
		{"codex account mismatch", editedFixture(t, codex, "other@example.invalid", "account", "result", "account", "email"), unknown("codex"), exitUnknown},
		{"codex workspace mismatch", editedFixture(t, codex, "other-workspace", "account", "result", "account", "workspaceName"), unknown("codex"), exitUnknown},
		{"codex response mismatch", editedFixture(t, codex, 13, "payload", "id"), unknown(""), exitUnknown},
		{"codex single bucket", editedFixture(t, codex, nil, "payload", "result", "rateLimitsByLimitId"), expectedCurrent("codex", fixtureObserved, codexWindows), exitCurrent},
		{"codex null metadata", editedFixture(t, codex, partial, codexRatePath...), expectedCurrent("codex", fixtureObserved, []window{{"primary", 75, nil, nil}}), exitCurrent},
		{"invalid JSON", "{", unknown(""), exitUnknown},
		{"codex reported account mismatch", editedFixture(t, codex, "other-account", "payload", "result", "accountId"), unknown("codex"), exitUnknown},
		{"codex fractional percentage", editedFixture(t, codex, 25.5, append(codexRatePath, "primary", "usedPercent")...), unknown(""), exitUnknown},
		{"trailing JSON", "{}{}", unknown(""), exitUnknown},
		{"repeated Claude rate_limits nulled", editedFixture(t, claude, duplicate, "payload"), unknown(""), exitUnknown},
		{"wrong case Claude numeric field", editedFixture(t, claude, wrongCase, "payload", "rate_limits", "five_hour"), unknown(""), exitUnknown},
		{"approved case alias only", aliasOnly, unknown("claude"), exitUnknown},
		{"approved case alias after false", aliasLast, unknown("claude"), exitUnknown},
		{"provider case alias only", badProvider, unknown(""), exitUnknown},
		{"unrelated provider metadata allowed", editedFixture(t, claude, "ignored", "payload", "additional_status"), expectedCurrent("claude", fixtureObserved, claudeWindows), exitCurrent},
	} {
		t.Run(tc.name, func(t *testing.T) { checkQuotaProcess(t, tc.input, tc.output, tc.code) })
	}
}

func TestCodexIndependentWindowExpiry(t *testing.T) {
	_, codex := quotaFixtures()
	primaryMinutes, secondaryMinutes := int64(300), int64(10080)
	futureReset := fixtureNow + 90
	for _, tc := range []struct {
		name           string
		primaryReset   int64
		secondaryReset int64
		surviving      window
	}{
		{"primary expires at now", fixtureNow, futureReset, window{"secondary", 60, &secondaryMinutes, &futureReset}},
		{"secondary expired before now", futureReset, fixtureNow - 1, window{"primary", 75, &primaryMinutes, &futureReset}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			bucket := fixtureObject{
				"limitId": "codex",
				"primary": fixtureObject{
					"usedPercent": 25, "windowDurationMins": primaryMinutes, "resetsAt": tc.primaryReset,
				},
				"secondary": fixtureObject{
					"usedPercent": 40, "windowDurationMins": secondaryMinutes, "resetsAt": tc.secondaryReset,
				},
			}
			sample := editedFixture(t, codex, bucket, "payload", "result", "rateLimitsByLimitId", "codex")
			checkQuotaProcess(t, sample, expectedCurrent("codex", fixtureObserved, []window{tc.surviving}), exitCurrent)
		})
	}
}
