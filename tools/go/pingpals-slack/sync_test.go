package main

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"
)

func TestSlackRouting(t *testing.T) {
	s := slackBridge{team: "T1", channel: "C1234", self: "U1", botID: "B1", started: 1700000001000000}
	var e slackEnvelope
	if err := json.Unmarshal([]byte(`{"type":"events_api","payload":{"team_id":"T1","event":{"type":"message","channel":"C1234","user":"U2","text":"check","ts":"1700000001.000001"}}}`), &e); err != nil {
		t.Fatal(err)
	}
	s.workspace = "https://example.slack.com"
	name, body := s.request(e)
	if s.thread(name) != e.Payload.Event.TS || string(body) != "Slack sender: <@U2>\nSource: https://example.slack.com/archives/C1234/p1700000001000001\nReplies go to the original Slack thread. Use Slack mrkdwn.\n\ncheck" {
		t.Fatal(name, string(body))
	}
	if retry, _ := s.request(e); retry != name {
		t.Fatal("unstable retry")
	}
	e.Payload.Event.Thread = "1700000000.000000"
	e.Payload.Event.Subtype = "bot_message"
	e.Payload.Event.BotID = "B2"
	e.Payload.Event.Username = "mini-uma"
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
	f := newThreadedReportFixture(t)
	calls := 0
	s := slackBridge{team: "T1", channel: "C1234", bot: "test"}
	s.client = &http.Client{Transport: slackTransport(func(r *http.Request) (*http.Response, error) {
		calls++
		var data map[string]any
		if err := json.NewDecoder(r.Body).Decode(&data); err != nil {
			t.Fatal(err)
		}
		if r.URL.Path != "/api/chat.postMessage" || data["channel"] != "C1234" || data["thread_ts"] != "1700000000.000000" || data["text"] != "[done] result" {
			t.Fatal(data)
		}
		if data["mrkdwn"] != true || data["blocks"] != nil {
			t.Fatal(data)
		}
		result := `{"ok":true,"channel":"C1234","ts":"1700000001.000001","message":{"thread_ts":"1700000000.000000"}}`
		if calls == 1 {
			result = `{"ok":false,"error":"ratelimited"}`
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(result))}, nil
	})}
	reports := []report{
		{ID: "foreign", SourceFile: "slack-C2222-1700000000_000000-1700000001_000001.md"},
		f.report,
	}
	for i := range 3 {
		if err := s.sendReports(t.Context(), f.root, reports); (err != nil) != (i == 0) {
			t.Fatal(i, err)
		}
		if i == 0 {
			expectNoFixtureFile(t, f.claim)
			expectFixtureFile(t, f.source, f.body)
		}
	}
	if calls != 2 {
		t.Fatal(calls)
	}
	expectNoFixtureFile(t, f.claim)
	expectFixtureFile(t, f.sent, f.body)
	expectNoFixtureFile(t, f.source)
}

func TestSlackFreshMrkdwn(t *testing.T) {
	text := "*Results*\n• A: OK"
	calls := 0
	s := slackBridge{team: "T1", channel: "C1234"}
	s.client = &http.Client{Transport: slackTransport(func(r *http.Request) (*http.Response, error) {
		calls++
		var data struct {
			Text   string
			Thread string `json:"thread_ts"`
			Blocks json.RawMessage
			Mrkdwn bool
		}
		if err := json.NewDecoder(r.Body).Decode(&data); err != nil {
			t.Fatal(err)
		}
		if data.Thread != "" || data.Text != text {
			t.Fatal(data)
		}
		result := fixtureSlackAck
		if !data.Mrkdwn || data.Blocks != nil {
			t.Fatal(data)
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(result))}, nil
	})}
	r := report{ID: fixtureReportID, Fresh: true, State: "message", Body: text}
	f := newReportFixture(t, r, text, "T1-C1234")
	if err := s.sendReports(t.Context(), f.root, []report{r}); err != nil || calls != 1 {
		t.Fatal(err, calls)
	}
}

