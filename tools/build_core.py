#!/usr/bin/env python3
"""Build the keep-gd GDExtension and stage it inside the Godot project.

`game/keep_gd.gdextension` loads the library from `res://bin/`, inside the
project folder, so the editor, headless runs, `--main-pack` runs and exports
all resolve it the same way, and the exporter copies it next to the game
binary. (The old `res://../core/target/...` paths only resolved when the
working directory happened to sit beside `core/`.)

Staged names follow the platform/target split Godot expects:

    game/bin/libkeep_gd.linux.debug.x86_64.so      <- core/target/debug/libkeep_gd.so
    game/bin/libkeep_gd.linux.release.x86_64.so    <- core/target/release/libkeep_gd.so
    game/bin/keep_gd.windows.debug.x86_64.dll      <- core/target/debug/keep_gd.dll
    game/bin/keep_gd.windows.release.x86_64.dll    <- core/target/release/keep_gd.dll

On Linux/macOS the staged files are symlinks into `core/target`, so a later
plain `cargo build -p keep-gd` is picked up without re-running this script.
On Windows (or with `--copy`) they are copies: re-run after every build.
The staged binaries are gitignored.

Usage:
    python3 tools/build_core.py                # cargo build debug, stage
    python3 tools/build_core.py --release      # cargo build release, stage
    python3 tools/build_core.py --all          # both profiles
    python3 tools/build_core.py --stage-only   # stage whatever is built, no cargo
    python3 tools/build_core.py --check        # exit 1 unless the host debug lib is staged and current
"""

from __future__ import annotations

import argparse
import os
import pathlib
import platform
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CORE = ROOT / "core"
BIN = ROOT / "game" / "bin"


def host_platform() -> str:
    system = platform.system().lower()
    if system.startswith("win"):
        return "windows"
    if system == "darwin":
        return "macos"
    return "linux"


def artifact(plat: str, profile: str) -> tuple[pathlib.Path, pathlib.Path]:
    """(cargo output, staged path) for one platform/profile."""
    if plat == "windows":
        built = CORE / "target" / profile / "keep_gd.dll"
        staged = BIN / f"keep_gd.windows.{profile}.x86_64.dll"
    elif plat == "macos":
        built = CORE / "target" / profile / "libkeep_gd.dylib"
        staged = BIN / f"libkeep_gd.macos.{profile}.dylib"
    else:
        built = CORE / "target" / profile / "libkeep_gd.so"
        staged = BIN / f"libkeep_gd.linux.{profile}.x86_64.so"
    return built, staged


def cargo_build(profile: str) -> None:
    cmd = ["cargo", "build", "--manifest-path", str(CORE / "Cargo.toml"), "-p", "keep-gd"]
    if profile == "release":
        cmd.append("--release")
    print(f"[build_core] {' '.join(cmd)}", flush=True)
    subprocess.run(cmd, check=True)


def stage(profile: str, copy: bool) -> bool:
    built, staged = artifact(host_platform(), profile)
    if not built.exists():
        print(f"[build_core] {profile}: {built.relative_to(ROOT)} not built, skipped")
        return False
    BIN.mkdir(parents=True, exist_ok=True)
    if staged.is_symlink() or staged.exists():
        staged.unlink()
    if copy:
        shutil.copy2(built, staged)
        how = "copied"
    else:
        staged.symlink_to(os.path.relpath(built, staged.parent))
        how = "linked"
    print(f"[build_core] {profile}: {how} {staged.relative_to(ROOT)} -> {built.relative_to(ROOT)}")
    return True


def check() -> int:
    built, staged = artifact(host_platform(), "debug")
    if not staged.exists():
        print(f"[build_core] missing {staged.relative_to(ROOT)}; run python3 tools/build_core.py")
        return 1
    if built.exists() and not staged.is_symlink() and staged.stat().st_mtime < built.stat().st_mtime:
        print(f"[build_core] stale copy {staged.relative_to(ROOT)} (older than {built.relative_to(ROOT)}); "
              "run python3 tools/build_core.py --stage-only")
        return 1
    print(f"[build_core] OK {staged.relative_to(ROOT)}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--release", action="store_true", help="build and stage the release profile only")
    group.add_argument("--all", action="store_true", help="build and stage debug and release")
    parser.add_argument("--stage-only", action="store_true", help="skip cargo, stage existing builds")
    parser.add_argument("--copy", action="store_true", help="copy instead of symlink (default on Windows)")
    parser.add_argument("--check", action="store_true", help="verify the host debug library is staged")
    args = parser.parse_args()

    if args.check:
        return check()
    profiles = ["release"] if args.release else ["debug", "release"] if args.all else ["debug"]
    copy = args.copy or host_platform() == "windows"
    staged_any = False
    for profile in profiles:
        if not args.stage_only:
            cargo_build(profile)
        staged_any |= stage(profile, copy)
    if args.stage_only and not args.release and not args.all:
        # --stage-only with no profile flag: stage every profile that exists.
        staged_any |= stage("release", copy)
    return 0 if staged_any else 1


if __name__ == "__main__":
    sys.exit(main())
