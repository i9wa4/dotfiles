package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

var errIncomplete = errors.New("incomplete board data")

type statusCounts struct {
	ToDo       int `json:"to_do"`
	InProgress int `json:"in_progress"`
	InReview   int `json:"in_review"`
	Done       int `json:"done"`
	Other      int `json:"other"`
}

type recentCounts struct {
	Updated     int `json:"updated"`
	New         int `json:"new"`
	ReachedDone int `json:"reached_done"`
}

type report struct {
	Status *statusCounts `json:"status"`
	Recent *recentCounts `json:"recent_15m"`
	Teams  *teamReport   `json:"team_activity"`
}

type treeFile struct {
	mode, object string
}

type taskRecord struct {
	status, object string
	archived       bool
	assignment     assignment
}

type taskMetadata struct {
	id, status string
	assignment assignment
}

type board struct {
	root  string
	tasks map[string]taskMetadata
}

func (b board) gitCommand(input []byte, args ...string) *exec.Cmd {
	cmd := exec.Command("git", args...)
	cmd.Dir = b.root
	for _, variable := range os.Environ() {
		if !strings.HasPrefix(variable, "GIT_") {
			cmd.Env = append(cmd.Env, variable)
		}
	}
	cmd.Env = append(cmd.Env, "GIT_OPTIONAL_LOCKS=0", "GIT_NO_LAZY_FETCH=1",
		"GIT_NO_REPLACE_OBJECTS=1", "GIT_CONFIG_NOSYSTEM=1", "GIT_CONFIG_GLOBAL=/dev/null")
	cmd.Stdin = bytes.NewReader(input)
	// Git errors can carry repository, object and file names.
	cmd.Stderr = io.Discard
	return cmd
}

func (b board) git(input []byte, args ...string) ([]byte, error) {
	return b.gitCommand(input, args...).Output()
}

func openBoard(directory string) (board, string, error) {
	absolute, err := filepath.Abs(directory)
	if err != nil {
		return board{}, "", err
	}
	root, err := filepath.EvalSymlinks(absolute)
	if err != nil {
		return board{}, "", err
	}
	b := board{root: root, tasks: make(map[string]taskMetadata)}
	out, err := b.git(nil, "rev-parse", "--show-toplevel")
	if err != nil {
		return board{}, "", err
	}
	top, err := filepath.EvalSymlinks(strings.TrimSuffix(string(out), "\n"))
	if err != nil || top != root {
		return board{}, "", errIncomplete
	}
	out, err = b.git(nil, "rev-parse", "--verify", "HEAD^{commit}")
	if err != nil {
		return board{}, "", err
	}
	return b, strings.TrimSpace(string(out)), nil
}

func regular(file treeFile) bool {
	return file.mode == "100644" || file.mode == "100755"
}

func (b board) tree(revision string) (map[string]treeFile, error) {
	out, err := b.git(nil, "ls-tree", "-r", "-t", "-z", "--full-tree", revision)
	if err != nil {
		return nil, err
	}
	files := make(map[string]treeFile)
	for _, entry := range bytes.Split(out, []byte{0}) {
		if len(entry) == 0 {
			continue
		}
		header, name, ok := bytes.Cut(entry, []byte{'\t'})
		fields := strings.Fields(string(header))
		if !ok || len(fields) != 3 {
			return nil, errIncomplete
		}
		files[string(name)] = treeFile{mode: fields[0], object: fields[2]}
	}
	return files, nil
}

// Plain numeric, special-number and false values are outside the supported
// task status syntax. Quoting makes them ordinary string labels.
var plainNonStatus = regexp.MustCompile(`^(?:false|False|FALSE|\.(?:nan|NaN|NAN)|` +
	`[+-]?(?:0b[01]+|0o[0-7]+|0x[0-9a-fA-F]+|\.(?:inf|Inf|INF)|` +
	`[0-9]+(?:\.[0-9]*)?(?:[eE][+-]?[0-9]+)?)|\.[0-9]+(?:[eE][+-]?[0-9]+)?)$`)

