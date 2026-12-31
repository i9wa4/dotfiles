// agent-quota converts one caller-supplied quota snapshot on stdin into JSON on stdout.
package main

import (
	"encoding/json/jsontext"
	"encoding/json/v2"
	"io"
	"math"
	"os"
)

const (
	exitCurrent     = 0
	exitOutputError = 1
	exitUnknown     = 2
	exitStale       = 3
)

type input struct {
	Provider          string         `json:"provider"`
	Approved          bool           `json:"approved"`
	Process           string         `json:"process"`
	ExpectedProcess   string         `json:"expected_process"`
	ExpectedSession   string         `json:"expected_session"`
	ExpectedEmail     string         `json:"expected_email"`
	ExpectedWorkspace string         `json:"expected_workspace"`
	ExpectedAccountID string         `json:"expected_account_id"`
	AccountRequestID  *int64         `json:"account_request_id"`
	UsageRequestID    *int64         `json:"usage_request_id"`
	ObservedAt        int64          `json:"observed_at"`
	Now               int64          `json:"now"`
	MaxAgeSeconds     int64          `json:"max_age_seconds"`
	Payload           jsontext.Value `json:"payload"`
	Account           jsontext.Value `json:"account"`
}

type result struct {
	Provider   string   `json:"provider,omitempty"`
	Status     string   `json:"status"`
	ObservedAt int64    `json:"observed_at,omitzero"`
	Windows    []window `json:"windows"`
}

type window struct {
	Name             string  `json:"window"`
	RemainingPercent float64 `json:"remaining_percent"`
	Minutes          *int64  `json:"window_minutes,omitempty"`
	ResetsAt         *int64  `json:"resets_at,omitempty"`
}

type observation struct {
	name           string
	used           *float64
	minutes, reset *int64
}

type claudeWindow struct {
	Used   *float64 `json:"used_percentage"`
	Resets *int64   `json:"resets_at"`
}

func claudeWindowObservation(name string, minutes int64, source *claudeWindow) observation {
	if source == nil {
		return observation{}
	}
	return observation{name: name, used: source.Used, minutes: &minutes, reset: source.Resets}
}

func claudeObservations(in input) ([]observation, bool) {
	var payload struct {
		Session    string `json:"session_id"`
		RateLimits struct {
			FiveHour *claudeWindow `json:"five_hour"`
			SevenDay *claudeWindow `json:"seven_day"`
		} `json:"rate_limits"`
	}
	if json.Unmarshal(in.Payload, &payload) != nil {
		return nil, false
	}
	if in.ExpectedSession == "" || payload.Session != in.ExpectedSession {
		return nil, true
	}
	return []observation{
		claudeWindowObservation("five_hour", 300, payload.RateLimits.FiveHour),
		claudeWindowObservation("seven_day", 10080, payload.RateLimits.SevenDay),
	}, true
}

type codexWindow struct {
	Used    *int32 `json:"usedPercent"`
	Minutes *int64 `json:"windowDurationMins"`
	Resets  *int64 `json:"resetsAt"`
}

func codexWindowObservation(name string, source *codexWindow) observation {
	if source == nil {
		return observation{}
	}
	observed := observation{name: name, minutes: source.Minutes, reset: source.Resets}
	if source.Used != nil {
		used := float64(*source.Used)
		observed.used = &used
	}
	return observed
}

func rpcResult[T any](raw jsontext.Value, id *int64) (*T, bool) {
	var message struct {
		ID     *int64         `json:"id"`
		Result *T             `json:"result"`
		Error  jsontext.Value `json:"error"`
	}
	if id == nil || json.Unmarshal(raw, &message) != nil || message.ID == nil ||
		*message.ID != *id || message.Error != nil || message.Result == nil {
		return nil, false
	}
	return message.Result, true
}

