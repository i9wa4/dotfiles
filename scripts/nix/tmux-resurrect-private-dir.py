"""Prepare tmux-resurrect's save directory before TPM can load it."""

import ctypes
import errno
import os
import stat
import sys
from pathlib import Path

PARTS = (".local", "state", "tmux", "resurrect")
DIR_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
FILE_FLAGS = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
ACL_TYPE_EXTENDED = 0x100  # macOS <sys/acl.h>


def clear_acl_fd(fd: int) -> None:
    """Remove and verify the macOS extended ACL on the opened object."""
    libc = ctypes.CDLL(None, use_errno=True)
    libc.acl_init.argtypes = [ctypes.c_int]
    libc.acl_init.restype = ctypes.c_void_p
    libc.acl_set_fd_np.argtypes = [ctypes.c_int, ctypes.c_void_p, ctypes.c_int]
    libc.acl_set_fd_np.restype = ctypes.c_int
    libc.acl_get_fd_np.argtypes = [ctypes.c_int, ctypes.c_int]
    libc.acl_get_fd_np.restype = ctypes.c_void_p
    libc.acl_free.argtypes = [ctypes.c_void_p]
    libc.acl_free.restype = ctypes.c_int

    empty = libc.acl_init(0)
    if not empty:
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error))
    try:
        if libc.acl_set_fd_np(fd, empty, ACL_TYPE_EXTENDED) != 0:
            error = ctypes.get_errno()
            raise OSError(error, os.strerror(error))
    finally:
        libc.acl_free(empty)

    ctypes.set_errno(0)
    remaining = libc.acl_get_fd_np(fd, ACL_TYPE_EXTENDED)
    if remaining:
        libc.acl_free(remaining)
        raise RuntimeError("tmux-resurrect ACL remains after clearing")
    error = ctypes.get_errno()
    if error != errno.ENOENT:
        raise OSError(
            error, f"tmux-resurrect ACL verification failed: {os.strerror(error)}"
        )


def open_owned_child(parent_fd: int, name: str, owner_uid: int, mode: int) -> int:
    try:
        os.mkdir(name, mode, dir_fd=parent_fd)
    except FileExistsError:
        pass
    fd = os.open(name, DIR_FLAGS, dir_fd=parent_fd)
    if os.fstat(fd).st_uid != owner_uid:
        os.close(fd)
        raise RuntimeError(
            f"tmux-resurrect path component has a different owner: {name}"
        )
    return fd


def tighten_snapshot(directory_fd: int, name: str, owner_uid: int) -> None:
    fd = os.open(name, FILE_FLAGS, dir_fd=directory_fd)
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != owner_uid:
            raise RuntimeError(
                f"tmux-resurrect snapshot is not an owned regular file: {name}"
            )
        os.fchmod(fd, 0o600)
        if sys.platform == "darwin":
            clear_acl_fd(fd)
            os.fchmod(fd, 0o600)
        linked = os.stat(name, dir_fd=directory_fd, follow_symlinks=False)
        if (info.st_dev, info.st_ino) != (linked.st_dev, linked.st_ino):
            raise RuntimeError(
                f"tmux-resurrect snapshot changed while securing it: {name}"
            )
        if stat.S_IMODE(os.fstat(fd).st_mode) != 0o600:
            raise RuntimeError(f"tmux-resurrect snapshot is not private: {name}")
    finally:
        os.close(fd)


def secure_dir(home: Path, owner_uid: int | None = None) -> Path:
    if owner_uid is None:
        owner_uid = os.geteuid()
    fd = os.open(home, DIR_FLAGS)
    try:
        if os.fstat(fd).st_uid != owner_uid:
            raise RuntimeError("tmux-resurrect home has a different owner")
        for name in PARTS:
            next_fd = open_owned_child(
                fd, name, owner_uid, 0o700 if name == "resurrect" else 0o755
            )
            os.close(fd)
            fd = next_fd
        target = home.joinpath(*PARTS)
        # Narrow the access window first, then remove ACL grants that can
        # override POSIX mode bits on macOS.
        os.fchmod(fd, 0o700)
        if sys.platform == "darwin":
            clear_acl_fd(fd)
            os.fchmod(fd, 0o700)
        actual = os.fstat(fd)
        linked = os.stat(target, follow_symlinks=False)
        if (actual.st_dev, actual.st_ino) != (linked.st_dev, linked.st_ino):
            raise RuntimeError("tmux-resurrect directory changed while securing it")
        if stat.S_IMODE(actual.st_mode) != 0o700:
            raise RuntimeError("tmux-resurrect directory is not private")
        # The final directory is private before touching any older snapshots.
        # `last` is a symlink and intentionally excluded; never follow links.
        for name in os.listdir(fd):
            if name.startswith("tmux_resurrect_") and name.endswith(".txt"):
                tighten_snapshot(fd, name, owner_uid)
        return target
    finally:
        os.close(fd)


if __name__ == "__main__":
    try:
        secure_dir(Path(sys.argv[1]))
    except (IndexError, OSError, RuntimeError) as error:
        print(
            f"tmux-resurrect private directory setup failed: {error}", file=sys.stderr
        )
        sys.exit(1)
