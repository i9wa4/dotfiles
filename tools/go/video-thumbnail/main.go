package main

import (
	"bytes"
	"encoding/json"
	"flag"
	"fmt"
	"image"
	"image/draw"
	"image/png"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"github.com/i9wa4/dotfiles/tools/go/internal/atomicfile"
)

const (
	width  = 1280
	height = 720
	margin = 80
	gap    = 18
)

func main() {
	path := flag.String("path", "", "source video")
	stamp := flag.String("time", "", "MM:SS or HH:MM:SS")
	text := flag.String("text", "", "JSON array of one to three lines")
	flag.Parse()
	log.SetFlags(0)
	log.SetPrefix("video-thumbnail: ")
	if flag.NArg() != 0 {
		log.Fatal("unexpected positional arguments")
	}
	if err := run(*path, *stamp, *text); err != nil {
		log.Fatal(err)
	}
}

func run(path, stamp, text string) error {
	if strings.HasPrefix(path, "~/") {
		path = filepath.Join(os.Getenv("HOME"), path[2:])
	}
	video, err := filepath.Abs(path)
	if err != nil {
		return err
	}
	video, err = filepath.EvalSymlinks(video)
	if err != nil {
		return err
	}
	info, err := os.Stat(video)
	if err != nil {
		return err
	}
	ext := filepath.Ext(video)
	if !info.Mode().IsRegular() || !regexp.MustCompile(`(?i)^\.(mp4|mov|m4v|mkv|webm)$`).MatchString(ext) {
		return fmt.Errorf("expected an MP4, MOV, M4V, MKV or WebM file")
	}
	if !regexp.MustCompile(`^\d+:[0-5]\d(:[0-5]\d)?$`).MatchString(stamp) {
		return fmt.Errorf("expected MM:SS or HH:MM:SS")
	}
	var lines []string
	if json.Unmarshal([]byte(text), &lines) != nil || len(lines) < 1 || len(lines) > 3 {
		return fmt.Errorf("--text must be a JSON array of one to three strings")
	}
	for _, line := range lines {
		if strings.TrimSpace(line) == "" || strings.ContainsAny(line, "\r\n\x00") {
			return fmt.Errorf("expected nonempty single lines")
		}
	}

	// Resolve media tools only when needed, outside the shared Go tools closure.
	build := exec.Command("nix", "build", "--no-link", "--print-out-paths", "nixpkgs#ffmpeg", "nixpkgs#imagemagick", "nixpkgs#udev-gothic")
	build.Stderr = os.Stderr
	paths, err := build.Output()
	if err != nil {
		return err
	}
	roots := strings.Fields(string(paths))
	find := func(rel string) string {
		for _, root := range roots {
			p := filepath.Join(root, rel)
			if _, err := os.Stat(p); err == nil {
				return p
			}
		}
		return ""
	}
	ffmpeg, magick, font := find("bin/ffmpeg"), find("bin/magick"), find("share/fonts/truetype/UDEVGothic-Bold.ttf")
	if ffmpeg == "" || magick == "" || font == "" {
		return fmt.Errorf("missing FFmpeg, ImageMagick or UDEV Gothic Bold")
	}
	frame, err := render(ffmpeg, "-nostdin", "-v", "error", "-ss", stamp, "-i", video, "-frames:v", "1", "-vf", "scale=1280:720:force_original_aspect_ratio=decrease:flags=lanczos,pad=1280:720:(ow-iw)/2:(oh-ih)/2:black,setsar=1", "-c:v", "png", "-f", "image2pipe", "-")
	if err != nil {
		return fmt.Errorf("cannot extract frame at %s: %w", stamp, err)
	}
	canvas := image.NewRGBA(image.Rect(0, 0, width, height))
	draw.Draw(canvas, canvas.Bounds(), frame, image.Point{}, draw.Src)
	if err := overlay(canvas, lines, magick, font); err != nil {
		return err
	}
	var buf bytes.Buffer
	if err := png.Encode(&buf, canvas); err != nil {
		return err
	}
	output := strings.TrimSuffix(video, ext) + ".png"
	if err := atomicfile.Write(output, buf.Bytes(), 0o600); err != nil {
		return err
	}
	fmt.Println(output)
	return nil
}

func render(program string, args ...string) (image.Image, error) {
	cmd := exec.Command(program, args...)
	cmd.Stderr = os.Stderr
	data, err := cmd.Output()
	if err != nil {
		return nil, err
	}
	return png.Decode(bytes.NewReader(data))
}

func overlay(canvas draw.Image, lines []string, magick, font string) error {
	// Keep label text literal, including percent escapes and leading @.
	escape := strings.NewReplacer(`\`, `\\`, "%", "%%")
	var best []image.Image
	var blockHeight int
	for lo, hi := 90, 300; lo <= hi; {
		size := (lo + hi) / 4 * 2
		total := (len(lines) - 1) * gap
		var labels []image.Image
		for _, line := range lines {
			label, err := render(magick, "-background", "none", "-font", font, "-pointsize", strconv.Itoa(size), "-fill", "white", "label: "+escape.Replace(line),
				"-trim", "+repage", "-bordercolor", "none", "-border", "7",
				"(", "+clone", "-channel", "A", "-morphology", "Dilate", "Disk:7", "+channel", "-fill", "black", "-colorize", "100", ")",
				"+swap", "-compose", "over", "-composite", "png:-")
			if err != nil {
				return err
			}
			total += label.Bounds().Dy()
			if label.Bounds().Dx() > width-2*margin || total > height-2*margin {
				break
			}
			labels = append(labels, label)
		}
		if len(labels) == len(lines) {
			best, blockHeight = labels, total
			lo = size + 2
		} else {
			hi = size - 2
		}
	}
	if best == nil {
		return fmt.Errorf("text does not fit at 90 px")
	}
	y := (height - blockHeight) / 2
	for _, label := range best {
		bounds := label.Bounds()
		draw.Draw(canvas, bounds.Add(image.Pt((width-bounds.Dx())/2, y)), label, image.Point{}, draw.Over)
		y += bounds.Dy() + gap
	}
	return nil
}
