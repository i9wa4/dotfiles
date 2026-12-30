package heartbeatevidence

import (
	"bytes"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func TestEnqueueUsesLegacyBytesAndOneZeroPositionalExternalCall(t *testing.T) {
	// The prompt ends with two newlines. The legacy wrapper adds two more
	// before System load and preserves the final newline.
	const legacy = "# Fixture ✓\n\n\n\n## System load\n\nTEMP: 45C CPU: 10% RAM: 20% DISK: 30%\n\n## Backlog\n\n{\"status\":null,\"recent_15m\":null}\n"

	sh, err := exec.LookPath("sh")
	if err != nil {
		t.Fatal(err)
	}
	cat, err := exec.LookPath("cat")
	if err != nil {
		t.Fatal(err)
	}

	for _, tc := range []struct {
		name, payload, evidence, reason string
		status                          int
		noCall                          bool
	}{
		{name: "verified evidence remains local", payload: legacy, evidence: `{"version":1,"graph":` + graphFixture + "}", status: 0},
		{name: "absent evidence", payload: legacy, reason: "absent"},
		{name: "malformed evidence", payload: legacy, evidence: `{"version":1,`, reason: "invalid_record"},
		{name: "unsupported evidence", payload: legacy, evidence: `{"version":2}`, reason: "unsupported_version"},
		{name: "binding rejection preserves status", payload: legacy, evidence: `{"version":1}`, status: 23},
		{name: "empty", noCall: true},
		{name: "invalid UTF-8", payload: string([]byte{0xff}), noCall: true},
		{name: "embedded NUL", payload: "before\x00after", noCall: true},
		{name: "too large", payload: strings.Repeat("A", 32769), noCall: true},
		{name: "at limit", payload: strings.Repeat("A", 32768), reason: "absent"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			dir := t.TempDir()
			argsFile := filepath.Join(dir, "args")
			bodyFile := filepath.Join(dir, "body")
			t.Setenv("PATH", dir)
			t.Setenv("FIXTURE_ARGS", argsFile)
			t.Setenv("FIXTURE_BODY", bodyFile)
			t.Setenv("FIXTURE_CAT", cat)

			shim := "#!" + sh + "\nprintf '%s\\n' \"$*\" >> \"$FIXTURE_ARGS\"\n" +
				"test \"$#\" = 1 && test \"$1\" = external || exit 99\n" +
				"\"$FIXTURE_CAT\" > \"$FIXTURE_BODY\"\n"
			script := shim
			if tc.status != 0 {
				script += "printf '%s\\n' 'fixture binding rejected' >&2\nexit 23\n"
			}
			if err := os.WriteFile(filepath.Join(dir, "panepals"), []byte(script), 0o700); err != nil {
				t.Fatal(err)
			}

			var stdout, stderr bytes.Buffer
			got, err := Enqueue(t.Context(), []byte(tc.payload), []byte(tc.evidence), verifiedContext(), &stdout, &stderr)
			if string(got.Legacy) != tc.payload || stdout.Len() != 0 {
				t.Fatalf("legacy or stdout changed: payload bytes=%d, stdout=%q", len(got.Legacy), &stdout)
			}
			if tc.noCall {
				if err == nil {
					t.Fatal("invalid input accepted")
				}
				for _, fixtureFile := range []string{argsFile, bodyFile} {
					if _, err := os.Stat(fixtureFile); !errors.Is(err, os.ErrNotExist) {
						t.Fatalf("invalid input reached PanePals: %s: %v", fixtureFile, err)
					}
				}
				return
			}

			if got.Reason != tc.reason {
				t.Fatalf("local reason=%q, want %q", got.Reason, tc.reason)
			}
			if tc.name == "verified evidence remains local" && (got.Local.Graph == nil || got.Local.Graph.Coverage != "partial") {
				t.Fatal("verified evidence missing from local result")
			}
			if tc.status == 0 {
				if err != nil || stderr.Len() != 0 {
					t.Fatalf("successful intake: err=%v stderr=%q", err, &stderr)
				}
			} else {
				var failure *exec.ExitError
				if !errors.As(err, &failure) || failure.ExitCode() != tc.status || stderr.String() != "fixture binding rejected\n" {
					t.Fatalf("binding rejection: err=%v stderr=%q", err, &stderr)
				}
			}
			if args, err := os.ReadFile(argsFile); err != nil || string(args) != "external\n" {
				t.Fatalf("expected one zero-positional external call: args=%q err=%v", args, err)
			}
			if body, err := os.ReadFile(bodyFile); err != nil || string(body) != tc.payload {
				t.Fatalf("fixture stdin changed: body bytes=%d err=%v", len(body), err)
			}
		})
	}
}