func scalar(line string, status bool) (string, error) {
	line = strings.TrimSpace(line)
	if line == "" {
		return "", errIncomplete
	}
	switch line[0] {
	case '\'':
		for i := 1; i < len(line); i++ {
			if line[i] != '\'' {
				continue
			}
			if i+1 < len(line) && line[i+1] == '\'' {
				i++
				continue
			}
			if !scalarTail(line[i+1:]) {
				return "", errIncomplete
			}
			return strings.ReplaceAll(line[1:i], "''", "'"), nil
		}
		return "", errIncomplete
	case '"':
		quoted, err := strconv.QuotedPrefix(line)
		if err != nil || !scalarTail(line[len(quoted):]) {
			return "", errIncomplete
		}
		return strconv.Unquote(quoted)
	}
	for i := 1; i < len(line); i++ {
		if line[i] == '#' && (line[i-1] == ' ' || line[i-1] == '\t') {
			line = strings.TrimSpace(line[:i])
			break
		}
	}
	switch line {
	case "~", "null", "Null", "NULL":
		return "", errIncomplete
	}
	if strings.ContainsRune("[]{}|>*&!#@%`", rune(line[0])) {
		return "", errIncomplete
	}
	if status && plainNonStatus.MatchString(line) {
		return "", errIncomplete
	}
	return line, nil
}

func scalarTail(tail string) bool {
	if tail == "" {
		return true
	}
	trimmed := strings.TrimSpace(tail)
	return (tail[0] == ' ' || tail[0] == '\t') && (trimmed == "" || strings.HasPrefix(trimmed, "#"))
}

// Only the top-level scalar fields used by Backlog's task serializer and
// directory selection are needed. Reject ambiguous values for those fields.
func fields(data []byte, wanted ...string) (map[string]string, error) {
	values := make(map[string]string)
	for line := range strings.SplitSeq(string(data), "\n") {
		key, raw, ok := strings.Cut(line, ":")
		if !ok {
			continue
		}
		for _, field := range wanted {
			if strings.TrimRight(key, " \t") != field {
				continue
			}
			if _, exists := values[field]; exists {
				return nil, errIncomplete
			}
			// The pinned root resolver retains hash text in directory values.
			// Reject these spellings rather than choose a different directory.
			if (field == "backlog_directory" || field == "backlogDirectory") && strings.Contains(raw, "#") {
				return nil, errIncomplete
			}
			value, err := scalar(raw, field == "status")
			if err != nil || value == "" || strings.ContainsAny(value, "\r\n\x00") {
				return nil, errIncomplete
			}
			values[field] = value
		}
	}
	return values, nil
}

// Resolve the committed subset of the pinned Backlog.md root and folder
// configs. A marker and an actual tree are required to report counts.
func (b board) layout(files map[string]treeFile) (string, string, error) {
	config, rootConfig := files["backlog.config.yml"]
	directory := ""
	prefix := "task"
	readConfig := func(config treeFile) (string, error) {
		if !regular(config) {
			return "", errIncomplete
		}
		data, err := b.git(nil, "cat-file", "blob", config.object)
		if err != nil {
			return "", err
		}
		data = bytes.TrimPrefix(data, []byte("\xef\xbb\xbf"))
		values, err := fields(data, "project_name", "projectName", "backlog_directory", "backlogDirectory", "task_prefix")
		if err != nil {
			return "", err
		}
		project, alias := values["project_name"], values["projectName"]
		if (project == "") == (alias == "") {
			return "", errIncomplete
		}
		custom, alias := values["backlog_directory"], values["backlogDirectory"]
		if custom != "" && alias != "" {
			return "", errIncomplete
		}
		if value, exists := values["task_prefix"]; exists {
			prefix = strings.ToLower(value)
			if strings.Trim(prefix, "abcdefghijklmnopqrstuvwxyz") != "" ||
				prefix == "draft" || prefix == "doc" || prefix == "decision" {
				return "", errIncomplete
			}
		}
		return custom + alias, nil
	}
	if rootConfig {
		var err error
		directory, err = readConfig(config)
		if err != nil {
			return "", "", err
		}
	}
	if directory == "" {
		for _, candidate := range []string{"backlog", ".backlog"} {
			if _, exists := files[candidate]; exists {
				if directory != "" {
					return "", "", errIncomplete
				}
				directory = candidate
			}
		}
	}
	if path.IsAbs(directory) || strings.ContainsAny(directory, "\\:") {
		return "", "", errIncomplete
	}
	directory = path.Clean(directory)
	if directory == "." || directory == ".." || strings.HasPrefix(directory, "../") ||
		files[directory].mode != "040000" {
		return "", "", errIncomplete
	}
	if !rootConfig {
		primary, primaryExists := files[path.Join(directory, "config.yml")]
		alternate, alternateExists := files[path.Join(directory, "config.yaml")]
		if primaryExists == alternateExists {
			return "", "", errIncomplete
		}
		if alternateExists {
			primary = alternate
		}
		custom, err := readConfig(primary)
		if err != nil || custom != "" {
			return "", "", errIncomplete
		}
	}
	return directory, prefix, nil
}