const (
	fixtureReportID = "m-20261228T150000.000000000Z-AbCd12"
	fixtureSlackAck = `{"ok":true,"channel":"C1234","ts":"1700000001.000001"}`
)

type reportFixture struct {
	root, source, claim, sent string
	report                    report
	body                      string
}

func newReportFixture(t *testing.T, r report, body, destination string) reportFixture {
	t.Helper()
	root, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(root, 0o700); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"outbox", "sent"} {
		if err := os.Mkdir(filepath.Join(root, name), 0o700); err != nil {
			t.Fatal(err)
		}
	}
	writeFixtureFile(t, filepath.Join(root, ".lock"), "")
	binding, err := json.Marshal(map[string]string{"root": root, "destination": destination, "workspace": "~/repo", "session": "team", "node": "worker"})
	if err != nil {
		t.Fatal(err)
	}
	writeFixtureFile(t, filepath.Join(root, "binding.json"), string(binding))
	f := reportFixture{
		root: root, source: filepath.Join(root, "outbox", r.ID+".md"),
		claim: filepath.Join(root, "outbox", "."+r.ID+".claim"),
		sent:  filepath.Join(root, "sent", r.ID+".md"), report: r, body: body,
	}
	writeFixtureFile(t, f.source, body)
	return f
}

func newThreadedReportFixture(t *testing.T) reportFixture {
	t.Helper()
	r := report{ID: fixtureReportID, SourceFile: "slack-C1234-1700000000_000000-1700000001_000001.md", State: "done", Body: "result"}
	return newReportFixture(t, r, "# done\n\nExchange: "+r.ID+"\nReport: "+r.ID+"\nState: done\n\nresult", "T1-C1234")
}

func writeFixtureFile(t *testing.T, path, text string) {
	t.Helper()
	if err := os.WriteFile(path, []byte(text), 0o600); err != nil {
		t.Fatal(err)
	}
}

func expectFixtureFile(t *testing.T, path, text string) {
	t.Helper()
	got, err := os.ReadFile(path)
	if err != nil || string(got) != text {
		t.Fatalf("%s: got %q, %v, want %q", filepath.Base(path), got, err, text)
	}
}

func expectNoFixtureFile(t *testing.T, path string) {
	t.Helper()
	if _, err := os.Lstat(path); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("%s: expected absent, got %v", filepath.Base(path), err)
	}
}

func lockFixture(t *testing.T, root string) *os.File {
	t.Helper()
	lock, err := os.OpenFile(filepath.Join(root, ".lock"), os.O_RDWR, 0)
	if err != nil {
		t.Fatal(err)
	}
	if err := syscall.Flock(int(lock.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		_ = lock.Close()
		t.Fatal(err)
	}
	return lock
}

func closeFixtureLock(t *testing.T, lock *os.File) {
	t.Helper()
	if err := lock.Close(); err != nil {
		t.Error(err)
	}
}

func fixtureSlackResponse(text string) (*http.Response, error) {
	return &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(text))}, nil
}

func (f reportFixture) digest() string { return fmt.Sprintf("%x\n", sha256.Sum256([]byte(f.body))) }

func (f reportFixture) send(t *testing.T, transport slackTransport) error {
	t.Helper()
	s := slackBridge{team: "T1", channel: "C1234", client: &http.Client{Transport: transport}}
	return s.sendReports(t.Context(), f.root, []report{f.report})
}

