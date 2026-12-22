// PingPals queues Slack permalinks for one workspace per state directory.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"syscall"
	"time"

	"github.com/slack-go/slack"
	"github.com/slack-go/slack/slackevents"
	"github.com/slack-go/slack/socketmode"
)

func main() {
	if len(os.Args) != 2 || !slices.Contains([]string{"listen", "pop", "sync", "enqueue"}, os.Args[1]) {
		fmt.Fprintln(os.Stderr, "usage: pingpals-slack (listen|pop|sync|enqueue)")
		os.Exit(2)
	}
	root := os.Getenv("XDG_STATE_HOME")
	if !filepath.IsAbs(root) {
		home, err := os.UserHomeDir()
		if err != nil {
			log.Fatal(err)
		}
		root = filepath.Join(home, ".local/state")
	}
	dir := filepath.Join(root, "pingpals/slack")
	if err := os.MkdirAll(dir, 0o700); err != nil {
		log.Fatal(err)
	}
	if os.Args[1] == "pop" {
		if err := pop(dir, os.Stdout); err != nil {
			log.Fatal(err)
		}
		return
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	bridge, err := newBridge(ctx)
	if err == nil {
		if os.Args[1] == "listen" {
			err = listen(ctx, dir, bridge)
		} else if os.Args[1] == "enqueue" {
			err = bridge.enqueueLocal(dir, os.Stdin)
		} else {
			err = bridge.sync(ctx, dir)
		}
	}
	if err != nil && ctx.Err() == nil {
		log.Fatal(err)
	}
}

var filename = regexp.MustCompile(`^[A-Z0-9]+-[0-9]+\.[0-9]+$`)

func pop(dir string, out io.Writer) (resultErr error) {
	d, err := os.Open(dir)
	if err != nil {
		return err
	}
	defer func() { resultErr = errors.Join(resultErr, d.Close()) }()
	if err := syscall.Flock(int(d.Fd()), syscall.LOCK_EX); err != nil {
		return err
	}
	entries, err := os.ReadDir(dir)
	if err != nil {
		return err
	}
	for _, e := range entries {
		if !e.Type().IsRegular() || !filename.MatchString(e.Name()) {
			continue
		}
		path := filepath.Join(dir, e.Name())
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		if n, err := out.Write(data); err != nil {
			return err
		} else if n != len(data) {
			return io.ErrShortWrite
		}
		if err := os.Remove(path); err != nil {
			return err
		}
	}
	return nil
}

func save(dir, name, link string) error {
	if !filename.MatchString(name) || !strings.HasPrefix(link, "https://") || strings.ContainsAny(link, "\r\n") {
		return errors.New("invalid Slack permalink or message ID")
	}
	return enqueue(dir, name, []byte(link+"\n"))
}

func enqueue(dir, name string, body []byte) (resultErr error) {
	f, err := os.CreateTemp(dir, ".pending-")
	if err != nil {
		return err
	}
	defer func() { resultErr = errors.Join(resultErr, os.Remove(f.Name())) }()
	_, err = f.Write(body)
	if err == nil {
		err = f.Sync()
	}
	if closeErr := f.Close(); err != nil {
		return err
	} else if closeErr != nil {
		return closeErr
	}
	// Publish only complete files. Repeated deliveries share a queue entry.
	if err := os.Link(f.Name(), filepath.Join(dir, name)); !errors.Is(err, os.ErrExist) {
		return err
	}
	return nil
}

var code = regexp.MustCompile("(?s)```.*?```|`[^`]*`")

func matches(m *slackevents.MessageEvent, user string, targets []string) bool {
	if m.Message == nil || m.Message.User == user {
		return false
	}
	switch m.SubType {
	case "message_changed", "thread_broadcast", "", "file_share", "bot_message", "me_message":
	default:
		return false
	}
	if m.IsIM() || m.IsMpIM() {
		return true
	}
	text := code.ReplaceAllString(m.Message.Text, "")
	for _, target := range targets {
		if strings.Contains(text, target+">") || strings.Contains(text, target+"|") {
			return true
		}
	}
	return false
}

func listen(ctx context.Context, dir string, s slackBridge) (resultErr error) {
	app, user := os.Getenv("SLACK_APP_TOKEN"), os.Getenv("SLACK_USER_TOKEN")
	if app == "" || user == "" {
		return errors.New("set SLACK_APP_TOKEN and SLACK_USER_TOKEN")
	}
	quiet := log.New(io.Discard, "", 0)
	api := slack.New(user, slack.OptionAppLevelToken(app), slack.OptionLog(quiet), slack.OptionHTTPClient(&http.Client{Timeout: 15 * time.Second}))
	auth, err := api.AuthTest()
	if err != nil || auth.BotID != "" || auth.TeamID != s.team {
		return errors.New("auth.test failed: check Slack user token")
	}
	groups, err := api.GetUserGroups(slack.GetUserGroupsOptionIncludeUsers(true))
	if err != nil {
		return errors.New("usergroups.list failed: check usergroups:read")
	}
	targets := []string{"<@" + auth.UserID}
	for _, g := range groups {
		if slices.Contains(g.Users, auth.UserID) {
			targets = append(targets, "<!subteam^"+g.ID)
		}
	}
	queue, err := s.pending(dir)
	if err != nil {
		return err
	}
	lock, err := os.OpenFile(filepath.Join(dir, ".listen.lock"), os.O_RDWR|os.O_CREATE|syscall.O_NOFOLLOW, 0o600)
	if err != nil {
		return err
	}
	defer func() { resultErr = errors.Join(resultErr, lock.Close()) }()
	if err = syscall.Flock(int(lock.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		return errors.New("a Slack listener is already active")
	}
	socket := socketmode.New(api, socketmode.OptionLog(quiet))
	// Keep slow permalink requests off the Socket Mode acknowledgement path.
	pending := make(chan slack.PermalinkParameters, 128)
	go func() {
		for p := range pending {
			link, err := api.GetPermalink(&p)
			if err != nil {
				log.Print("chat.getPermalink failed; URL not queued")
				continue
			}
			if err := save(dir, p.Channel+"-"+p.Ts, link); err != nil {
				log.Printf("queue failed: %v", err)
			}
		}
	}()
	go func() {
		for event := range socket.Events {
			if event.Type != socketmode.EventTypeEventsAPI {
				log.Print(event.Type)
				continue
			}
			if event.Request == nil {
				continue
			}
			var env slackEnvelope
			env.Type = "events_api"
			if err := json.Unmarshal(event.Request.Payload, &env.Payload); err != nil {
				log.Print("invalid Slack payload")
				continue
			}
			if err := s.receive(queue, env); err != nil {
				log.Printf("cannot queue incoming message: %v", err)
				continue
			}
			if err := socket.Ack(*event.Request); err != nil {
				log.Print("Slack acknowledgement failed")
			}
			data, ok := event.Data.(slackevents.EventsAPIEvent)
			if !ok {
				continue
			}
			if data.Type == slackevents.AppRateLimited {
				log.Print("Slack rate limit: delivery gap")
				continue
			}
			m, ok := data.InnerEvent.Data.(*slackevents.MessageEvent)
			if ok && data.TeamID == auth.TeamID && matches(m, auth.UserID, targets) {
				pending <- slack.PermalinkParameters{Channel: m.Channel, Ts: m.Message.Timestamp}
			}
		}
	}()
	log.Printf("listening for personal notifications and channel %s", s.channel)
	_ = socket.RunContext(ctx)
	if ctx.Err() != nil {
		return nil
	}
	return errors.New("socket stopped; check Slack app token and connection")
}
