package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/gorilla/websocket"
)

type slackBridge struct {
	app, bot, channel, self, team, botID string
	started                              int64
	client                               *http.Client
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
		Event struct {
			Type, Subtype, Channel, User, Text, TS string
			BotID                                  string `json:"bot_id"`
			Thread                                 string `json:"thread_ts"`
		}
	}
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

func (s slackBridge) publish(ctx context.Context, g *adapter) error {
	reports, err := g.exchange("", nil)
	if err != nil {
		return err
	}
	return s.sendReports(ctx, g.root, reports)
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
		post := map[string]any{"channel": s.channel, "text": text, "mrkdwn": false, "unfurl_links": false, "unfurl_media": false}
		// Keep text for notifications, screen readers and clients without blocks.
		if len([]rune(text)) <= 12000 {
			post["blocks"] = []map[string]string{{"type": "markdown", "text": text}}
		}
		if !r.Fresh {
			post["thread_ts"] = thread
		}
		result, err := s.call(ctx, "chat.postMessage", s.bot, post)
		if err != nil && result.Error == "invalid_blocks" && post["blocks"] != nil {
			delete(post, "blocks")
			_, err = s.call(ctx, "chat.postMessage", s.bot, post)
		}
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

func (s slackBridge) connect(ctx context.Context, g *adapter) error {
	info, err := s.call(ctx, "apps.connections.open", s.app, map[string]any{})
	if err != nil {
		return err
	}
	if !strings.HasPrefix(info.URL, "wss://") {
		return errors.New("invalid Slack socket URL")
	}
	ws, resp, err := websocket.DefaultDialer.DialContext(ctx, info.URL, nil)
	if resp != nil {
		_ = resp.Body.Close()
	}
	if err != nil {
		return errors.New("cannot connect to Slack socket")
	}
	defer func() { _ = ws.Close() }()
	ws.SetReadLimit(2 << 20)
	refresh := func() error { return ws.SetReadDeadline(time.Now().Add(2 * time.Minute)) }
	ping := ws.PingHandler()
	ws.SetPingHandler(func(data string) error {
		if err := refresh(); err != nil {
			return err
		}
		return ping(data)
	})
	events := make(chan slackEnvelope)
	done := make(chan struct{})
	defer close(done)
	go func() {
		defer close(events)
		for {
			var e slackEnvelope
			if refresh() != nil || ws.ReadJSON(&e) != nil || e.Type == "disconnect" {
				return
			}
			select {
			case events <- e:
			case <-done:
				return
			}
		}
	}()
	var last time.Time
	tick := time.NewTicker(5 * time.Second)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return nil
		case <-tick.C:
			info, err := os.Stat(filepath.Join(g.root, "outbox"))
			if err != nil {
				return err
			}
			if !info.ModTime().Equal(last) {
				if err := s.publish(ctx, g); err != nil {
					return err
				}
				last = info.ModTime()
			}
		case e, ok := <-events:
			if !ok {
				return errors.New("lost Slack socket connection")
			}
			if e.ID == "" {
				continue
			}
			name, body := s.request(e)
			if name != "" {
				if _, err := g.exchange(name, body); err != nil {
					return err
				}
			}
			if err := ws.SetWriteDeadline(time.Now().Add(3 * time.Second)); err != nil {
				return err
			}
			if ws.WriteJSON(map[string]string{"envelope_id": e.ID}) != nil {
				return errors.New("could not acknowledge Slack event")
			}

		}
	}
}

func syncSlack() error {
	started := time.Now().UnixMicro()
	s := slackBridge{app: os.Getenv("SLACK_APP_TOKEN"), bot: os.Getenv("SLACK_BOT_TOKEN"), channel: os.Getenv("SLACK_CHANNEL_ID"), client: &http.Client{Timeout: 15 * time.Second}}
	if !strings.HasPrefix(s.app, "xapp-") || !strings.HasPrefix(s.bot, "xoxb-") || !slackChannel.MatchString(s.channel) {
		return errors.New("set SLACK_APP_TOKEN (xapp-), SLACK_BOT_TOKEN (xoxb-) and SLACK_CHANNEL_ID")
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	auth, err := s.call(ctx, "auth.test", s.bot, map[string]any{})
	if err != nil {
		return err
	}
	if auth.User == "" || auth.Team == "" {
		return errors.New("expected a Slack workspace bot")
	}
	s.self, s.team, s.botID, s.started = auth.User, auth.Team, auth.BotID, started
	return runSlackListener(ctx, 5*time.Second, func() error {
		return s.serve(ctx)
	}, func() error { return nil })
}

type report struct {
	ID, State, Body, SourceFile string
	Fresh                       bool
}
type adapter struct {
	root string
	enc  *json.Encoder
	dec  *json.Decoder
}

func (g *adapter) exchange(name string, body []byte) ([]report, error) {
	if err := g.enc.Encode(map[string]string{"name": name, "body": string(body)}); err != nil {
		return nil, err
	}
	var response struct {
		Root    string
		Reports []report
	}
	if err := g.dec.Decode(&response); err != nil {
		return nil, err
	}
	if !filepath.IsAbs(response.Root) || g.root != "" && response.Root != g.root {
		return nil, errors.New("unexpected external mailbox")
	}
	g.root = response.Root
	return response.Reports, nil
}

func (s slackBridge) serve(ctx context.Context) error {
	child, cancel := context.WithCancel(ctx)
	defer cancel()
	cmd := exec.CommandContext(child, "panepals", "daemon", "--", "external", s.team+"-"+s.channel)
	for _, entry := range os.Environ() {
		if !strings.HasPrefix(entry, "SLACK_") {
			cmd.Env = append(cmd.Env, entry)
		}
	}
	cmd.Stderr = os.Stderr
	in, err := cmd.StdinPipe()
	if err != nil {
		return err
	}
	out, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	if err = cmd.Start(); err != nil {
		return err
	}
	defer func() { _ = in.Close(); cancel(); _ = cmd.Wait() }()
	g := &adapter{enc: json.NewEncoder(in), dec: json.NewDecoder(out)}
	if err = s.publish(ctx, g); err != nil {
		return err
	}
	fmt.Fprintf(os.Stderr, "pingpals sync slack: channel %s, mailbox %s\n", s.channel, g.root)
	return s.connect(ctx, g)
}

func runSlackListener(ctx context.Context, delay time.Duration, serve, refresh func() error) error {
	for ctx.Err() == nil {
		err := serve()
		for err != nil && ctx.Err() == nil {
			fmt.Fprintf(os.Stderr, "pingpals sync slack: %v (retry in %s)\n", err, delay)
			select {
			case <-ctx.Done():
				return nil
			case <-time.After(delay):
			}
			err = refresh()
		}

	}
	return nil
}