func TestSlackReportAmbiguousDeliveryStaysHeld(t *testing.T) {
	for _, tc := range []struct {
		name     string
		response string
	}{
		{"timeout", ""},
		{"malformed acknowledgment", `{"ok":true`},
		{"trailing response data", fixtureSlackAck + `{"ok":true}`},
		{"missing acknowledgment fields", `{"ok":true}`},
		{"wrong channel acknowledgment", `{"ok":true,"channel":"C2222","ts":"1700000001.000001"}`},
		{"wrong returned thread", `{"ok":true,"channel":"C1234","ts":"1700000001.000001","message":{"thread_ts":"1700000000.000002"}}`},
		{"split post", `{"ok":true,"channel":"C1234","ts":"1700000001.000001","split_message_timestamps":["1700000001.000000","1700000001.000001"]}`},
		{"malformed split indication", `{"ok":true,"channel":"C1234","ts":"1700000001.000001","split_message_timestamps":null}`},
		{"truncation warning", `{"ok":true,"channel":"C1234","ts":"1700000001.000001","response_metadata":{"warnings":["message_truncated"]}}`},
		{"top-level truncation warning", `{"ok":true,"channel":"C1234","ts":"1700000001.000001","warning":"message_truncated"}`},
		{"trailing provider bytes beyond cutoff", fixtureSlackAck + strings.Repeat(" ", maxSlackResponseBytes) + `{"ok":false}`},
		{"oversized response even with whitespace", fixtureSlackAck + strings.Repeat(" ", maxSlackResponseBytes)},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newThreadedReportFixture(t)
			calls := 0
			err := f.send(t, func(_ *http.Request) (*http.Response, error) {
				calls++
				lock := lockFixture(t, f.root)
				defer closeFixtureLock(t, lock)
				expectFixtureFile(t, f.claim, f.digest())
				expectFixtureFile(t, f.source, f.body)
				expectNoFixtureFile(t, f.sent)
				if tc.response == "" {
					return nil, context.DeadlineExceeded
				}
				return fixtureSlackResponse(tc.response)
			})
			if err == nil || calls != 1 {
				t.Fatal(calls, err)
			}
			old := time.Unix(1, 0)
			if err := os.Chtimes(f.claim, old, old); err != nil {
				t.Fatal(err)
			}
			if err := f.send(t, f.unexpectedPost(t)); err != nil {
				t.Fatal(err)
			}
			expectFixtureFile(t, f.claim, f.digest())
			expectFixtureFile(t, f.source, f.body)
			expectNoFixtureFile(t, f.sent)
		})
	}
}

func (f reportFixture) unexpectedPost(t *testing.T) slackTransport {
	t.Helper()
	return func(*http.Request) (*http.Response, error) {
		t.Fatalf("%s must stay at the filesystem boundary", f.report.ID)
		return nil, nil
	}
}

func TestSlackReportFailsClosedBeforePost(t *testing.T) {
	for _, tc := range []struct {
		name      string
		prepare   func(*testing.T, reportFixture)
		wantError bool
	}{
		{"previous process claim", func(t *testing.T, f reportFixture) { writeFixtureFile(t, f.claim, f.digest()) }, false},
		{"bad claim", func(t *testing.T, f reportFixture) { writeFixtureFile(t, f.claim, "bad\n") }, true},
		{"conflicting archive", func(t *testing.T, f reportFixture) { writeFixtureFile(t, f.sent, "different\n") }, true},
		{"same archive", func(t *testing.T, f reportFixture) { writeFixtureFile(t, f.sent, f.body) }, false},
		{"wrong binding", func(t *testing.T, f reportFixture) {
			writeFixtureFile(t, filepath.Join(f.root, "binding.json"), `{"destination":"T2-C1234"}`)
		}, true},
		{"held physical lock", func(t *testing.T, f reportFixture) {
			lock := lockFixture(t, f.root)
			t.Cleanup(func() { closeFixtureLock(t, lock) })
		}, true},
		{"legacy receipt", func(t *testing.T, f reportFixture) {
			writeFixtureFile(t, filepath.Join(f.root, ".slack-sent-"+f.report.ID), "")
		}, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newThreadedReportFixture(t)
			tc.prepare(t, f)
			if err := f.send(t, f.unexpectedPost(t)); (err != nil) != tc.wantError {
				t.Fatal(err)
			}
			expectFixtureFile(t, f.source, f.body)
		})
	}
}

