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
