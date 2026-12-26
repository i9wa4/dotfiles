package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"syscall"
	"time"
	"unicode/utf8"
)

type slackBridge struct {
	bot, channel, self, team, botID string
	workspace                       string
	started                         int64
	client                          *http.Client
}

type slackResponse struct {
	OK    bool
	URL   string
	User  string `json:"user_id"`
	BotID string `json:"bot_id"`
	Team  string `json:"team_id"`
	Error string
}

func (s slackBridge) call(ctx context.Context, method, token string, data map[string]any) (slackResponse, error) {
	var result slackResponse
	body, err := json.Marshal(data)
	if err != nil {
		return result, err
	}
	req, err := http.NewRequestWithContext(ctx, "POST", "https://slack.com/api/"+method, bytes.NewReader(body))
	if err != nil {
		return result, err
	}
	req.Header.Set("Authorization", "Bearer "+token)
	req.Header.Set("Content-Type", "application/json; charset=utf-8")
	resp, err := s.client.Do(req)
	if err != nil {
		return result, fmt.Errorf("calling Slack %s request failed", method)
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode != 200 || json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&result) != nil || !result.OK {
		return result, fmt.Errorf("calling Slack %s failed (HTTP %d): %s", method, resp.StatusCode, result.Error)
	}
	return result, nil
}

type slackEnvelope struct {
	Type    string
	ID      string `json:"envelope_id"`
	Payload struct {
		Team  string `json:"team_id"`
		Event slackMessage
	}
}

type slackMessage struct {
	Type, Subtype, Channel, User, Text, TS string
	Username                               string
	BotID                                  string `json:"bot_id"`
	Thread                                 string `json:"thread_ts"`
	Edited                                 *struct{}
}

var (
	slackTime    = regexp.MustCompile(`^[0-9]{10,12}[.][0-9]{6}$`)
	slackChannel = regexp.MustCompile(`^[CG][A-Z0-9]{3,24}$`)
)

func (s slackBridge) request(env slackEnvelope) (string, []byte) {
	e := env.Payload.Event
	if env.Type != "events_api" || env.Payload.Team != s.team || e.Channel != s.channel || e.Type != "message" || (e.Subtype != "" && e.Subtype != "bot_message") || e.User == s.self || !slackTime.MatchString(e.TS) {
		return "", nil
	}
	posted, err := strconv.ParseInt(strings.Replace(e.TS, ".", "", 1), 10, 64)
	if err != nil || posted < s.started || (s.botID != "" && e.BotID == s.botID) || strings.TrimSpace(e.Text) == "" || strings.ContainsRune(e.Text, 0) {
		return "", nil
	}
	thread := e.Thread
	if thread == "" {
		thread = e.TS
	}
	if !slackTime.MatchString(thread) {
		return "", nil
	}
	name := "slack-" + s.channel + "-" + strings.ReplaceAll(thread+"-"+e.TS, ".", "_") + ".md"
	body := []byte(e.Text)
	if len(body) > 32768 {
		return "", nil
	}
	header := "Slack sender:"
	if e.Username != "" {
		header += fmt.Sprintf(" name=%q", e.Username)
	}
	if e.User != "" {
		header += " <@" + e.User + ">"
	}
	if e.BotID != "" {
		header += fmt.Sprintf(" bot=%q", e.BotID)
	}
	if s.workspace != "" {
		link := s.workspace + "/archives/" + s.channel + "/p" + strings.Replace(e.TS, ".", "", 1)
		if thread != e.TS {
			link += "?thread_ts=" + thread + "&cid=" + s.channel
		}
		header += "\nSource: " + link
	}
	header += "\nReplies go to the original Slack thread. Use Slack mrkdwn."
	if len(header)+2+len(body) <= 32768 {
		body = []byte(header + "\n\n" + e.Text)
	}
	return name, body
}

func (s slackBridge) thread(name string) string {
	suffix, ok := strings.CutPrefix(name, "slack-"+s.channel+"-")
	parts := strings.Split(strings.ReplaceAll(strings.TrimSuffix(suffix, ".md"), "_", "."), "-")
	if !ok || !strings.HasSuffix(name, ".md") || len(parts) != 2 || !slackTime.MatchString(parts[0]) || !slackTime.MatchString(parts[1]) {
		return ""
	}
	return parts[0]
}

func (s slackBridge) sendReports(ctx context.Context, root string, reports []report) error {
	for _, r := range reports {
		thread := s.thread(r.SourceFile)
		if !r.Fresh && thread == "" {
			continue
		}
		marker := filepath.Join(root, ".slack-sent-"+r.ID)
		if _, err := os.Lstat(marker); err == nil {
			continue
		} else if !os.IsNotExist(err) {
			return err
		}
		text := r.Body
		if !r.Fresh && r.State != "reply" {
			text = "[" + r.State + "] " + text
		}
		if len([]rune(text)) > 40000 {
			return errors.New("outgoing Slack report exceeds 40000 characters")
		}
		post := map[string]any{"channel": s.channel, "text": text, "mrkdwn": true, "unfurl_links": false, "unfurl_media": false}
		if !r.Fresh {
			post["thread_ts"] = thread
		}
		_, err := s.call(ctx, "chat.postMessage", s.bot, post)
		if err != nil {
			return err
		}
		file, err := os.OpenFile(marker, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o600)
		if err != nil {
			return err
		}
		if err = file.Close(); err != nil {
			return err
		}
	}
	return nil
}

