# Issue #544: preserve tmux names during navigation

## 1. Trial choice

This branch starts from main `ba52bf9c` and removes automatic tmux session
renaming from `config/zsh/zoxide.zsh`. Navigation through `z`, `zi`, and Ctrl-G
keeps its path selection and quoting. Session names stay as the user or tmux set
them, including numeric names such as `42`. A manual rename made while
navigation runs cannot be overwritten by this hook because the hook no longer
sends a tmux rename command.

The visible cost is that a new numbered tmux session no longer acquires the
repository or worktree name when navigating. Users who want that label must
rename the session themselves. The earlier unpublished
`issue-544-tmux-naming-trial` branch kept automatic naming for unmarked numeric
sessions and followed names recorded in `@z_nav_auto_name`. Its ownership read
and rename were separate operations, so it could overwrite a concurrent manual
rename. This branch adds no marker, service, or background process.

| Path                                          | Before (main)                                               | This trial                                            |
| --------------------------------------------- | ----------------------------------------------------------- | ----------------------------------------------------- |
| `z /path`, `z query`, `z -`, `zi` inside tmux | Navigate and rename the tmux session to the target basename | Navigate without changing the session name            |
| Ctrl-G                                        | Insert and accept a quoted `cd`, then rename the session    | Insert and accept the same `cd`; leave the name alone |
| Manual numeric or named session               | A successful navigation can replace its name                | Name is preserved                                     |
| Target name already used by another session   | Rename can fail after navigation                            | No rename is attempted; navigation is unaffected      |

The merged #578 navigation simplification remains in place: no periodic ghq
seeding, stamp, lock, or background startup. This trial removes the tmux command
dependency from navigation, along with the rename function and its
ownership/collision behavior. It does not remove zoxide, ghq, fzf, or tmux from
the machine.

## 2. Isolated verification

Run `python3 scripts/test-zoxide-navigation.py` from this worktree. The
2026-11-29 local run passed 9 tests in 3.374 seconds on macOS with tmux 3.8. The
private-tmux test is skipped if tmux is unavailable. The fixture uses disposable
HOME/XDG paths and fake zoxide, ghq, fzf, and tmux commands. It covers fresh
shell startup and repeated navigation, unseen/deleted paths, zoxide precedence,
quoting, worktrees, explicit paths, `z -`, missing tools, fzf cancellation,
Ctrl-G, and manual
numeric/named session preservation. An initial failure came from a missing
fixture name file; after initializing it, all tests passed. That was a fixture
error, not a runtime observation.

The suite and a separate manual check used tmux 3.8 on explicit temporary
sockets with disposable sessions. `z "$TARGET"` reached the target while session
name `42` remained `42`; after a manual rename to `manual-role`, another
`z "$TARGET"` left `manual-role` intact. The socket and directory were removed.
This check did not address the user's live tmux server. There is no automatic
rename operation in this trial source, so this hook has no read/rename window in
which to overwrite a concurrent manual rename. Other tmux hooks or clients are
outside this test.

Thirty alternating local process samples per variant used `zsh -f`, temporary
HOME/XDG paths, a fake zoxide init, and a private tmux socket. Median fresh
source time was 14.56 ms on main and 14.71 ms on this trial; median explicit `z`
to a temporary path was 19.44 ms on main and 14.26 ms on this trial. The private
server ended with name `42`. These short local samples are not live workload
latency guarantees. Real fzf UI and daily use remain untested.

## 3. Human trial and rollback

After a separate authorized fresh-shell rollout, try an explicit path, a unique
ghq repository, a zoxide query, `z -`, `zi`, Ctrl-G, a worktree, and picker
cancellation. Check whether preserving a chosen name is more useful than the
lost automatic repository/worktree label. Record **keep**, **revise**, or
**revert** with concrete examples; keeping the previous behavior is valid.

The PR is a code trial only. It does not source changes into the current shell,
activate Home Manager, rename a live session, or decide the human trial. To roll
back after a merge, revert the whole PR according to how it was merged: its
merge or squash commit, or all six PR commits if they were merged individually.
Then start a fresh shell under an authorized rollout. Reverting only the
navigation commit `4a3454e` restores the old rename function but leaves the
trial guidance inconsistent; the Ctrl-G binding itself did not change. Git
revert does not restore names changed by earlier code or alter the zoxide
database. No user-owned tmux or zoxide data should be deleted.
