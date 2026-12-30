package main

import (
	"os"
)

func Example_pagedIdle() {
	input, err := os.Open("testdata/paged-idle.json")
	if err != nil {
		panic(err)
	}
	defer input.Close()

	if err := run([]string{"--fixture"}, input, os.Stdout); err != nil {
		panic(err)
	}

	// Output:
	// {"scope":{"source":"gmail","collection":"fictional-example"},"coverage":"empty","last_safe_checkpoint":{"scope":{"source":"gmail","collection":"fictional-example"},"cursor":"saved"},"candidate_checkpoint":{"scope":{"source":"gmail","collection":"fictional-example"},"cursor":"after-idle"},"changes":[],"page_reads":2}
}
