#!/usr/bin/env python3
"""Prepare tmux-resurrect's save directory before TPM can load it."""

import os
import stat
import subprocess
import sys
from pathlib import Path

PARTS = (".local", "state", "tmux", "resurrect")
DIR_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW


def open_owned_child(parent_fd: int, name: str, owner_uid: int, mode: int) -> int:
    try:
        os.mkdir(name, mode, dir_fd=parent_fd)
    except FileExistsError:
        pass
    fd = os.open(name, DIR_FLAGS, dir_fd=parent_fd)
    if os.fstat(fd).st_uid != owner_uid:
        os.close(fd)
        raise RuntimeError(f"tmux-resurrect path component has a different owner: {name}")
    return fd


def secure_dir(home: Path, owner_uid: int | None = None) -> Path:
    if owner_uid is None:
        owner_uid = os.geteuid()
    fd = os.open(home, DIR_FLAGS)
    try:
        if os.fstat(fd).st_uid != owner_uid:
            raise RuntimeError("tmux-resurrect home has a different owner")
        for name in PARTS:
            next_fd = open_owned_child(fd, name, owner_uid, 0o700 if name == "resurrect" else 0o755)
            os.close(fd)
            fd = next_fd
        target = home.joinpath(*PARTS)
        # Narrow the access window first, then remove ACL grants that can
        # override POSIX mode bits on macOS.
        os.fchmod(fd, 0o700)
        if sys.platform == "darwin":
            subprocess.run(("/bin/chmod", "-N", str(target)), check=True)
            os.fchmod(fd, 0o700)
        actual = os.fstat(fd)
        linked = os.stat(target, follow_symlinks=False)
        if (actual.st_dev, actual.st_ino) != (linked.st_dev, linked.st_ino):
            raise RuntimeError("tmux-resurrect directory changed while securing it")
        if stat.S_IMODE(actual.st_mode) != 0o700:
            raise RuntimeError("tmux-resurrect directory is not private")
        return target
    finally:
        os.close(fd)


if __name__ == "__main__":
    try:
        secure_dir(Path(sys.argv[1]))
    except (IndexError, OSError, RuntimeError, subprocess.CalledProcessError) as error:
        print(f"tmux-resurrect private directory setup failed: {error}", file=sys.stderr)
        sys.exit(1)