func newBridge(ctx context.Context) (slackBridge, error) {
	started := time.Now().UnixMicro()
	s := slackBridge{bot: os.Getenv("SLACK_BOT_TOKEN"), channel: os.Getenv("SLACK_CHANNEL_ID"), client: &http.Client{Timeout: 15 * time.Second}}
	if !strings.HasPrefix(s.bot, "xoxb-") || !slackChannel.MatchString(s.channel) {
		return s, errors.New("set SLACK_BOT_TOKEN (xoxb-) and SLACK_CHANNEL_ID")
	}
	auth, err := s.call(ctx, "auth.test", s.bot, map[string]any{})
	if err != nil {
		return s, err
	}
	if auth.User == "" || auth.Team == "" {
		return s, errors.New("expected a Slack workspace bot")
	}
	s.workspace = strings.TrimRight(auth.URL, "/")
	s.self, s.team, s.botID, s.started = auth.User, auth.Team, auth.BotID, started
	return s, nil
}

func (s slackBridge) pending(dir string) (string, error) {
	if !teamID.MatchString(s.team) || !slackChannel.MatchString(s.channel) {
		return "", errors.New("invalid Slack destination")
	}
	path := filepath.Join(dir, s.team+"-"+s.channel)
	return path, os.MkdirAll(path, 0o700)
}

var teamID = regexp.MustCompile(`^T[A-Z0-9]+$`)

func (s slackBridge) receive(queue string, e slackEnvelope) error {
	name, body := s.request(e)
	if name == "" {
		return nil
	}
	return enqueue(queue, name, body)
}

func (s slackBridge) sync(ctx context.Context, dir string) (resultErr error) {
	queue, err := s.pending(dir)
	if err != nil {
		return err
	}
	lock, err := os.Open(queue)
	if err != nil {
		return err
	}
	defer func() { resultErr = errors.Join(resultErr, lock.Close()) }()
	if err = syscall.Flock(int(lock.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		return err
	}
	h, err := loadHistory(queue, s.started)
	if err != nil {
		return err
	}
	historyErr := s.catchUp(ctx, queue, &h)
	entries, err := os.ReadDir(queue)
	if err != nil {
		return err
	}
	for _, e := range entries {
		if !e.Type().IsRegular() || (s.thread(e.Name()) == "" && !localName.MatchString(e.Name())) {
			continue
		}
		path := filepath.Join(queue, e.Name())
		body, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		ts := s.postTime(e.Name())
		if ts == "" || !h.Sent[ts] {
			if _, err = s.exchange(ctx, e.Name(), body); err != nil {
				return err
			}
			if ts != "" && s.bot != "" {
				h.Sent[ts] = true
				if err = h.save(queue); err != nil {
					return err
				}
			}
		}
		if err = os.Remove(path); err != nil {
			return err
		}
	}
	if h.Complete {
		h.Oldest, h.Upper, h.Latest, h.Complete = h.Upper, "", "", false
		// Retain recent receipts for delayed socket redeliveries. Never
		// discard a pending live post just because it predates the scan.
		cutoff := min(h.Oldest, stamp(s.started-time.Hour.Microseconds()))
		for ts := range h.Sent {
			if ts < cutoff {
				delete(h.Sent, ts)
			}
		}
		if err = h.save(queue); err != nil {
			return err
		}
	}
	result, err := s.exchange(ctx, "", nil)
	if err != nil {
		return err
	}
	return errors.Join(historyErr, s.sendReports(ctx, result.Root, result.Reports))
}

type report struct {
	ID, State, Body, SourceFile string
	Fresh                       bool
}
type batch struct {
	Root    string
	Reports []report
}

func (s slackBridge) exchange(ctx context.Context, name string, body []byte) (batch, error) {
	var result batch
	raw, err := json.Marshal(map[string]string{"name": name, "body": string(body)})
	if err != nil {
		return result, err
	}
	ctx, cancel := context.WithTimeout(ctx, 40*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, "panepals", "external", s.team+"-"+s.channel)
	for _, entry := range os.Environ() {
		if !strings.HasPrefix(entry, "SLACK_") {
			cmd.Env = append(cmd.Env, entry)
		}
	}
	cmd.Stdin = bytes.NewReader(raw)
	cmd.Stderr = os.Stderr
	data, err := cmd.Output()
	if err != nil {
		return result, err
	}
	if err = json.Unmarshal(data, &result); err != nil {
		return result, err
	}
	if !filepath.IsAbs(result.Root) {
		return result, errors.New("invalid PanePals mailbox")
	}
	return result, nil
}

var localName = regexp.MustCompile(`^local-[A-Z2-7]+\.md$`)

func (s slackBridge) enqueueLocal(dir string, in io.Reader) error {
	body, err := io.ReadAll(io.LimitReader(in, 32769))
	if err != nil {
		return err
	}
	if len(body) > 32768 || len(bytes.TrimSpace(body)) == 0 || !utf8.Valid(body) || bytes.IndexByte(body, 0) >= 0 {
		return errors.New("expected nonempty UTF-8 text up to 32768 bytes")
	}
	queue, err := s.pending(dir)
	if err != nil {
		return err
	}
	return enqueue(queue, "local-"+rand.Text()+".md", body)
}
