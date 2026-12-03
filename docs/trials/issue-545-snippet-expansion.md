# Issue #545: keep visible snippet expansion

This small trial removes the one-use `__snippet_find_index` function and its
`REPLY` handoff. The lookup now lives in `__snippet_expand`, which already owns
the replacement. All snippet entries, dependencies, ZLE bindings, and command
bodies remain. The source shrinks by 13 lines; no convenience or dependency is
intentionally removed. A shell alias cannot reproduce the visible expansion
before execution, so this trial retains the ZLE widgets and fzf picker.

## 1. Inventory and keystrokes

The keystrokes and resulting text below are the same before and after this
trial. Space shows the expansion in the editor with a trailing space; Enter
expands then accepts the line. Ctrl-X Ctrl-I opens the fzf picker and appends
the selected body to the current buffer. Its cancellation leaves the buffer
alone. The `ll` body differs by platform: GNU `ls` uses `--time-style` and
macOS `/bin/ls` uses `-D`.

| Entry and context             | Keystrokes                           | Text inserted before execution                                            |
| ----------------------------- | ------------------------------------ | ------------------------------------------------------------------------- |
| `ll`, any context             | `ll` + Space/Enter or picker         | Long `ls -aFlv` command with platform-specific date/color options         |
| `p`, after `aws` and a space  | `aws p` + Space/Enter or picker      | `--profile $(aws configure list-profiles \| fzf)` after `aws` and a space |
| `la`, after `git` and a space | `git la` + Space/Enter or picker     | Git graph log with name status and `--all`                                |
| `lo`, after `git` and a space | `git lo` + Space/Enter or picker     | Git graph log with name status, current history only                      |
| `gup`, any context            | `gup` + Space/Enter or picker        | `ghq list \| ghq get --update --parallel && ghq-repo-status`              |
| `caffeinate`, any context     | `caffeinate` + Space/Enter or picker | `sudo pmset disablesleep`                                                 |
| `vd`, any context             | `vd` + Space/Enter or picker         | `vde-layout dev`                                                          |
| `vm`, any context             | `vm` + Space/Enter or picker         | `vde-layout main`                                                         |
| `vp`, any context             | `vp` + Space/Enter or picker         | `vde-layout preset-p`                                                     |
| `vw`, any context             | `vw` + Space/Enter or picker         | `vde-layout preset-w`                                                     |

The AWS and Git entries match their command prefixes; `echo p` is not changed.
The existing lookup checks the final whitespace-delimited word in `LBUFFER`;
it does not parse shell quoting. For example, `echo ll` expands `ll` on the next
bound Space/Enter, while `echo "ll"` does not. Pasting text alone does not
invoke either widget. Entries with no context restriction can still expand at
the end of a pasted buffer when Space/Enter is pressed. Literal spaces and an
unknown keyword pass to ZLE without replacement. The `gup` command's
effects and Git repair policy are outside this PR. The VDE entries remain
because a replacement for the working launch path has not been verified.

## 2. Isolated check and decision

Run `python3 scripts/test-snippet-expansion.py` to source this file under
`zsh -f` with disposable HOME/XDG paths, fake ZLE calls, and a fake fzf picker.
It exercises all ten entries, checking exact output for seven and key
fragments for `ll` and the two Git entries. It also checks context,
Space/Enter, selection, and cancellation.
This fixture does not run a real interactive ZLE session, launch VDE, call ghq,
or change the user's shell. The actual daily-use trial and a keep/revise/revert
decision remain with the maintainer.

After a separately authorized rollout, start a fresh shell and try Space,
Enter, Ctrl-X Ctrl-I selection and cancellation, AWS and Git context, pasted
text, and the four VDE launch shortcuts. If a regression appears, revert this
PR and start another fresh shell to restore the original function and bindings.
Reverting source does not retroactively change commands already executed.
