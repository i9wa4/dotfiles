package main

import (
	"bytes"
	"context"
	_ "embed"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"syscall"
	"time"

	"github.com/i9wa4/dotfiles/tools/go/internal/heartbeatevidence"
)

//go:embed collectors.json
var collectorFile []byte

//go:embed backlog.jq
var backlogFilter string

type collector struct {
	Section   string   `json:"section"`
	Argv      []string `json:"argv"`
	Formatter string   `json:"formatter"`
}

const unavailable = "unavailable"

var loadPattern = regexp.MustCompile(`^TEMP: ?(-|-?[0-9]{1,3})C CPU: ?(-|[0-9]{1,3})% RAM: ?(-|[0-9]{1,3})% DISK: ?(-|[0-9]{1,3})%( BAT:(-|[0-9]{1,3}%))?$`)

type runner func(context.Context, time.Duration, []string, io.Reader, io.Writer, io.Writer) error

func runCommand(ctx context.Context, timeout time.Duration, argv []string, in io.Reader, out, diag io.Writer) error {
	if timeout > 0 {
		var cancel context.CancelFunc
		ctx, cancel = context.WithTimeout(ctx, timeout)
		defer cancel()
	}
	cmd := exec.CommandContext(ctx, argv[0], argv[1:]...)
	if timeout > 0 {
		cmd.WaitDelay = time.Second
	}
	cmd.Stdin, cmd.Stdout, cmd.Stderr = in, out, diag
	err := cmd.Run()
	if ctx.Err() != nil {
		return ctx.Err()
	}
	return err
}

type heartbeat struct {
	getenv func(string) string
	run    runner
}

func (h heartbeat) xdg(key, fallback string) string {
	if value := h.getenv(key); value != "" {
		return value
	}
	return filepath.Join(h.getenv("HOME"), fallback)
}

func main() {
	h := heartbeat{getenv: os.Getenv, run: runCommand}
	os.Exit(h.enqueue(context.Background(), os.Stdout, os.Stderr))
}

func (h heartbeat) enqueue(ctx context.Context, out, diag io.Writer) int {
	promptPath := filepath.Join(h.xdg("XDG_CONFIG_HOME", ".config"), "panepals", "heartbeat.md")
	prompt, err := os.ReadFile(promptPath)
	if err != nil || len(bytes.TrimSpace(prompt)) == 0 {
		return diagnosticExit(diag, 1, "heartbeat-enqueue: prompt unavailable")
	}
	var collectors []collector
	if err := json.Unmarshal(collectorFile, &collectors); err != nil {
		return diagnosticExit(diag, 1, "heartbeat-enqueue: embedded collectors unavailable")
	}

	var body bytes.Buffer
	fmt.Fprintf(&body, "%s\n", prompt)
	for _, item := range collectors {
		value := h.collect(ctx, item)
		fmt.Fprintf(&body, "\n## %s\n\n%s\n", item.Section, value)
	}
	_, err = heartbeatevidence.Enqueue(ctx, body.Bytes(), nil, heartbeatevidence.Context{}, out, diag)
	if err == nil {
		return 0
	}
	var failed *exec.ExitError
	if errors.As(err, &failed) {
		if status, ok := failed.Sys().(syscall.WaitStatus); ok && status.Signaled() {
			return 128 + int(status.Signal())
		}
		return failed.ExitCode()
	}
	message := fmt.Sprintf("heartbeat-enqueue: enqueue: %v", err)
	if errors.Is(err, exec.ErrNotFound) {
		return diagnosticExit(diag, 127, message)
	}
	if errors.Is(err, os.ErrPermission) {
		return diagnosticExit(diag, 126, message)
	}
	return diagnosticExit(diag, 1, message)
}

func diagnosticExit(diag io.Writer, status int, message string) int {
	if _, err := fmt.Fprintln(diag, message); err != nil {
		return 1
	}
	return status
}

func (h heartbeat) collect(ctx context.Context, item collector) string {
	if len(item.Argv) == 0 {
		return unavailable
	}
	if item.Formatter == "backlog" && !filepath.IsAbs(h.getenv("BACKLOG_CWD")) {
		return unavailable
	}

	result, err := h.output(ctx, 5*time.Second, item.Argv)
	if err != nil {
		return unavailable
	}
	switch item.Formatter {
	case "system-load":
		value := strings.TrimRight(string(result), "\n")
		if loadPattern.MatchString(value) {
			return value
		}
	case "backlog":
		var summary commandOutput
		err := h.run(ctx, 5*time.Second, []string{"jq", "-cse", backlogFilter}, bytes.NewReader(result), &summary, io.Discard)
		if err == nil {
			return strings.TrimRight(summary.buffer.String(), "\n")
		}
	}
	return unavailable
}

type commandOutput struct {
	buffer bytes.Buffer
}

func (out *commandOutput) Write(p []byte) (int, error) {
	if out.buffer.Len()+len(p) > 1<<20 {
		return 0, errors.New("collector output exceeds limit")
	}
	return out.buffer.Write(p)
}

func (h heartbeat) output(ctx context.Context, timeout time.Duration, argv []string) ([]byte, error) {
	var out commandOutput
	err := h.run(ctx, timeout, argv, nil, &out, io.Discard)
	return out.buffer.Bytes(), err
}