func TestSlackReportKeepsNewClaimAfterIdenticalReplacement(t *testing.T) {
	for _, response := range []string{fixtureSlackAck, `{"ok":false,"error":"ratelimited"}`} {
		t.Run(response, func(t *testing.T) {
			f := newThreadedReportFixture(t)
			err := f.send(t, func(_ *http.Request) (*http.Response, error) {
				lock := lockFixture(t, f.root)
				defer closeFixtureLock(t, lock)
				expectFixtureFile(t, f.claim, f.digest())
				if err := os.Remove(f.claim); err != nil {
					t.Fatal(err)
				}
				writeFixtureFile(t, f.claim, f.digest())
				return fixtureSlackResponse(response)
			})
			if err == nil || !strings.Contains(err.Error(), "claim owner changed") {
				t.Fatal(err)
			}
			expectFixtureFile(t, f.claim, f.digest())
			expectFixtureFile(t, f.source, f.body)
			expectNoFixtureFile(t, f.sent)
		})
	}
}

func TestSlackSharedNativeFixture(t *testing.T) {
	const (
		id     = "m-20260101T000000.000000000Z-Ab12Cd"
		body   = "PanePals synthetic report.\n"
		digest = "c19e7b012c86c1d6a513cdbe9d6d65bd4ef6bed382bb6ac05249624bcd195429\n"
	)
	r := report{ID: id, State: "message", Body: body, Fresh: true}
	a := newReportFixture(t, r, body, "synthetic-slack-a")
	b := newReportFixture(t, r, body, "synthetic-slack-b")
	if len(body) != 27 || a.digest() != digest || len(digest) != 65 {
		t.Fatal("native fixture bytes changed")
	}
	calls := map[string]int{}
	s := slackBridge{team: "synthetic"}
	s.client = &http.Client{Transport: slackTransport(func(request *http.Request) (*http.Response, error) {
		var post struct {
			Channel string
			Text    string
		}
		if err := json.NewDecoder(request.Body).Decode(&post); err != nil {
			t.Fatal(err)
		}
		if post.Text != body {
			t.Fatal(post)
		}
		f := a
		if post.Channel == "slack-b" {
			f = b
		}
		calls[post.Channel]++
		lock := lockFixture(t, f.root)
		defer closeFixtureLock(t, lock)
		expectFixtureFile(t, f.claim, digest)
		ack, err := json.Marshal(struct {
			OK      bool
			Channel string
			TS      string
		}{true, post.Channel, "1700000001.000001"})
		if err != nil {
			t.Fatal(err)
		}
		return fixtureSlackResponse(string(ack))
	})}
	s.channel = "slack-b"
	if err := s.sendReports(t.Context(), a.root, []report{r}); err == nil {
		t.Fatal("different destination accepted at the same root")
	}
	expectNoFixtureFile(t, a.claim)
	expectNoFixtureFile(t, b.claim)

	heartbeat := report{ID: id, State: "done", Body: body}
	if err := s.sendReports(t.Context(), b.root, []report{heartbeat}); err != nil {
		t.Fatal(err)
	}
	expectNoFixtureFile(t, b.claim)
	if len(calls) != 0 {
		t.Fatal(calls)
	}
	for _, target := range []struct {
		fixture reportFixture
		channel string
	}{{a, "slack-a"}, {b, "slack-b"}} {
		f := target.fixture
		s.channel = target.channel
		before, err := os.Stat(f.source)
		if err != nil {
			t.Fatal(err)
		}
		for range 2 {
			if err := s.sendReports(t.Context(), f.root, []report{r}); err != nil {
				t.Fatal(err)
			}
		}
		after, err := os.Stat(f.sent)
		if err != nil || !os.SameFile(before, after) {
			t.Fatal("archive did not preserve the original file", err)
		}
		expectNoFixtureFile(t, f.source)
		expectFixtureFile(t, f.sent, body)
		expectNoFixtureFile(t, f.claim)
		entries, err := os.ReadDir(filepath.Dir(f.sent))
		if err != nil || len(entries) != 1 || entries[0].Name() != filepath.Base(f.sent) {
			t.Fatal(entries, err)
		}
	}
	if calls["slack-a"] != 1 || calls["slack-b"] != 1 || len(calls) != 2 {
		t.Fatal(calls)
	}
}

