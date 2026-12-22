package main

import (
	"bytes"
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"testing"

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
		{`{"channel_type":"im","subtype":"message_deleted"}`, false},
		{`{"subtype":"message_changed","message":{"user":"U2","text":"<@U1>","ts":"1.0"}}`, true},
	} {
		var m slackevents.MessageEvent
		if err := json.Unmarshal([]byte(tc.event), &m); err != nil {
			t.Fatal(err)
		}
		if matches(&m, "U1", []string{"<@U1", "<!subteam^S1"}) != tc.want {
			t.Error(tc.event)
		}
	}
}

func TestPop(t *testing.T) {
	dir := t.TempDir()
	const link = "https://example.slack.com/archives/C1/p123"
	for range 2 {
		if err := save(dir, "C1-1.23", link); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.WriteFile(filepath.Join(dir, ".pending-test"), []byte("partial"), 0o600); err != nil {
		t.Fatal(err)
	}
	if pop(dir, brokenPipe{}) == nil {
		t.Fatal("expected output failure")
	}
	var out bytes.Buffer
	for range 2 {
		if err := pop(dir, &out); err != nil {
			t.Fatal(err)
		}
	}
	if out.String() != link+"\n" {
		t.Fatal(out.String())
	}
}

type brokenPipe struct{}

func (brokenPipe) Write([]byte) (int, error) { return 0, io.ErrClosedPipe }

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
	if err = json.Unmarshal([]byte(event), &m); err != nil || !matches(&m, "U1", []string{"<@U1"}) {
		t.Fatal("personal mention missed", err)
	}
	for range 2 {
		if err := s.receive(queue, env); err != nil {
			t.Fatal(err)
		}
	}
	if err = pop(dir, io.Discard); err != nil {
		t.Fatal(err)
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
	if raw, err := os.ReadFile(path); err != nil || string(raw) != "<@U1> hello" {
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
