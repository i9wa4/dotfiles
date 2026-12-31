---
interval: 15m
commands:
  - system-load
  - backlog-status
---

# HEARTBEAT

Report the available TEMP, CPU, RAM, DISK and BAT fields from the appended
system-load sample. Mark missing readings as unknown. The 1-, 5- and
15-minute load averages from `uptime` answer a different question.

Use the appended Backlog counts for current status and the trailing
15-minute window. Mark an unavailable or null section as unknown. Use
authorized local evidence for your current task and any explicitly
requested task IDs. Use committed summary fields and stable task IDs
across renames and archives. Exclude dirty changes. If the baseline is
missing, snapshots are unrelated, IDs are duplicated, or an ID disappears
without an archive match, report the gap. Keep private task prose and
diffs local.

Tie progress to the task ID and available evidence, such as an exact revision,
a check result or an explicit owner decision. A Done status alone does not
establish acceptance. Report the next authorized action or the decision
needed from the owner. Use the existing report route for this request.

For approved acquisition, use the `incremental-review-input` skill. Run its
offline example only when the request supplies a fictional fixture.
