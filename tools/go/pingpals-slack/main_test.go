package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/slack-go/slack"
	"github.com/slack-go/slack/slackevents"
)

func TestMessages(t *testing.T) {
	for _, tc := range []struct {
		event string
		want  bool
	}{
		{`{"text":"<@U1>","thread_ts":"1.0"}`, true},
		{`{"text":"<!subteam^S1|@team>"}`, true},
		{`{"text":"<@U11> <!subteam^S2> <!here> <!channel> <!everyone>"}`, false},
		{"{\"text\":\"`<@U1>`\"}", false},
		{`{"channel_type":"im","user":"U2"}`, true},
		{`{"channel_type":"mpim","user":"U2"}`, true},
		{`{"channel_type":"im","user":"U1"}`, false},
		{`{"channel_type":"im","user":"UBOT"}`, false},
		{`{"channel_type":"im","bot_id":"B1"}`, false},
		{`{"channel_type":"group","channel":"G1234","text":"<@U1>"}`, true},
		{`{"channel_type":"im","subtype":"message_deleted"}`, false},
		{`{"subtype":"message_changed","message":{"user":"U2","text":"<@U1>","ts":"1.0"}}`, true},
	} {
		var m slackevents.MessageEvent
		if err := json.Unmarshal([]byte(tc.event), &m); err != nil {
			t.Fatal(err)
		}
		if (slackBridge{channel: "C1234", self: "UBOT", botID: "B1"}).matches(&m, "U1", []string{"<@U1", "<!subteam^S1"}) != tc.want {
			t.Error(tc.event)
		}
	}
}

func TestPersonalReview(t *testing.T) {
	dir := t.TempDir()
	s := slackBridge{team: "T1", channel: "C1234"}
	queue, err := s.pending(dir)
	if err != nil {
		t.Fatal(err)
	}
	p := slack.PermalinkParameters{Channel: "D1234", Ts: "1700000001.000001"}
	const link = "https://example.slack.com/archives/D1234/p1700000001000001"
	if queueReview(queue, p, link+"\nextra") == nil {
		t.Fatal("accepted multiline URL")
	}
	for range 2 {
		if err := queueReview(queue, p, link); err != nil {
			t.Fatal(err)
		}
	}
	files, err := os.ReadDir(queue)
	if err != nil || len(files) != 1 {
		t.Fatal(files, err)
	}
	name := files[0].Name()
	if !localName.MatchString(name) || s.thread(name) != "" {
		t.Fatal(name)
	}
	body, err := os.ReadFile(filepath.Join(queue, name))
	if err != nil {
		t.Fatal(err)
	}
	for _, part := range []string{link, "summary", "--to owner", "Wait for the owner's decision", "Do not post", "cannot read"} {
		if !strings.Contains(string(body), part) {
			t.Error(part)
		}
	}
	// A reply by claimed ID must never post to the source thread.
	if err := s.sendReports(t.Context(), dir, []report{{SourceFile: name, Body: "private"}}); err != nil {
		t.Fatal(err)
	}
}

func TestSharedListenerAndOneShotRetry(t *testing.T) {
	dir := t.TempDir()
	s := slackBridge{team: "T1", channel: "C1234", self: "U9", botID: "B9"}
	queue, err := s.pending(dir)
	if err != nil {
		t.Fatal(err)
	}
	event := `{"type":"message","channel":"C1234","user":"U2","ts":"1700000001.000001","text":"<@U1> hello"}`
	var env slackEnvelope
	if err = json.Unmarshal([]byte(`{"type":"events_api","payload":{"team_id":"T1","event":`+event+`}}`), &env); err != nil {
		t.Fatal(err)
	}
	var m slackevents.MessageEvent
	if err = json.Unmarshal([]byte(event), &m); err != nil || s.matches(&m, "U1", []string{"<@U1"}) {
		t.Fatal("duplicate review for the sync channel", err)
	}
	for range 2 {
		if err := s.receive(queue, env); err != nil {
			t.Fatal(err)
		}
	}
	entries, err := os.ReadDir(queue)
	if err != nil || len(entries) != 1 {
		t.Fatal(entries, err)
	}
	script := filepath.Join(dir, "panepals")
	t.Setenv("PATH", dir+":"+os.Getenv("PATH"))
	if err = os.WriteFile(script, []byte("#!/bin/sh\nexit 1\n"), 0o700); err != nil {
		t.Fatal(err)
	}
	if s.sync(t.Context(), dir) == nil {
		t.Fatal("failed import was not reported")
	}
	path := filepath.Join(queue, entries[0].Name())
	const want = "Slack sender: <@U2>\nReplies go to the original Slack thread. Use Slack mrkdwn.\n\n<@U1> hello"
	if raw, err := os.ReadFile(path); err != nil || string(raw) != want {
		t.Fatal(string(raw), err)
	}
	if err = os.WriteFile(script, []byte(`#!/bin/sh
set -eu
test "$*" = "external T1-C1234"
cat >/dev/null
printf '{"Root":"/test","Reports":[]}'
`), 0o700); err != nil {
		t.Fatal(err)
	}
	if err = s.sync(t.Context(), dir); err != nil {
		t.Fatal(err)
	}
	if _, err = os.Stat(path); !os.IsNotExist(err) {
		t.Fatal("successful import still pending")
	}
}
