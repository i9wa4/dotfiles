// Inspect an Ubuntu root LV and optionally extend it into free VG space.
package main

import (
	"fmt"
	"log"
	"os"
	"os/exec"
	"strconv"
	"strings"
)

func output(name string, args ...string) string {
	cmd := exec.Command(name, args...)
	cmd.Stderr = os.Stderr
	out, err := cmd.Output()
	if err != nil {
		log.Fatalf("%s %v: %v", name, args, err)
	}
	return strings.TrimSpace(string(out))
}

func run(name string, args ...string) error {
	cmd := exec.Command(name, args...)
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	return cmd.Run()
}

func main() {
	log.SetFlags(0)
	const usage = "Usage: extend-root-lvm [--check|--apply]\nDefault: inspect only. --apply extends the root LV with all free VG extents."
	mode := "--check"
	if len(os.Args) > 2 {
		log.Fatal(usage)
	}
	if len(os.Args) == 2 {
		mode = os.Args[1]
	}
	switch mode {
	case "-h", "--help":
		fmt.Println(usage)
		return
	case "--apply":
		if os.Geteuid() != 0 {
			log.Fatal("Run --apply as root")
		}
		if _, err := exec.LookPath("lvextend"); err != nil {
			log.Fatal(err)
		}
	case "--check":
	default:
		log.Fatal(usage)
	}

	const columns = "NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS"
	for _, args := range [][]string{
		{"lsblk", "-o", columns},
		{"df", "-hT", "/"},
		{"findmnt", "-no", "SOURCE,TARGET,FSTYPE,OPTIONS", "/"},
		{"vgs", "--units", "g"},
		{"lvs", "--units", "g"},
		{"pvs", "--units", "g"},
	} {
		if _, err := exec.LookPath(args[0]); err != nil {
			log.Fatal(err)
		}
		if args[0] == "vgs" && os.Geteuid() != 0 {
			fmt.Println("Run --check as root to inspect the LVM target.")
			return
		}
		if err := run(args[0], args[1:]...); err != nil {
			log.Printf("Warning: %s: %v", args[0], err)
		}
	}

	source := output("findmnt", "-n", "-o", "SOURCE", "/")
	fs := output("findmnt", "-n", "-o", "FSTYPE", "/")
	switch fs {
	case "ext2", "ext3", "ext4", "xfs":
	default:
		log.Fatalf("unsupported root filesystem: %s", fs)
	}
	if !strings.HasPrefix(source, "/dev/") {
		log.Fatalf("unexpected root device: %s", source)
	}
	lv := strings.Fields(output("lvs", "--noheadings", "--readonly", "-o", "vg_name,lv_path", source))
	if len(lv) != 2 || strings.HasPrefix(lv[0], "-") || !strings.HasPrefix(lv[1], "/dev/"+lv[0]+"/") {
		log.Fatalf("expected one root VG/LV for %s", source)
	}
	vg, path := lv[0], lv[1]
	free, err := strconv.ParseUint(output("vgs", "--noheadings", "--readonly", "-o", "vg_free_count", vg), 10, 64)
	if err != nil {
		log.Fatalf("invalid free extent count: %v", err)
	}
	fmt.Printf("Root: %s (%s)\nVolume group: %s\nLogical volume: %s\nFree VG extents: %d\n", source, fs, vg, path, free)
	if free == 0 {
		fmt.Println("No free VG extents found.")
		return
	}
	if mode == "--check" {
		fmt.Println("Review the target before running --apply as root.")
		return
	}
	if err := run("lvextend", "-r", "-l", "+100%FREE", path); err != nil {
		log.Fatal(err)
	}
	if err := run("df", "-hT", "/"); err != nil {
		log.Fatal(err)
	}
	if err := run("lsblk", "-o", columns); err != nil {
		log.Fatal(err)
	}
}
