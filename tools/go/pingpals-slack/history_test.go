package main

import (
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestHistoryRecovery(t *testing.T) {
	dir := t.TempDir()
	s := slackBridge{channel: "C1234", team: "T1", self: "U1", bot: "test", started: 1700000100000000}
	queue, err := s.pending(dir)
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", dir+":"+os.Getenv("PATH"))
	log := filepath.Join(dir, "calls")
	t.Setenv("CALLS", log)
	script := `#!/bin/sh
set -eu
input=$(cat)
case "$input" in
*second*) if [ ! -e "$CALLS.retry" ]; then touch "$CALLS.retry"; exit 1; fi ;;
esac
echo "$input" >> "$CALLS"
echo '{"Root":"/test"}'
`
	if err = os.WriteFile(filepath.Join(dir, "panepals"), []byte(script), 0o700); err != nil {
		t.Fatal(err)
	}
	calls := 0
	s.client = &http.Client{Transport: slackTransport(func(r *http.Request) (*http.Response, error) {
		calls++
		q := r.URL.Query()
		if r.URL.Path != "/api/conversations.history" || q.Get("channel") != s.channel || q.Get("oldest") != "1699996500.000000" || r.Header.Get("Authorization") != "Bearer test" {
			t.Fatal(r.URL)
		}
		var body string
		switch calls {
		case 1:
			body = `{"ok":true,"has_more":true,"messages":[{"type":"message","ts":"1700000002.000001","user":"U2","text":"second"}]}`
		case 2:
			if q.Get("latest") != "1700000002.000001" {
				t.Fatal(q)
			}
			body = `{"ok":true,"messages":[{"type":"message","ts":"1700000001.000001","user":"U2","text":"first"},{"type":"message","ts":"1700000000.000001","user":"U1","text":"ignore"}]}`
		default:
			t.Fatal("unexpected history retry")
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(body))}, nil
	})}
	if err = s.sync(t.Context(), dir); err != nil {
		t.Fatal(err)
	}
	var env slackEnvelope
	env.Type = "events_api"
	env.Payload.Team = s.team
	env.Payload.Event = slackMessage{Type: "message", Channel: s.channel, TS: "1700000002.000001", User: "U2", Text: "second"}
	s.started += time.Minute.Microseconds()
	listener := s
	listener.started = 1700000000000000
	if err = listener.receive(queue, env); err != nil {
		t.Fatal(err)
	}
	if err = s.sync(t.Context(), dir); err == nil {
		t.Fatal("expected partial failure")
	}
	h, err := loadHistory(queue, s.started)
	if err != nil || h.Oldest != "1699996500.000000" || !h.Sent["1700000001.000001"] {
		t.Fatal(h, err)
	}
	if err = s.sync(t.Context(), dir); err != nil {
		t.Fatal(err)
	}
	if err = listener.receive(queue, env); err != nil {
		t.Fatal(err)
	}
	if err = s.sync(t.Context(), dir); err != nil {
		t.Fatal(err)
	}
	h, err = loadHistory(queue, s.started)
	if err != nil || h.Oldest != "1700000094.999999" {
		t.Fatal(h, err)
	}
	data, err := os.ReadFile(log)
	got := string(data)
	if err != nil || strings.Count(got, "first") != 1 || strings.Count(got, "second") != 1 || strings.Index(got, "first") > strings.Index(got, "second") || strings.Contains(got, "ignore") {
		t.Fatal(got, err)
	}
}

func TestHistoryRetryAfter(t *testing.T) {
	dir := t.TempDir()
	s := slackBridge{channel: "C1234", team: "T1", bot: "test", started: time.Now().UnixMicro()}
	calls := 0
	s.client = &http.Client{Transport: slackTransport(func(r *http.Request) (*http.Response, error) {
		calls++
		return &http.Response{StatusCode: 429, Header: http.Header{"Retry-After": {"120"}}, Body: http.NoBody}, nil
	})}
	for range 2 {
		h, err := loadHistory(dir, s.started)
		if err != nil {
			t.Fatal(err)
		}
		if err = s.catchUp(t.Context(), dir, &h); err != nil {
			t.Fatal(err)
		}
		s.started += time.Minute.Microseconds()
	}
	if calls != 1 {
		t.Fatal(calls)
	}
}
