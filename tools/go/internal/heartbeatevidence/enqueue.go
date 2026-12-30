package heartbeatevidence

import (
	"bytes"
	"context"
	"errors"
	"io"
	"os/exec"
	"unicode/utf8"
)

// MaxReminderBytes is the upper bound of PanePals local intake.
const MaxReminderBytes = 32 * 1024

// Enqueue projects supplied evidence and submits the already rendered legacy
// reminder once. The caller supplies verified context and retains the local
// projection. PanePals verifies the binding and owns durable intake.
func Enqueue(ctx context.Context, legacy, evidence []byte, verified Context, stdout, stderr io.Writer) (Result, error) {
	result := Consume(legacy, evidence, verified)
	if len(result.Legacy) == 0 || len(result.Legacy) > MaxReminderBytes ||
		!utf8.Valid(result.Legacy) || bytes.IndexByte(result.Legacy, 0) >= 0 {
		return result, errors.New("heartbeat reminder must be 1..32768 UTF-8 bytes without NUL")
	}

	cmd := exec.CommandContext(ctx, "panepals", "external")
	cmd.Stdin = bytes.NewReader(result.Legacy)
	cmd.Stdout = stdout
	cmd.Stderr = stderr
	return result, cmd.Run()
}