func codexObservations(in input) ([]observation, bool) {
	type account struct {
		Account *struct {
			Type      string `json:"type"`
			Email     string `json:"email"`
			Workspace string `json:"workspaceName"`
		} `json:"account"`
	}
	bound, ok := rpcResult[account](in.Account, in.AccountRequestID)
	if !ok {
		return nil, false
	}
	if bound.Account == nil || bound.Account.Type != "chatgpt" ||
		in.ExpectedEmail == "" || in.ExpectedWorkspace == "" ||
		bound.Account.Email != in.ExpectedEmail || bound.Account.Workspace != in.ExpectedWorkspace {
		return nil, true
	}
	type quotaBucket struct {
		LimitID   string       `json:"limitId"`
		Primary   *codexWindow `json:"primary"`
		Secondary *codexWindow `json:"secondary"`
	}
	type usage struct {
		AccountID *string                 `json:"accountId"`
		Legacy    *quotaBucket            `json:"rateLimits"`
		Buckets   map[string]*quotaBucket `json:"rateLimitsByLimitId"`
	}
	limits, ok := rpcResult[usage](in.Payload, in.UsageRequestID)
	if !ok || *in.AccountRequestID == *in.UsageRequestID {
		return nil, false
	}
	if limits.AccountID != nil && (in.ExpectedAccountID == "" || *limits.AccountID != in.ExpectedAccountID) {
		return nil, true
	}
	bucket := limits.Legacy
	if limits.Buckets != nil {
		bucket = limits.Buckets["codex"]
	}
	if bucket == nil {
		return []observation{}, true
	}
	if bucket.LimitID != "codex" {
		return nil, true
	}
	return []observation{
		codexWindowObservation("primary", bucket.Primary),
		codexWindowObservation("secondary", bucket.Secondary),
	}, true
}

func unknown(provider string) result {
	return result{Provider: provider, Status: "unknown", Windows: []window{}}
}

func classify(in input) (result, int) {
	if in.Provider != "claude" && in.Provider != "codex" {
		return unknown(""), exitUnknown
	}
	out := unknown(in.Provider)
	// A caller supplies already qualified provenance, observation time and freshness policy.
	if !in.Approved || in.ExpectedProcess == "" || in.Process != in.ExpectedProcess ||
		in.ObservedAt <= 0 || in.Now < in.ObservedAt || in.MaxAgeSeconds <= 0 {
		return out, exitUnknown
	}
	read := claudeObservations
	if in.Provider == "codex" {
		read = codexObservations
	}
	observations, valid := read(in)
	if !valid {
		return unknown(""), exitUnknown
	}
	if observations == nil {
		return out, exitUnknown
	}
	out.ObservedAt = in.ObservedAt
	expired := false
	for _, item := range observations {
		if item.name == "" {
			continue
		}
		if item.used == nil || *item.used < 0 || *item.used > 100 ||
			item.minutes != nil && *item.minutes <= 0 || item.reset != nil && *item.reset <= 0 {
			return unknown(""), exitUnknown
		}
		if in.Now-in.ObservedAt > in.MaxAgeSeconds || item.reset != nil && *item.reset <= in.Now {
			expired = true
			continue
		}
		remaining := math.Round((100-*item.used)*1e10) / 1e10
		out.Windows = append(out.Windows, window{item.name, remaining, item.minutes, item.reset})
	}
	if len(out.Windows) != 0 {
		out.Status = "current"
		return out, exitCurrent
	}
	if expired {
		out.Status = "stale"
		return out, exitStale
	}
	return out, exitUnknown
}

func run(reader io.Reader, writer io.Writer) int {
	var in input
	out, code := unknown(""), exitUnknown
	if json.UnmarshalRead(reader, &in) == nil {
		out, code = classify(in)
	}
	if json.MarshalEncode(jsontext.NewEncoder(writer), out) != nil {
		return exitOutputError
	}
	return code
}

func main() {
	os.Exit(run(os.Stdin, os.Stdout))
}
