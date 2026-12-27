package main

import (
	"context"
	"errors"
	"fmt"
	"log"
	"os"
	"os/exec"
	"os/signal"
	"slices"
	"strings"
	"syscall"
)

func main() {
	log.SetFlags(0)
	if len(os.Args) < 3 {
		log.Fatal("usage: macskk-maintenance pin-existing BREW | maintain BREW DICTIONARIES")
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM, syscall.SIGHUP)
	defer stop()
	if err := run(ctx, os.Args[1:]); err != nil {
		log.Fatal(err)
	}
}

func run(ctx context.Context, args []string) (err error) {
	brew := func(ctx context.Context, action string) *exec.Cmd {
		cmd := exec.CommandContext(ctx, args[1], action, "--cask", "macskk")
		cmd.Env = append(os.Environ(), "HOMEBREW_NO_AUTO_UPDATE=1")
		cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
		return cmd
	}
	if args[0] == "pin-existing" && len(args) == 2 {
		// A failed query must stop activation, but a fresh install needs no pin.
		list := brew(ctx, "list")
		list.Args = list.Args[:3]
		list.Stdout = nil
		out, err := list.Output()
		if err != nil {
			return err
		}
		if !slices.Contains(strings.Fields(string(out)), "macskk") {
			return nil
		}
		return brew(ctx, "pin").Run()
	}
	if args[0] != "maintain" || len(args) != 3 {
		return errors.New("expected maintain BREW DICTIONARIES")
	}
	if err := brew(ctx, "pin").Run(); err != nil {
		return err
	}
	// Even after an interrupt the final pin must run to completion.
	defer func() {
		if pinErr := brew(context.Background(), "pin").Run(); pinErr != nil {
			err = errors.Join(err, fmt.Errorf("restore macSKK pin before the next switch: %w", pinErr))
		}
	}()
	for _, action := range []string{"unpin", "upgrade"} {
		if err := brew(ctx, action).Run(); err != nil {
			return err
		}
	}
	fmt.Println("If macSKK was upgraded, restart your Mac manually before using the updated input method.")
	cmd := exec.CommandContext(ctx, args[2])
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	if err := cmd.Run(); err != nil {
		return err
	}
	fmt.Println("On first setup, drag the prepared dictionaries into macSKK dictionary settings to register them.")
	return nil
}
