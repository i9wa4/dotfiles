# Offline review-input example

This example uses a fictional Gmail inbox with two pages and no changes.
Run it from the repository root.

```sh
go -C tools/go run ./review-input --fixture < tools/go/review-input/testdata/paged-idle.json
```

The command reports `coverage: empty`, two page reads, and an empty changes
list. The last safe checkpoint stays at `saved`. The terminal page supplies
`after-idle` as the candidate checkpoint for the same source and collection.
Accept the candidate only after processing the complete result. The command
reads the local fixture from stdin and does not persist checkpoints.
