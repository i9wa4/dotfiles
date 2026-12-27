# video-thumbnail

Create a 1280×720 PNG from one video frame with one to three lines of text.
The command prints the output path. It **replaces an existing PNG with the
same name** only after rendering succeeds. For a symlink, the PNG goes beside
the resolved video.

## 1. Examples

From the directory containing the videos, choose a timestamp within each clip.

One line at 15 seconds produces `demo.png`.

```sh
video-thumbnail --path demo.mp4 --time 0:15 --text '["Nix入門"]'
```

Two lines at one minute produce `movie.png`. Each JSON string starts a new line.

```sh
video-thumbnail --path movie.mp4 --time 1:00 --text '["有線イヤホン","への回帰"]'
```

Three lines at 1 hour, 2 minutes and 3 seconds produce `Screen Recording.png`.
Quote paths that contain spaces.

```sh
video-thumbnail --path 'Screen Recording.mov' --time 1:02:03 \
  --text '["tmux","作業環境を","復元する"]'
```

## 2. Inputs

- `--path` accepts MP4, MOV, M4V, MKV and WebM. The frame keeps its aspect
  ratio. Black padding fills any unused space.
- `--time` accepts `MM:SS` or `HH:MM:SS`. Use two digits after each colon.
- `--text` takes a JSON array of one to three nonempty strings. Keep each
  string on one line. If the text does not fit, shorten it or split it.

Home Manager installs the command. Nix fetches FFmpeg, ImageMagick and
UDEV Gothic Bold on demand, so the first run may need network access.