func TestSlackRecoverCompletedReportClaim(t *testing.T) {
	for _, tc := range []struct {
		name      string
		change    func(*testing.T, reportFixture)
		wantError bool
		wantClaim bool
	}{
		{name: "matching residual"},
		{name: "wrong claim digest", change: func(t *testing.T, f reportFixture) {
			writeFixtureFile(t, f.claim, strings.Repeat("0", 64)+"\n")
		}, wantError: true, wantClaim: true},
		{name: "conflicting archive", change: func(t *testing.T, f reportFixture) {
			writeFixtureFile(t, f.sent, "unmatched bytes\n")
		}, wantError: true, wantClaim: true},
		{name: "same bytes also pending", change: func(t *testing.T, f reportFixture) {
			writeFixtureFile(t, f.source, f.body)
		}, wantClaim: true},
		{name: "different binding", change: func(t *testing.T, f reportFixture) {
			writeFixtureFile(t, filepath.Join(f.root, "binding.json"), `{"destination":"T2-C1234"}`)
		}, wantError: true, wantClaim: true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newThreadedReportFixture(t)
			if err := os.Rename(f.source, f.sent); err != nil {
				t.Fatal(err)
			}
			writeFixtureFile(t, f.claim, f.digest())
			unrelated := filepath.Join(f.root, "outbox", ".other.claim")
			writeFixtureFile(t, unrelated, "preserve\n")
			if tc.change != nil {
				tc.change(t, f)
			}
			before, err := os.Stat(f.sent)
			if err != nil {
				t.Fatal(err)
			}
			sent, err := os.ReadFile(f.sent)
			if err != nil {
				t.Fatal(err)
			}
			digest, err := os.ReadFile(f.claim)
			if err != nil {
				t.Fatal(err)
			}
			for range 2 {
				if err := f.send(t, f.unexpectedPost(t)); (err != nil) != tc.wantError {
					t.Fatal(err)
				}
			}
			after, err := os.Stat(f.sent)
			if err != nil || !os.SameFile(before, after) {
				t.Fatal("sent file changed in recovery", err)
			}
			expectFixtureFile(t, f.sent, string(sent))
			expectFixtureFile(t, unrelated, "preserve\n")
			if tc.wantClaim {
				expectFixtureFile(t, f.claim, string(digest))
			} else {
				expectNoFixtureFile(t, f.source)
				expectNoFixtureFile(t, f.claim)
				entries, err := os.ReadDir(filepath.Dir(f.sent))
				if err != nil || len(entries) != 1 || entries[0].Name() != filepath.Base(f.sent) {
					t.Fatal(entries, err)
				}
			}
		})
	}
}

func TestSlackNativeExchangeRunsWithoutPhysicalLock(t *testing.T) {
	f := newThreadedReportFixture(t)
	dir := t.TempDir()
	exe, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	out, err := json.Marshal(batch{Root: f.root, Reports: []report{f.report}})
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("PANEPALS_FIXTURE_LOCK", f.root)
	t.Setenv("PANEPALS_FIXTURE_TEST_EXE", exe)
	t.Setenv("PANEPALS_FIXTURE_OUTPUT", string(out))
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
	script := `#!/bin/sh
set -eu
test "$*" = "external T1-C1234"
cat > /dev/null
"$PANEPALS_FIXTURE_TEST_EXE" -test.run='^TestSlackFixtureTryLock$' >&2
printf '%s' "$PANEPALS_FIXTURE_OUTPUT"
`
	if err := os.WriteFile(filepath.Join(dir, "panepals"), []byte(script), 0o700); err != nil {
		t.Fatal(err)
	}
	calls := 0
	s := slackBridge{team: "T1", channel: "C1234", client: &http.Client{Transport: slackTransport(func(_ *http.Request) (*http.Response, error) {
		calls++
		return fixtureSlackResponse(fixtureSlackAck)
	})}}
	if err := s.sync(t.Context(), t.TempDir()); err != nil || calls != 1 {
		t.Fatal(calls, err)
	}
	expectFixtureFile(t, f.sent, f.body)
}

func TestSlackFixtureTryLock(t *testing.T) {
	if root := os.Getenv("PANEPALS_FIXTURE_LOCK"); root != "" {
		if err := lockFixture(t, root).Close(); err != nil {
			t.Fatal(err)
		}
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
