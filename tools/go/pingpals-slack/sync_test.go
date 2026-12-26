package main

import (
	"encoding/json"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestSlackRouting(t *testing.T) {
	s := slackBridge{team: "T1", channel: "C1234", self: "U1", botID: "B1", started: 1700000001000000}
	var e slackEnvelope
	if err := json.Unmarshal([]byte(`{"type":"events_api","payload":{"team_id":"T1","event":{"type":"message","channel":"C1234","user":"U2","text":"check","ts":"1700000001.000001"}}}`), &e); err != nil {
		t.Fatal(err)
	}
	s.workspace = "https://example.slack.com"
	if _, got := s.request(e); !strings.HasPrefix(string(got), "Slack sender: <@U2>\n") {
		t.Fatal(string(got))
	}
	s.labels = map[string]string{"U2": "Daiki", "B2": "mini-uma"}
	name, body := s.request(e)
	if s.thread(name) != e.Payload.Event.TS || string(body) != "Slack sender: name=\"Daiki\" <@U2>\nSource: https://example.slack.com/archives/C1234/p1700000001000001\n\ncheck" {
		t.Fatal(name, string(body))
	}
	if retry, _ := s.request(e); retry != name {
		t.Fatal("unstable retry")
	}
	e.Payload.Event.Thread = "1700000000.000000"
	e.Payload.Event.Subtype = "bot_message"
	e.Payload.Event.BotID = "B2"
	reply, message := s.request(e)
	if !strings.Contains(string(message), `name="mini-uma" <@U2> bot="B2"`) || !strings.Contains(string(message), "p1700000001000001?thread_ts=1700000000.000000&cid=C1234") {
		t.Fatal(string(message))
	}
	full := e
	full.Payload.Event.Text = strings.Repeat("x", 32768)
	if _, got := s.request(full); string(got) != full.Payload.Event.Text {
		t.Fatal("lost maximum-length message")
	}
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

func TestOneShotAdapter(t *testing.T) {
	dir := t.TempDir()
	script := `#!/bin/sh
set -eu
test "$*" = "external T1-C1234"
test -z "${SLACK_BOT_TOKEN:-}"
input=$(cat)
test "$input" = '{"body":"hello","name":"event.md"}'
printf '{"Root":"/test","Reports":[]}'
`
	if err := os.WriteFile(filepath.Join(dir, "panepals"), []byte(script), 0o700); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", dir+":"+os.Getenv("PATH"))
	t.Setenv("SLACK_BOT_TOKEN", "sentinel")
	s := slackBridge{team: "T1", channel: "C1234"}
	b, err := s.exchange(t.Context(), "event.md", []byte("hello"))
	if err != nil || b.Root != "/test" {
		t.Fatal(b, err)
	}
}

func TestLocalQueue(t *testing.T) {
	dir := t.TempDir()
	s := slackBridge{team: "T1", channel: "C1234"}
	for _, body := range []string{" ", strings.Repeat("x", 32769), "\xff", "\x00"} {
		if s.enqueueLocal(dir, strings.NewReader(body)) == nil {
			t.Fatal("invalid text accepted")
		}
	}
	if err := s.enqueueLocal(dir, strings.NewReader("check backlog")); err != nil {
		t.Fatal(err)
	}
	q, err := s.pending(dir)
	if err != nil {
		t.Fatal(err)
	}
	files, err := os.ReadDir(q)
	if err != nil || len(files) != 1 || !localName.MatchString(files[0].Name()) {
		t.Fatal(files, err)
	}
	t.Setenv("PATH", dir+":"+os.Getenv("PATH"))
	script := `#!/bin/sh
set -eu
test "$*" = "external T1-C1234"
cat >> "$LOG"
printf '{"Root":"/test","Reports":[]}'
`
	t.Setenv("LOG", filepath.Join(dir, "calls"))
	if err := os.WriteFile(filepath.Join(dir, "panepals"), []byte(script), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := s.sync(t.Context(), dir); err != nil {
		t.Fatal(err)
	}
	got, err := os.ReadFile(os.Getenv("LOG"))
	if err != nil || !strings.Contains(string(got), `"body":"check backlog","name":"`+files[0].Name()+`"`) {
		t.Fatal(string(got), err)
	}
	if entries, err := os.ReadDir(q); err != nil || len(entries) != 0 {
		t.Fatal(entries, err)
	}
}
