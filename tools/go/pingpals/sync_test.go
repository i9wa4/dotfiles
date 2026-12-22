package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"testing"
	"time"
)

func TestSlackRouting(t *testing.T) {
	s := slackBridge{team: "T1", channel: "C1234", self: "U1", botID: "B1", started: 1700000001000000}
	var e slackEnvelope
	if err := json.Unmarshal([]byte(`{"type":"events_api","payload":{"team_id":"T1","event":{"type":"message","channel":"C1234","user":"U2","text":"check","ts":"1700000001.000001"}}}`), &e); err != nil {
		t.Fatal(err)
	}
	name, body := s.request(e)
	if s.thread(name) != e.Payload.Event.TS || string(body) != "check" {
		t.Fatal(name, string(body))
	}
	if retry, _ := s.request(e); retry != name {
		t.Fatal("unstable retry")
	}
	e.Payload.Event.Thread = "1700000000.000000"
	e.Payload.Event.Subtype = "bot_message"
	reply, _ := s.request(e)
	if s.thread(reply) != e.Payload.Event.Thread || reply == name {
		t.Fatal(reply)
	}
	for _, change := range []func(*slackEnvelope){
		func(x *slackEnvelope) { x.Payload.Event.BotID = "B1" },
		func(x *slackEnvelope) { x.Payload.Event.TS = "1700000000.999999" },
		func(x *slackEnvelope) { x.Payload.Team = "T2" },
		func(x *slackEnvelope) { x.Payload.Event.Channel = "C2222" },
		func(x *slackEnvelope) { x.Payload.Event.User = s.self },
		func(x *slackEnvelope) { x.Payload.Event.Text = "  " },
		func(x *slackEnvelope) { x.Payload.Event.Subtype = "message_changed" },
		func(x *slackEnvelope) { x.Payload.Event.TS = "../bad" },
	} {
		other := e
		change(&other)
		if got, _ := s.request(other); got != "" {
			t.Fatal(got)
		}
	}
}

type slackTransport func(*http.Request) (*http.Response, error)

func (f slackTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestSlackThreadedReportRetry(t *testing.T) {
	root := t.TempDir()
	calls := 0
	s := slackBridge{channel: "C1234", bot: "test"}
	s.client = &http.Client{Transport: slackTransport(func(r *http.Request) (*http.Response, error) {
		calls++
		var data map[string]any
		if err := json.NewDecoder(r.Body).Decode(&data); err != nil {
			t.Fatal(err)
		}
		if r.URL.Path != "/api/chat.postMessage" || data["channel"] != "C1234" || data["thread_ts"] != "1700000000.000000" || data["text"] != "[done] result" {
			t.Fatal(data)
		}
		result := `{"ok":true}`
		if calls == 1 {
			result = `{"ok":false,"error":"ratelimited"}`
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(result))}, nil
	})}
	reports := []report{
		{ID: "foreign", SourceFile: "slack-C2222-1700000000_000000-1700000001_000001.md"},
		{ID: "report", SourceFile: "slack-C1234-1700000000_000000-1700000001_000001.md", State: "done", Body: "result"},
	}
	for i := range 3 {
		if err := s.sendReports(t.Context(), root, reports); (err != nil) != (i == 0) {
			t.Fatal(i, err)
		}
	}
	if calls != 2 {
		t.Fatal(calls)
	}
}

func TestSlackFreshMarkdown(t *testing.T) {
	text := "## Results\n\n| test | status |\n| --- | --- |\n| A | OK |"
	calls := 0
	s := slackBridge{channel: "C1234"}
	s.client = &http.Client{Transport: slackTransport(func(r *http.Request) (*http.Response, error) {
		calls++
		var data struct {
			Text   string
			Thread string `json:"thread_ts"`
			Blocks []struct{ Type, Text string }
		}
		if err := json.NewDecoder(r.Body).Decode(&data); err != nil {
			t.Fatal(err)
		}
		if data.Thread != "" || data.Text != text {
			t.Fatal(data)
		}
		result := `{"ok":true}`
		if calls == 1 {
			if len(data.Blocks) != 1 || data.Blocks[0].Type != "markdown" || data.Blocks[0].Text != text {
				t.Fatal(data)
			}
			result = `{"ok":false,"error":"invalid_blocks"}`
		} else if len(data.Blocks) != 0 {
			t.Fatal("fallback still has blocks")
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(result))}, nil
	})}
	if err := s.sendReports(t.Context(), t.TempDir(), []report{{ID: "fresh", Fresh: true, Body: text}}); err != nil || calls != 2 {
		t.Fatal(err, calls)
	}
}

func TestSlackListenerRecovers(t *testing.T) {
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	runs, checks := 0, 0
	err := runSlackListener(ctx, time.Millisecond, func() error {
		runs++
		if runs == 1 {
			return errors.New("busy")
		}
		cancel()
		return nil
	}, func() error {
		checks++
		if checks == 1 {
			return errors.New("unknown")
		}
		return nil
	})
	if err != nil || runs != 2 || checks != 2 {
		t.Fatal(err, runs, checks)
	}
}
