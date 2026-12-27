// Command macskk-dictionaries installs missing dictionaries without replacing user files.
package main

import (
	"context"
	"errors"
	"fmt"
	"log"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"syscall"
)

func main() {
	home, err := os.UserHomeDir()
	if err != nil {
		log.Fatal(err)
	}
	dir := filepath.Join(home, "Library/Containers/net.mtgto.inputmethod.macSKK/Data/Documents/Dictionaries")
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM, syscall.SIGHUP)
	defer stop()
	if err := install(dir, func(repo, dest string) error {
		cmd := exec.CommandContext(ctx, "git", "clone", "--depth", "1", "https://github.com/"+repo, dest)
		cmd.Env = append(os.Environ(), "GIT_CONFIG_GLOBAL=/dev/null", "GIT_CONFIG_NOSYSTEM=1")
		cmd.Stderr = os.Stderr
		return cmd.Run()
	}); err != nil {
		log.Fatal(err)
	}
	fmt.Println("macSKK dictionary setup completed; existing files were left untouched.")
}

func install(dir string, clone func(string, string) error) (err error) {
	if err = os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	for _, group := range []struct {
		repo  string
		names []string
	}{
		{"skk-dev/dict", []string{"SKK-JISYO.L", "SKK-JISYO.jinmei", "SKK-JISYO.assoc"}},
		{"uasi/skk-emoji-jisyo", []string{"SKK-JISYO.emoji.utf8"}},
	} {
		var tmp string
		for _, name := range group.names {
			target := filepath.Join(dir, name)
			if _, e := os.Lstat(target); e == nil {
				continue
			} else if !errors.Is(e, os.ErrNotExist) {
				return e
			}
			if tmp == "" {
				// Clone on the destination filesystem so link publishes a complete file atomically.
				tmp, err = os.MkdirTemp(dir, ".macskk-dict-*")
				if err != nil {
					return err
				}
				defer func() { err = errors.Join(err, os.RemoveAll(tmp)) }()
				if err = clone(group.repo, tmp); err != nil {
					return err
				}
			}
			source := filepath.Join(tmp, name)
			info, e := os.Lstat(source)
			if e != nil {
				return e
			}
			if !info.Mode().IsRegular() || info.Size() == 0 {
				return fmt.Errorf("invalid dictionary: %s", name)
			}
			if e = os.Chmod(source, 0o600); e != nil {
				return e
			}
			if e = os.Link(source, target); e != nil && !errors.Is(e, os.ErrExist) {
				return e
			}
		}
	}
	return nil
}