func canonicalTaskID(value, prefix string) (string, error) {
	prefix = strings.ToUpper(prefix)
	numbers, found := strings.CutPrefix(strings.ToUpper(value), prefix+"-")
	if !found {
		return "", errIncomplete
	}
	segments := strings.Split(numbers, ".")
	for i, segment := range segments {
		if segment == "" || strings.Trim(segment, "0123456789") != "" {
			return "", errIncomplete
		}
		segments[i] = strings.TrimLeft(segment, "0")
		if segments[i] == "" {
			segments[i] = "0"
		}
	}
	return prefix + "-" + strings.Join(segments, "."), nil
}

func parseTask(data []byte) (taskMetadata, error) {
	first, rest, ok := bytes.Cut(data, []byte{'\n'})
	if !ok || !bytes.Equal(bytes.TrimSuffix(first, []byte{'\r'}), []byte("---")) {
		return taskMetadata{}, errIncomplete
	}
	offset := 0
	for line := range bytes.SplitSeq(rest, []byte{'\n'}) {
		if bytes.Equal(bytes.TrimSuffix(line, []byte{'\r'}), []byte("---")) {
			values, err := fields(rest[:offset], "id", "status")
			if err != nil || values["id"] == "" || values["status"] == "" {
				return taskMetadata{}, errIncomplete
			}
			return taskMetadata{values["id"], strings.ToLower(values["status"]), taskAssignment(rest[:offset])}, nil
		}
		offset += len(line) + 1
	}
	return taskMetadata{}, errIncomplete
}

func (b board) loadTasks(objects []string) error {
	if len(objects) == 0 {
		return nil
	}
	data, err := b.git([]byte(strings.Join(objects, "\n")+"\n"), "cat-file", "--batch")
	if err != nil {
		return err
	}
	for _, object := range objects {
		header, rest, ok := bytes.Cut(data, []byte{'\n'})
		parts := strings.Fields(string(header))
		if !ok || len(parts) != 3 || parts[0] != object || parts[1] != "blob" {
			return errIncomplete
		}
		size, err := strconv.Atoi(parts[2])
		if err != nil || size < 0 || size >= len(rest) || rest[size] != '\n' {
			return errIncomplete
		}
		task, err := parseTask(rest[:size])
		if err != nil {
			return err
		}
		b.tasks[object] = task
		data = rest[size+1:]
	}
	return nil
}

func (b board) snapshot(revision string) (map[string]taskRecord, error) {
	files, err := b.tree(revision)
	if err != nil {
		return nil, err
	}
	directory, prefix, err := b.layout(files)
	if err != nil {
		return nil, err
	}
	activePath := path.Join(directory, "tasks")
	archivePath := path.Join(directory, "archive/tasks")
	completedPath := path.Join(directory, "completed")
	for _, folder := range []string{activePath, path.Dir(archivePath), archivePath, completedPath} {
		if entry, exists := files[folder]; exists && entry.mode != "040000" {
			return nil, errIncomplete
		}
	}
	selected := make(map[string]treeFile)
	var missing []string
	pending := make(map[string]bool)
	for name, file := range files {
		folder := path.Dir(name)
		if folder != activePath && folder != archivePath && folder != completedPath {
			continue
		}
		if !strings.HasPrefix(path.Base(name), prefix+"-") || !strings.HasSuffix(name, ".md") {
			continue
		}
		if !regular(file) {
			return nil, errIncomplete
		}
		selected[name] = file
		if _, cached := b.tasks[file.object]; !cached && !pending[file.object] {
			pending[file.object] = true
			missing = append(missing, file.object)
		}
	}
	if err := b.loadTasks(missing); err != nil {
		return nil, err
	}
	tasks := make(map[string]taskRecord, len(selected))
	for name, file := range selected {
		task := b.tasks[file.object]
		id, err := canonicalTaskID(task.id, prefix)
		if err != nil {
			return nil, err
		}
		if _, exists := tasks[id]; exists {
			return nil, errIncomplete
		}
		tasks[id] = taskRecord{task.status, file.object, path.Dir(name) != activePath, task.assignment}
	}
	return tasks, nil
}

func countStatus(tasks map[string]taskRecord) *statusCounts {
	counts := &statusCounts{}
	for _, task := range tasks {
		if task.archived {
			continue
		}
		switch task.status {
		case "to do":
			counts.ToDo++
		case "in progress":
			counts.InProgress++
		case "in review":
			counts.InReview++
		case "done":
			counts.Done++
		default:
			counts.Other++
		}
	}
	return counts
}

func (b board) history(head string) ([]string, error) {
	out, err := b.git(nil, "log", "--first-parent", "--no-show-signature", "--format=%H %ct", head)
	if err != nil {
		return nil, err
	}
	return strings.Split(strings.TrimSpace(string(out)), "\n"), nil
}

