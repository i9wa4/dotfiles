// Command godaemon supervises foreground commands without invoking a shell.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"os"
	"os/exec"
	"os/signal"
	"slices"
	"sync"
	"syscall"
	"time"
)

type options struct {
	every       time.Duration
	watch, task []string
}

func parse(args []string) (options, error) {
	var o options
	fs := flag.NewFlagSet("godaemon", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	fs.DurationVar(&o.every, "every", 5*time.Second, "interval between runs")
	i := slices.Index(args, "--")
	if i < 0 {
		return o, errors.New("separate the command with --")
	}
	flags := args[:i]
	if j := slices.Index(flags, "--watch"); j >= 0 {
		o.watch = flags[j+1:]
		if len(o.watch) == 0 || o.watch[0] == "" {
			return o, errors.New("missing watcher")
		}
		flags = flags[:j]
	}
	if err := fs.Parse(flags); err != nil {
		return o, err
	}
	if fs.NArg() != 0 || o.every < time.Second {
		return o, errors.New("expected --every with a duration of at least 1s")
	}
	o.task = args[i+1:]
	if len(o.task) == 0 || o.task[0] == "" {
		return o, errors.New("usage: godaemon [--every 5s] [--watch COMMAND...] -- COMMAND...")
	}
	return o, nil
}

func supervise(ctx context.Context, delay time.Duration, argv []string) {
	for ctx.Err() == nil {
		cmd := exec.CommandContext(ctx, argv[0], argv[1:]...)
		cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
		cmd.Cancel = func() error { return cmd.Process.Signal(syscall.SIGTERM) }
		cmd.WaitDelay = 3 * time.Second
		err := cmd.Run()
		if ctx.Err() != nil {
			return
		}
		if err != nil {
			log.Printf("%s failed (%v), retry in %s", argv[0], err, delay)
		} else {
			log.Printf("%s completed, next run in %s", argv[0], delay)
		}
		select {
		case <-ctx.Done():
			return
		case <-time.After(delay):
		}
	}
}

func main() {
	o, err := parse(os.Args[1:])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(2)
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	var wg sync.WaitGroup
	if len(o.watch) > 0 {
		wg.Go(func() { supervise(ctx, o.every, o.watch) })
	}
	supervise(ctx, o.every, o.task)
	wg.Wait()
}
