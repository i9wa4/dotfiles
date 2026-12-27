package main

import (
	"fmt"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
)

const (
	keygen = "/usr/bin/ssh-keygen"
	add    = "/usr/bin/ssh-add"
)

func main() {
	log.SetFlags(0)
	args := os.Args[1:]
	key := filepath.Join(os.Getenv("HOME"), ".ssh", "github.pub")
	check := slices.Equal(args, []string{"--check"})
	if check {
		out, err := exec.Command("git", "config", "--path", "--get", "user.signingkey").Output()
		if err != nil || strings.TrimSuffix(string(out), "\n") != key {
			log.Fatal("Expected user.signingkey to point to ~/.ssh/github.pub. Check Git overrides.")
		}
	}
	// Pass verification and other identities straight through to OpenSSH.
	i := slices.Index(args, "-f")
	if check || (i >= 2 && i+1 < len(args) && args[0] == "-Y" && args[1] == "sign" && args[i+1] == key) {
		fingerprint := ensureIdentity(key, check)
		if check {
			fmt.Println("Signing identity ready:", fingerprint)
			return
		}
	}
	log.Fatal(syscall.Exec(keygen, append([]string{keygen}, args...), os.Environ()))
}

func ensureIdentity(key string, check bool) string {
	info, err := exec.Command(keygen, "-E", "sha256", "-lf", key).Output()
	fields := strings.Fields(string(info))
	if err != nil || len(fields) < 2 {
		log.Fatal("Check that ~/.ssh/github.pub contains the signing public key.")
	}
	fp := fields[1]
	out, available := listIdentities()
	// Codex can start a local MCP server without SSH_AUTH_SOCK even when
	// signing works in the parent shell. Resolve it only for this signer.
	if !available && useLoginAgent() {
		out, available = listIdentities()
	}
	if !available {
		log.Print("SSH agent unavailable. Check SSH_AUTH_SOCK and run git signing-check.")
		os.Exit(2)
	}
	for line := range strings.SplitSeq(string(out), "\n") {
		if cols := strings.Fields(line); len(cols) > 1 && cols[1] == fp {
			return fp
		}
	}
	if check || !loginSocket(os.Getenv("SSH_AUTH_SOCK")) || exec.Command(add, "-q", "--apple-use-keychain", strings.TrimSuffix(key, ".pub")).Run() != nil {
		log.Fatal("Signing key missing. Run /usr/bin/ssh-add --apple-use-keychain ~/.ssh/github locally.")
	}
	return fp
}

func useLoginAgent() bool {
	raw, err := exec.Command("/bin/launchctl", "getenv", "SSH_AUTH_SOCK").Output()
	socket := strings.TrimSuffix(string(raw), "\n")
	if err != nil || !loginSocket(socket) || socket == os.Getenv("SSH_AUTH_SOCK") {
		return false
	}
	return os.Setenv("SSH_AUTH_SOCK", socket) == nil
}

func loginSocket(socket string) bool {
	match, _ := filepath.Match("/var/run/com.apple.launchd.*/Listeners", socket)
	return match
}

func listIdentities() (string, bool) {
	cmd := exec.Command(add, "-l", "-E", "sha256")
	out, err := cmd.Output()
	// Exit 1 includes an empty agent. Keep the caller's choice in that case.
	return string(out), err == nil || (cmd.ProcessState != nil && cmd.ProcessState.ExitCode() == 1)
}
