package main

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestArgs(t *testing.T) {
	for _, a := range []string{"--", "--every 0s -- true", "--watch -- true", "echo test"} {
		if _, err := parse(strings.Fields(a)); err == nil {
			t.Fatal(a)
		}
	}
	o, err := parse(strings.Fields("--every 30m --watch pingpals listen slack -- panepals heartbeat --from owner --to coordinator"))
	if err != nil || o.every != 30*time.Minute || len(o.watch) != 3 || len(o.task) != 6 {
		t.Fatal(o, err)
	}
}

func TestRetriesAndStops(t *testing.T) {
	path := filepath.Join(t.TempDir(), "runs")
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	done := make(chan struct{})
	go func() {
		defer close(done)
		supervise(ctx, time.Millisecond, []string{"sh", "-c", `echo run >> "$1"; exit 1`, "sh", path})
	}()
	for ctx.Err() == nil {
		b, _ := os.ReadFile(path)
		if strings.Count(string(b), "run") >= 2 {
			cancel()
			<-done
			return
		}
		time.Sleep(5 * time.Millisecond)
	}
	t.Fatal("failed command was not retried")
}
