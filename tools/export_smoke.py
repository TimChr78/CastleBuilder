#!/usr/bin/env python3
"""Export smoke test for Keepwright (CI-able, no export templates needed).

1. Re-import the project (`godot --headless --import`).
2. Load every resource through ResourceLoader (game/tools/resource_smoke.gd).
3. Export a PCK for every preset in game/export_presets.cfg with
   `--export-pack`, which validates the presets, filters and resource
   conversion without needing the platform export templates.

With `--full`, also run `--export-release` for every preset whose release
GDExtension library is staged in game/bin/ (python3 tools/build_core.py
--release), check the library was copied next to the binary, and run the
host-platform binary headless for 300 frames from an unrelated working
directory (on Linux the Windows binary too, under Wine, when installed). Needs the Godot export templates for the pinned version.
Presets without a staged library are skipped with a note, not failed.

Usage:  python3 tools/export_smoke.py [--godot godot] [--out build/export_smoke] [--full]
"""
from __future__ import annotations

import argparse
import configparser
import pathlib
import os
import platform
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
GAME = ROOT / "game"
MIN_PCK_BYTES = 10 * 1024 * 1024


def run(cmd: list[str], label: str) -> str:
    print(f"[export_smoke] {label}: {' '.join(cmd)}", flush=True)
    proc = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    out = proc.stdout + proc.stderr
    if proc.returncode != 0:
        print(out[-4000:])
        sys.exit(f"[export_smoke] {label} failed with exit code {proc.returncode}")
    return out


# preset name -> (platform tag, binary file name, staged release library)
FULL_EXPORTS = {
    "Linux": ("linux", "keepwright.x86_64", "libkeep_gd.linux.release.x86_64.so"),
    "Windows": ("windows", "keepwright.exe", "keep_gd.windows.release.x86_64.dll"),
}


def full_export(godot: str, name: str, out_dir: pathlib.Path) -> None:
    if name not in FULL_EXPORTS:
        print(f"  {name}: no full-export recipe, skipped")
        return
    plat, binary, library = FULL_EXPORTS[name]
    if not (GAME / "bin" / library).exists():
        print(f"  {name}: game/bin/{library} not staged, full export skipped")
        return
    target = out_dir / plat
    target.mkdir(parents=True, exist_ok=True)
    for stale in target.iterdir():
        stale.unlink()
    log = run([godot, "--headless", "--path", str(GAME), "--export-release", name, str(target / binary)],
              f"export release {name}")
    if "ERROR" in log:
        print("\n".join([l for l in log.splitlines() if "ERROR" in l][:20]))
        sys.exit(f"[export_smoke] export release {name} logged errors")
    for expected in (binary, pathlib.Path(binary).stem + ".pck", library):
        path = target / expected
        if not path.is_file() or path.is_symlink():
            sys.exit(f"[export_smoke] export release {name}: missing {path}")
    print(f"  {name}: {binary} + pck + {library} -> {target}")
    host = "windows" if platform.system().lower().startswith("win") else "linux"
    cmd = [str(target / binary), "--headless", "--quit-after", "300"]
    env = None
    if plat != host:
        if not (plat == "windows" and shutil.which("wine")):
            return
        # Run the Windows build under Wine with a project-local prefix
        # (build/wineprefix, gitignored); Mono/Gecko prompts would hang wineboot.
        cmd = ["wine"] + cmd
        env = dict(os.environ, WINEPREFIX=str(ROOT / "build" / "wineprefix"),
                   WINEDLLOVERRIDES="mscoree,mshtml=", WINEDEBUG="-all")
    with tempfile.TemporaryDirectory() as elsewhere:
        proc = subprocess.run(cmd, cwd=elsewhere, env=env, capture_output=True, text=True, timeout=600)
    out = proc.stdout + proc.stderr
    errors = [l for l in out.splitlines() if "ERROR" in l]
    if proc.returncode != 0 or errors or "godot-rust" not in out or " built in " not in out:
        print(out[-4000:])
        sys.exit(f"[export_smoke] exported {name} binary did not run cleanly")
    runner = " under Wine" if env else ""
    print(f"  {name}: binary ran 300 frames headless{runner} from {elsewhere}, keep-gd loaded, site built")


def preset_names() -> list[str]:
    cfg = configparser.ConfigParser(strict=False, interpolation=None)
    cfg.read(GAME / "export_presets.cfg")
    names = []
    for section in cfg.sections():
        if section.startswith("preset.") and section.count(".") == 1:
            names.append(cfg[section]["name"].strip('"'))
    return names


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--out", default=str(ROOT / "build" / "export_smoke"))
    parser.add_argument("--full", action="store_true", help="also --export-release and run the binary")
    args = parser.parse_args()
    out_dir = pathlib.Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)

    # The GDExtension loads from game/bin/ (staged by tools/build_core.py).
    run([sys.executable, str(ROOT / "tools" / "build_core.py"), "--check"], "gdextension staged")
    run([args.godot, "--headless", "--path", str(GAME), "--import"], "import")
    log = run([args.godot, "--headless", "--path", str(GAME), "--script", "res://tools/resource_smoke.gd"], "resource load")
    for line in log.splitlines():
        if line.startswith("resource_smoke:"):
            print("  " + line)

    names = preset_names()
    if not names:
        sys.exit("[export_smoke] game/export_presets.cfg defines no presets")
    for name in names:
        pck = out_dir / f"keepwright_{name.lower().replace(' ', '_')}.pck"
        if pck.exists():
            pck.unlink()
        log = run([args.godot, "--headless", "--path", str(GAME), "--export-pack", name, str(pck)], f"export pack {name}")
        if "ERROR" in log:
            errors = [l for l in log.splitlines() if "ERROR" in l]
            print("\n".join(errors[:20]))
            sys.exit(f"[export_smoke] export pack {name} logged errors")
        if not pck.exists() or pck.stat().st_size < MIN_PCK_BYTES:
            sys.exit(f"[export_smoke] export pack {name} missing or too small: {pck}")
        print(f"  {name}: {pck.stat().st_size / 1048576:.1f} MB -> {pck}")
    if args.full:
        for name in names:
            full_export(args.godot, name, out_dir)
    print("[export_smoke] OK")


if __name__ == "__main__":
    main()
