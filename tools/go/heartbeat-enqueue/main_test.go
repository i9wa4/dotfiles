package main

import (
	"bytes"
	"context"
	"fmt"
	"io"
	"os"
	"strconv"
	"testing"
	"time"
)

func TestCollectorOutputLimit(t *testing.T) {
	const limit = 1 << 20
	for _, command := range []string{"backlog-status", "jq"} {
		for _, size := range []int{limit, limit + 1} {
			t.Run(fmt.Sprintf("%s/%d", command, size), func(t *testing.T) {
				captured := false
				h := heartbeat{
					getenv: func(string) string { return "/synthetic-board" },
					run: func(ctx context.Context, timeout time.Duration, argv []string, in io.Reader, stdout, stderr io.Writer) error {
						if stderr != io.Discard {
							t.Fatal("collector stderr was not discarded")
						}
						fixtureSize := 2
						if argv[0] == command {
							captured = true
							fixtureSize = size
						}
						err := runCommand(ctx, timeout, []string{
							os.Args[0], "-test.run=^TestCollectorOutputFixture$", "--",
							"collector-output-fixture", strconv.Itoa(fixtureSize),
						}, in, stdout, stderr)
						if argv[0] == command {
							retained := stdout.(*commandOutput).buffer.Len()
							if size == limit+1 && (retained > limit || err == nil) {
								t.Fatalf("over-limit subprocess retained %d bytes, failed=%t", retained, err != nil)
							}
							if size == limit && (retained != limit || err != nil) {
								t.Fatalf("exact-limit subprocess retained %d bytes, failed=%t", retained, err != nil)
							}
						}
						return err
					},
				}
				result := h.collect(context.Background(), collector{
					Argv: []string{"backlog-status"}, Formatter: "backlog",
				})
				if !captured {
					t.Fatal("target subprocess was not invoked")
				}
				if size > limit {
					if result != unavailable {
						t.Fatal("partial collector output escaped into the result")
					}
				} else {
					want := 2
					if command == "jq" {
						want = limit
					}
					if len(result) != want {
						t.Fatalf("successful result contained %d bytes, want %d", len(result), want)
					}
				}
			})
		}
	}
}

func TestCollectorOutputFixture(t *testing.T) {
	n := len(os.Args)
	if n < 3 || os.Args[n-2] != "collector-output-fixture" {
		return
	}
	size, err := strconv.Atoi(os.Args[n-1])
	if err != nil {
		os.Exit(2)
	}
	if _, err := fmt.Fprintln(os.Stderr, "synthetic collector diagnostic"); err != nil {
		os.Exit(3)
	}
	if _, err := os.Stdout.Write(bytes.Repeat([]byte{'x'}, size)); err != nil {
		os.Exit(4)
	}
	os.Exit(0)
}
