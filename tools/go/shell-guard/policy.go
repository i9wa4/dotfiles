package main

import (
	"regexp"
	"slices"
	"strings"
)

var (
	secret     = regexp.MustCompile(`(?i)\b((key|token|secret|credential|password)s?|api_key|secret_key|private_key|access_token)\b|(^|[\s/:=])(\.env(\.[^\s/:]*)?|\.ssh|id_rsa|id_ed25519|\.netrc|\.pgpass|\.npmrc|server\.pem|\.kube/config)([\s/:]|$)|(^|[\s:=])/etc/shadow([\s:]|$)`)
	exampleEnv = regexp.MustCompile(`(^|[/:\s])\.env(rc|\.example)$`)
	searchRisk = regexp.MustCompile(`(?i)key|token|secret|\.env|\.ssh|credential|password|rm |sudo |curl |wget `)
	sortFlags  = strings.Fields(`ignore-leading-blanks dictionary-order ignore-case
general-numeric-sort ignore-nonprinting month-sort human-numeric-sort numeric-sort
random-sort reverse version-sort merge stable unique zero-terminated debug check help version`)
)

const protected = "Sensitive path or unsafe option. Check the exact arguments before requesting review."

func checkArgs(cmd string, args []string, raw string) string {
	switch cmd {
	case "git":
		if !safeGit(args) {
			return protected
		}
	case "grep", "rg", "ripgrep":
		if len(args) == 0 {
			return protected
		}
		if strings.ContainsAny(strings.TrimSpace(raw), "&;|\x60<>\r\n") || strings.Contains(raw, "$(") {
			return protected
		}
		for _, arg := range args {
			if searchRisk.MatchString(exampleEnv.ReplaceAllString(arg, "") + " ") {
				return protected
			}
		}
		fallthrough
	case "cat", "head", "tail", "wc", "cut", "sort", "uniq":
		for _, arg := range args {
			if secret.MatchString(exampleEnv.ReplaceAllString(arg, "")) {
				return protected
			}
		}
		if cmd == "sort" || cmd == "uniq" {
			if strings.ContainsAny(raw, "${*?[~") || !safeFilter(cmd, args) {
				return protected
			}
		}
	}
	return ""
}

// sort can write or launch a program. uniq takes an optional output path.
func safeFilter(cmd string, args []string) bool {
	positional := 0
	for len(args) > 0 {
		arg := args[0]
		args = args[1:]
		if arg == "--" {
			positional += len(args)
			break
		}
		if arg == "-" || !strings.HasPrefix(arg, "-") {
			positional++
			continue
		}
		if name, long := strings.CutPrefix(arg, "--"); long {
			name, _, value := strings.Cut(name, "=")
			if cmd == "sort" {
				for _, unsafe := range []string{"output", "compress-program", "temporary-directory"} {
					if strings.HasPrefix(unsafe, name) {
						return false
					}
				}
				if !value && !slices.Contains(sortFlags, name) {
					return false
				}
			} else if !value && slices.Contains([]string{"skip-fields", "skip-chars", "check-chars"}, name) {
				if len(args) == 0 {
					return false
				}
				args = args[1:]
			}
			continue
		}
		for i := 1; i < len(arg); i++ {
			ch := rune(arg[i])
			if cmd == "sort" && strings.ContainsRune("oT", ch) {
				return false
			}
			if (cmd == "sort" && strings.ContainsRune("ktS", ch)) || (cmd == "uniq" && strings.ContainsRune("fsw", ch)) {
				if i+1 == len(arg) {
					if len(args) == 0 {
						return false
					}
					args = args[1:]
				}
				break
			}
		}
	}
	return cmd != "uniq" || positional <= 1
}

// Resolve global options before comparing the subcommand with the allowlist.
func gitArgs(args []string) []string {
	for len(args) > 0 {
		option, _, joined := strings.Cut(args[0], "=")
		switch option {
		case "--no-pager", "--paginate", "-p", "--no-replace-objects", "--no-optional-locks", "--bare":
			if joined {
				return nil
			}
		case "-C", "--git-dir", "--work-tree", "--namespace":
			if !joined {
				if len(args) < 2 {
					return nil
				}
				args = args[1:]
			}
		default:
			if strings.HasPrefix(option, "-") {
				return nil
			}
			return append([]string{"git"}, args...)
		}
		args = args[1:]
	}
	return nil
}

func safeGit(args []string) bool {
	if len(args) == 0 {
		return false
	}
	sub := args[0]
	args = args[1:]
	if sub == "branch" {
		return len(args) == 0 || slices.Equal(args, []string{"--list"})
	}
	if sub != "diff" && sub != "show" && sub != "log" && sub != "status" {
		return false
	}
	metadata, patch, paths, sensitive := false, false, false, false
	for _, arg := range args {
		if !paths && arg == "--" {
			paths = true
			continue
		}
		if !paths && strings.HasPrefix(arg, "-") {
			opt, _, _ := strings.Cut(arg, "=")
			switch opt {
			case "--output", "--ext-diff", "--textconv", "--exec", "--open-files-in-pager":
				return false
			case "--stat", "--shortstat", "--numstat", "--name-only", "--name-status", "--summary", "--raw":
				metadata = true
			case "-s", "--no-patch":
				metadata = sub == "show"
			case "--quiet":
				metadata = sub == "diff"
			case "-p", "-u", "--patch", "--unified", "--patch-with-stat", "--patch-with-raw":
				patch = true
			default:
				if strings.HasPrefix(arg, "-U") || strings.HasPrefix(arg, "--patch-with-") {
					patch = true
				}
			}
			continue
		}
		if sub == "status" {
			continue
		}
		path := arg
		if magic, ok := strings.CutPrefix(arg, ":("); ok {
			spec, rest, found := strings.Cut(magic, ")")
			if !found || !slices.Contains([]string{"literal", "top,literal", "literal,top"}, spec) {
				return false
			}
			path = rest
		}
		if strings.ContainsAny(path, "*?[]{}") {
			return false
		}
		if secret.MatchString(exampleEnv.ReplaceAllString(path, "")) {
			if sub == "show" && strings.Contains(arg, ":") {
				return false
			}
			sensitive = true
		}
	}
	return !sensitive || !patch && (sub == "log" || metadata)
}
