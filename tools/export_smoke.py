#!/usr/bin/env python3
"""Export smoke test for Keepwright (CI-able, no export templates needed).

1. Re-import the project (`godot --headless --import`).
2. Load every resource through ResourceLoader (game/tools/resource_smoke.gd).
3. Export a PCK for every preset in game/export_presets.cfg with
   `--export-pack`, which validates the presets, filters and resource
   conversion without needing the platform export templates.

Full binary exports (`--export-release`) additionally need the Godot export
templates for the pinned version installed.

Usage:  python3 tools/export_smoke.py [--godot godot] [--out build/export_smoke]
"""
from __future__ import annotations

import argparse
import configparser
import pathlib
import subprocess
import sys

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
    print("[export_smoke] OK")


if __name__ == "__main__":
    main()
