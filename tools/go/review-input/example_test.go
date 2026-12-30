package main

import (
	"bytes"
	"os"
)

func Example_pagedIdle() {
	input, err := os.ReadFile("testdata/paged-idle.json")
	if err != nil {
		panic(err)
	}

	if err := run([]string{"--fixture"}, bytes.NewReader(input), os.Stdout); err != nil {
		panic(err)
	}

	// Output:
	// {"scope":{"source":"gmail","collection":"fictional-example"},"coverage":"empty","last_safe_checkpoint":{"scope":{"source":"gmail","collection":"fictional-example"},"cursor":"saved"},"candidate_checkpoint":{"scope":{"source":"gmail","collection":"fictional-example"},"cursor":"after-idle"},"changes":[],"page_reads":2}
}
