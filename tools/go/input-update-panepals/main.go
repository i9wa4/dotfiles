package main

import (
	"encoding/json"
	"log"
	"os"
	"os/exec"
	"regexp"
	"time"

	"github.com/i9wa4/dotfiles/tools/go/internal/atomicfile"
)

func main() {
	log.SetFlags(0)
	log.SetPrefix("input-update-panepals: ")
	path := os.Getenv("PANEPALS_FLAKE_FILE")
	if path == "" {
		path = "flake.nix"
	}
	data, err := os.ReadFile(path)
	if err != nil {
		log.Fatal(err)
	}
	matches := regexp.MustCompile(`(?m)^[ \t]*url = "github:i9wa4/tmux-panepals/([^"\n]+)";$`).FindAllSubmatchIndex(data, -1)
	if len(matches) != 1 {
		log.Fatalf("expected one PanePals input URL in %s, found %d", path, len(matches))
	}
	start, end := matches[0][2], matches[0][3]
	current := string(data[start:end])
	if regexp.MustCompile(`^[0-9a-f]{40}$`).MatchString(current) {
		log.Print("exact candidate commit pinned; keeping it")
		return
	}

	gh := os.Getenv("PANEPALS_GH")
	if gh == "" {
		gh = "gh"
	}
	cmd := exec.Command(gh, "release", "list", "--repo", "i9wa4/tmux-panepals", "--limit", "100", "--json", "tagName,isDraft,isPrerelease,publishedAt")
	cmd.Stderr = os.Stderr
	out, err := cmd.Output()
	if err != nil {
		log.Fatal(err)
	}
	type release struct {
		TagName      string
		IsDraft      bool
		IsPrerelease bool
		PublishedAt  time.Time
	}
	var releases []release
	if err := json.Unmarshal(out, &releases); err != nil {
		log.Fatal(err)
	}
	stable := regexp.MustCompile(`^v\d+\.\d+\.\d+$`)
	var latest release
	for _, r := range releases {
		if !r.IsDraft && !r.IsPrerelease && stable.MatchString(r.TagName) && r.PublishedAt.After(latest.PublishedAt) {
			latest = r
		}
	}
	if latest.TagName == "" {
		log.Fatal("no published stable release found")
	}
	if latest.TagName == current {
		log.Printf("already at %s", current)
		return
	}
	info, err := os.Stat(path)
	if err != nil {
		log.Fatal(err)
	}
	updated := string(data[:start]) + latest.TagName + string(data[end:])
	if err := atomicfile.Write(path, []byte(updated), info.Mode().Perm()); err != nil {
		log.Fatal(err)
	}
	log.Printf("updated from %s to %s", current, latest.TagName)
}