func historyWindow(history []string, now time.Time, duration time.Duration) ([]string, error) {
	cutoff := now.Add(-duration).Unix()
	last := now.Unix()
	var window []string
	baseline := false
	for _, line := range history {
		commit, timestamp, ok := strings.Cut(line, " ")
		seconds, err := strconv.ParseInt(timestamp, 10, 64)
		if !ok || err != nil {
			return nil, errIncomplete
		}
		if baseline {
			if seconds > cutoff {
				return nil, errIncomplete
			}
			continue
		}
		if seconds > last {
			return nil, errIncomplete
		}
		window = append(window, commit)
		baseline = seconds <= cutoff
		last = seconds
	}
	if !baseline {
		return nil, errIncomplete
	}
	return window, nil
}

type snapshotReader func(string) (map[string]taskRecord, error)

// Both windows share the same first-parent history and the same revision snapshots.
func (b board) cachedSnapshots(head string, current map[string]taskRecord) snapshotReader {
	type result struct {
		tasks map[string]taskRecord
		err   error
	}
	cache := map[string]result{head: {tasks: current}}
	return func(revision string) (map[string]taskRecord, error) {
		entry, known := cache[revision]
		if !known {
			entry.tasks, entry.err = b.snapshot(revision)
			cache[revision] = entry
		}
		return entry.tasks, entry.err
	}
}

func walkChanges(window []string, snapshot snapshotReader, visit func(string, taskRecord, taskRecord, bool)) error {
	if len(window) < 2 {
		return nil
	}
	prior, err := snapshot(window[len(window)-1])
	if err != nil {
		return err
	}
	for index := len(window) - 2; index >= 0; index-- {
		next, err := snapshot(window[index])
		if err != nil {
			return err
		}
		for id := range prior {
			if _, exists := next[id]; !exists {
				return errIncomplete
			}
		}
		for id, task := range next {
			before, existed := prior[id]
			if !existed || task != before {
				visit(id, before, task, existed)
			}
		}
		prior = next
	}
	return nil
}

func becameDone(before, after taskRecord, existed bool) bool {
	return !after.archived && after.status == "done" && (!existed || before.status != "done")
}

func recent(window []string, snapshot snapshotReader) (*recentCounts, attributedChanges, error) {
	updated := make(map[string]bool)
	created := make(map[string]bool)
	reachedDone := make(map[string]bool)
	changes := make(attributedChanges)
	err := walkChanges(window, snapshot, func(id string, before, after taskRecord, existed bool) {
		updated[id] = true
		if !existed {
			created[id] = true
		}
		if becameDone(before, after, existed) {
			reachedDone[id] = true
		}
		changes.record(id, before, after, existed)
	})
	if err != nil {
		return nil, nil, err
	}
	return &recentCounts{len(updated), len(created), len(reachedDone)}, changes, nil
}

func run(args []string, directory string, now time.Time, stdout, stderr io.Writer) int {
	prompt := len(args) == 1 && args[0] == "--prompt"
	if len(args) != 0 && !prompt {
		_, _ = fmt.Fprintln(stderr, "backlog-status: use BACKLOG_CWD and optional --prompt")
		return 2
	}
	if directory == "" {
		_, _ = fmt.Fprintln(stderr, "backlog-status: BACKLOG_CWD must name the board repository root")
		return 2
	}
	b, head, err := openBoard(directory)
	if err != nil {
		_, _ = fmt.Fprintln(stderr, "backlog-status: cannot read the board repository root")
		return 1
	}
	var output report
	if current, err := b.snapshot(head); err == nil {
		output.Status = countStatus(current)
		var short, long attributedChanges
		if history, err := b.history(head); err == nil {
			snapshot := b.cachedSnapshots(head, current)
			if window, err := historyWindow(history, now, 15*time.Minute); err == nil {
				output.Recent, short, _ = recent(window, snapshot)
			}
			if window, err := historyWindow(history, now, 60*time.Minute); err == nil {
				long = make(attributedChanges)
				if err := walkChanges(window, snapshot, long.record); err != nil {
					long = nil
				}
			}
		}
		output.Teams = summarizeTeams(current, short, long)
	}
	if prompt {
		err = writePrompt(stdout, output)
	} else {
		err = json.NewEncoder(stdout).Encode(output)
	}
	if err != nil {
		_, _ = fmt.Fprintln(stderr, "backlog-status: cannot write status")
		return 1
	}
	return 0
}

func main() {
	os.Exit(run(os.Args[1:], os.Getenv("BACKLOG_CWD"), time.Now(), os.Stdout, os.Stderr))
}
