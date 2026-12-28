package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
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
	SplitMessageTimestamps json.RawMessage `json:"split_message_timestamps"`
	Warning                string
	Message                struct {
		Thread *string `json:"thread_ts"`
	}
	Metadata struct {
		Warnings []string
	} `json:"response_metadata"`
	OK          *bool
	Channel, TS string
	URL         string
	User        string `json:"user_id"`
	BotID       string `json:"bot_id"`
	Team        string `json:"team_id"`
	Error       string
}

const maxSlackResponseBytes = 1 << 20

var errSlackRateLimited = errors.New("report was rate limited by Slack before posting")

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
	if method == "chat.postMessage" && resp.StatusCode == http.StatusTooManyRequests {
		return result, errSlackRateLimited
	}
	if resp.StatusCode != http.StatusOK {
		return result, fmt.Errorf("calling Slack %s failed (HTTP %d)", method, resp.StatusCode)
	}
	if method == "chat.postMessage" {
		raw, err := io.ReadAll(io.LimitReader(resp.Body, maxSlackResponseBytes+1))
		if err != nil || len(raw) > maxSlackResponseBytes || json.Unmarshal(raw, &result) != nil {
			return result, errors.New("invalid Slack report acknowledgment")
		}
		if result.OK != nil && !*result.OK && (result.Error == "ratelimited" || result.Error == "rate_limited") {
			return result, errSlackRateLimited
		}
	}
	if method != "chat.postMessage" {
		if err := json.NewDecoder(io.LimitReader(resp.Body, maxSlackResponseBytes)).Decode(&result); err != nil {
			return result, fmt.Errorf("calling Slack %s failed (HTTP %d)", method, resp.StatusCode)
		}
	}
	if result.OK == nil || !*result.OK {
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

var slackReportID = regexp.MustCompile("^m-(?:[0-9a-f]{32}|[0-9]{8}T[0-9]{6}[.][0-9]{9}Z-(?:[A-Za-z0-9]{6}|[0-9a-f]{32}))$")

func validSlackReportID(id string) bool {
	if !slackReportID.MatchString(id) {
		return false
	}
	if len(id) == 34 {
		return true
	}
	const layout = "20060102T150405.000000000Z"
	at, err := time.Parse(layout, id[2:2+len(layout)])
	return err == nil && at.Year() >= 1
}

func (r report) matchesOutbox(raw []byte) bool {
	if r.Fresh && r.State == "message" || !r.Fresh && r.State == "reply" {
		return bytes.Equal(raw, []byte(r.Body))
	}
	parts := strings.SplitN(string(raw), "\n\n", 3)
	if len(parts) != 3 || parts[0] != "# "+r.State {
		return false
	}
	fields := strings.Split(parts[1], "\n")
	if len(fields) != 3 || !strings.HasPrefix(fields[0], "Exchange: ") ||
		!validSlackReportID(strings.TrimPrefix(fields[0], "Exchange: ")) ||
		fields[1] != "Report: "+r.ID || fields[2] != "State: "+r.State {
		return false
	}
	switch r.State {
	case "done", "blocked":
		return parts[2] == r.Body
	case "pending":
		tail, ok := strings.CutPrefix(parts[2], r.Body+"\n\nScope SHA256: ")
		scope, _, found := strings.Cut(tail, "\n")
		if !ok || !found || len(scope) != 64 || strings.Trim(scope, "0123456789abcdef") != "" {
			return false
		}
		answer := "answer--" + r.ID + "--" + scope + "--"
		return tail == scope+"\nPublish your reason as plain text in exactly one of these inbox files:\n- "+
			answer+"approve.md\n- "+answer+"decline.md\n"
	}
	return false
}

type slackOutbox struct {
	path, destination string
	root              *os.Root
	lock              *os.File
	binding           []byte
}

func privateOutboxEntry(info os.FileInfo, directory bool) bool {
	owner, ok := info.Sys().(*syscall.Stat_t)
	return ok && int(owner.Uid) == os.Geteuid() && info.Mode().Perm()&0o077 == 0 &&
		((directory && info.IsDir()) || (!directory && info.Mode().IsRegular()))
}

func openSlackOutbox(path, destination string) (*slackOutbox, error) {
	physical, err := filepath.EvalSymlinks(path)
	if err != nil || !filepath.IsAbs(path) || physical != path {
		return nil, errors.New("report route for Slack must be a physical path")
	}
	root, err := os.OpenRoot(path)
	if err != nil {
		return nil, err
	}
	lock, err := root.OpenFile(".lock", os.O_RDWR|syscall.O_NOFOLLOW|syscall.O_NONBLOCK, 0)
	if err != nil {
		_ = root.Close()
		return nil, err
	}
	return &slackOutbox{path: path, destination: destination, root: root, lock: lock}, nil
}

func samePrivateFile(root *os.Root, name string, file *os.File) bool {
	current, err := root.Lstat(name)
	info, infoErr := file.Stat()
	return err == nil && infoErr == nil && privateOutboxEntry(current, false) && os.SameFile(current, info)
}

func readPrivateOutbox(root *os.Root, name string, limit int64) ([]byte, error) {
	file, err := root.OpenFile(name, os.O_RDONLY|syscall.O_NOFOLLOW|syscall.O_NONBLOCK, 0)
	if err != nil {
		return nil, err
	}
	defer func() { _ = file.Close() }()
	return readPrivateOutboxFile(root, name, file, limit)
}

func readPrivateOutboxFile(root *os.Root, name string, file *os.File, limit int64) ([]byte, error) {
	if !samePrivateFile(root, name, file) {
		return nil, errors.New("unowned Slack report entry")
	}
	raw, err := io.ReadAll(io.LimitReader(file, limit+1))
	if err != nil {
		return nil, err
	}
	if len(raw) == 0 || int64(len(raw)) > limit || !samePrivateFile(root, name, file) {
		return nil, errors.New("invalid Slack report entry")
	}
	return raw, nil
}

func (o *slackOutbox) withLock(fn func() error) (resultErr error) {
	if err := syscall.Flock(int(o.lock.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		return err
	}
	defer func() { resultErr = errors.Join(resultErr, syscall.Flock(int(o.lock.Fd()), syscall.LOCK_UN)) }()
	physical, err := filepath.EvalSymlinks(o.path)
	current, pathErr := os.Lstat(o.path)
	opened, rootErr := o.root.Stat(".")
	if err != nil || physical != o.path || pathErr != nil || rootErr != nil ||
		!privateOutboxEntry(current, true) || !os.SameFile(current, opened) || !samePrivateFile(o.root, ".lock", o.lock) {
		return errors.New("report route or lock for Slack changed")
	}
	raw, err := readPrivateOutbox(o.root, "binding.json", 8192)
	if err != nil {
		return err
	}
	var binding struct {
		Destination, Root string
		GitHub            bool
	}
	if json.Unmarshal(raw, &binding) != nil || binding.Root != o.path || binding.Destination != o.destination ||
		binding.GitHub || o.binding != nil && !bytes.Equal(o.binding, raw) {
		return errors.New("slack report binding changed or does not match")
	}
	o.binding = raw
	return fn()
}

func (o *slackOutbox) checkBox(name string) error {
	info, err := o.root.Lstat(name)
	if err != nil {
		return err
	}
	if !privateOutboxEntry(info, true) {
		return errors.New("slack report box is not an owned private directory")
	}
	return nil
}

func syncReportBox(root *os.Root, name string) error {
	dir, err := root.Open(name)
	if err != nil {
		return err
	}
	defer func() { _ = dir.Close() }()
	return dir.Sync()
}

func (o *slackOutbox) releaseClaim(name string, claim *os.File) error {
	if !samePrivateFile(o.root, name, claim) {
		return errors.New("slack report claim owner changed")
	}
	if err := o.root.Remove(name); err != nil {
		return err
	}
	return syncReportBox(o.root, "outbox")
}

func (o *slackOutbox) finishSentReport(name string, claim *os.File) error {
	if err := errors.Join(syncReportBox(o.root, "sent"), syncReportBox(o.root, "outbox")); err != nil {
		return err
	}
	return o.releaseClaim(name, claim)
}

func (s slackBridge) sendReports(ctx context.Context, root string, reports []report) error {
	for _, r := range reports {
		thread := s.thread(r.SourceFile)
		if !r.Fresh && thread == "" {
			continue
		}
		if err := s.sendReport(ctx, root, r, thread); err != nil {
			return err
		}
	}
	return nil
}

func (s slackBridge) sendReport(ctx context.Context, root string, r report, thread string) error {
	if !validSlackReportID(r.ID) {
		return errors.New("invalid Slack report ID")
	}
	text := r.Body
	if !r.Fresh && r.State != "reply" {
		text = "[" + r.State + "] " + text
	}
	if utf8.RuneCountInString(text) > 40000 {
		return errors.New("outgoing Slack report exceeds 40000 characters")
	}
	outbox, err := openSlackOutbox(root, s.team+"-"+s.channel)
	if err != nil {
		return err
	}
	defer func() { _ = outbox.root.Close() }()
	defer func() { _ = outbox.lock.Close() }()

	original := "outbox/" + r.ID + ".md"
	sent := "sent/" + r.ID + ".md"
	claimName := "outbox/." + r.ID + ".claim"
	var claim *os.File
	var reportBytes, claimBytes []byte
	defer func() {
		if claim != nil {
			_ = claim.Close()
		}
	}()
	err = outbox.withLock(func() error {
		if _, err := outbox.root.Lstat(".slack-sent-" + r.ID); !errors.Is(err, os.ErrNotExist) {
			return err
		}
		if err := outbox.checkBox("outbox"); err != nil {
			return err
		}
		if err := outbox.checkBox("sent"); err != nil && !errors.Is(err, os.ErrNotExist) {
			return err
		}
		archived, archivedErr := readPrivateOutbox(outbox.root, sent, 64*1024)
		if archivedErr != nil && !errors.Is(archivedErr, os.ErrNotExist) {
			return archivedErr
		}
		source, sourceErr := readPrivateOutbox(outbox.root, original, 64*1024)
		if archivedErr == nil {
			if !r.matchesOutbox(archived) || sourceErr == nil && !bytes.Equal(archived, source) ||
				sourceErr != nil && !errors.Is(sourceErr, os.ErrNotExist) {
				return errors.New("conflicting archived Slack report")
			}
			source = archived
		} else if sourceErr != nil || !r.matchesOutbox(source) {
			return errors.New("slack report does not match its outbox projection")
		}
		reportBytes = source
		claimBytes = fmt.Appendf(nil, "%x\n", sha256.Sum256(source))
		prior, err := outbox.root.OpenFile(claimName, os.O_RDONLY|syscall.O_NOFOLLOW|syscall.O_NONBLOCK, 0)
		if err == nil {
			defer func() { _ = prior.Close() }()
			priorBytes, err := readPrivateOutboxFile(outbox.root, claimName, prior, 65)
			if err != nil || !bytes.Equal(priorBytes, claimBytes) {
				return errors.New("conflicting Slack report claim")
			}
			// A previous delivery may have archived the report before releasing its claim.
			if archivedErr == nil && errors.Is(sourceErr, os.ErrNotExist) {
				return outbox.finishSentReport(claimName, prior)
			}
			return nil
		}
		if !errors.Is(err, os.ErrNotExist) {
			return err
		}
		if archivedErr == nil {
			return nil
		}
		claim, err = outbox.root.OpenFile(claimName, os.O_RDWR|os.O_CREATE|os.O_EXCL|syscall.O_NOFOLLOW, 0o600)
		if err != nil {
			return err
		}
		if _, err := claim.Write(claimBytes); err != nil {
			return err
		}
		return errors.Join(claim.Sync(), syncReportBox(outbox.root, "outbox"))
	})
	if err != nil || claim == nil {
		return err
	}

	post := map[string]any{"channel": s.channel, "text": text, "mrkdwn": true, "unfurl_links": false, "unfurl_media": false}
	if r.Fresh {
		thread = ""
	} else {
		post["thread_ts"] = thread
	}
	receipt, postErr := s.call(ctx, "chat.postMessage", s.bot, post)
	rejected := errors.Is(postErr, errSlackRateLimited)
	if postErr != nil && !rejected {
		return postErr
	}
	if !rejected {
		if receipt.Channel != s.channel || !slackTime.MatchString(receipt.TS) ||
			receipt.Message.Thread != nil && *receipt.Message.Thread != thread {
			return errors.New("slack report acknowledgment does not match its destination")
		}
		if receipt.SplitMessageTimestamps != nil || receipt.Warning == "message_truncated" ||
			slices.Contains(receipt.Metadata.Warnings, "message_truncated") {
			return errors.New("slack report acknowledgment indicates incomplete delivery")
		}
	}

	err = outbox.withLock(func() error {
		if err := outbox.checkBox("outbox"); err != nil {
			return err
		}
		if !samePrivateFile(outbox.root, claimName, claim) {
			return errors.New("slack report claim owner changed")
		}
		actualClaim, err := readPrivateOutbox(outbox.root, claimName, 65)
		if err != nil || !bytes.Equal(actualClaim, claimBytes) {
			return errors.New("slack report claim changed")
		}
		actualSource, err := readPrivateOutbox(outbox.root, original, 64*1024)
		if err != nil || !bytes.Equal(actualSource, reportBytes) {
			return errors.New("slack report outbox changed during delivery")
		}
		boxErr := outbox.checkBox("sent")
		if boxErr != nil && !errors.Is(boxErr, os.ErrNotExist) {
			return boxErr
		}
		if boxErr == nil {
			if _, err := outbox.root.Lstat(sent); !errors.Is(err, os.ErrNotExist) {
				return errors.New("slack report archive appeared during delivery")
			}
		}
		if rejected {
			return outbox.releaseClaim(claimName, claim)
		}
		if errors.Is(boxErr, os.ErrNotExist) {
			if err := outbox.root.Mkdir("sent", 0o700); err != nil {
				return err
			}
			if err := syncReportBox(outbox.root, "."); err != nil {
				return err
			}
		}
		if err := outbox.root.Rename(original, sent); err != nil {
			return err
		}
		return outbox.finishSentReport(claimName, claim)
	})
	return errors.Join(postErr, err)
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
