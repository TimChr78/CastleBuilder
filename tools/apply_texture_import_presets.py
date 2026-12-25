#!/usr/bin/env python3
"""Apply Keepwright's texture import presets to every game/assets texture.

Godot 4.8 import presets, by role (decided from path/filename):
  colour / normal maps  -> VRAM compressed BC7 (high_quality), mipmaps
  grayscale masks       -> VRAM compressed, mipmaps
  HDR panoramas (.exr)  -> VRAM compressed BC6H, no mipmaps
  colour LUT strips     -> lossless, no mipmaps (read back as Image)
  alpha-scissor cards   -> BC7 + mipmaps + Godot 4.8 preserve_alpha_test_coverage

Normal maps deliberately do NOT use `compress/normal_map=1` (BC5/RGTC): the
custom shaders decode `.xyz * 2 - 1`, and RGTC drops the blue channel.

Run, then reimport:  godot --headless --path game --import
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
ASSETS = ROOT / "game" / "assets"

# Alpha-scissor thresholds must match the material/shader values.
ALPHA_CARDS = {
    "foliage_pine_card.png": 0.36,
    "foliage_birch_card.png": 0.34,
    "foliage_broadleaf_card.png": 0.35,
    "grass_tuft_card.png": 0.36,
}
GRAYSCALE_STEMS = ("roughness", "ao", "height", "_arm_")
# Imported-size caps (process/size_limit, longest side in px); sources stay
# at full resolution. The rock scans' ARM maps feed only ambient occlusion
# (environment_props.ROCK_SCAN_ROUGHNESS), which holds up at half size.
SIZE_LIMITS = (("models/rocks_cc0/", "_arm_", 512),)


def role(path: pathlib.Path) -> str:
    name = path.name.lower()
    if path.suffix.lower() == ".exr":
        return "hdr"
    if name.startswith("lut_"):
        return "lut"
    if name in ALPHA_CARDS:
        return "card"
    if any(s in name for s in GRAYSCALE_STEMS) and "_arm_" not in name:
        return "gray"
    return "color"


def params_for(path: pathlib.Path) -> dict:
    r = role(path)
    p = {
        "compress/mode": 2,
        "compress/high_quality": "true",
        "compress/normal_map": 2,
        "mipmaps/generate": "true",
        "mipmaps/preserve_alpha_test_coverage": "false",
        "detect_3d/compress_to": 0,
        "process/size_limit": 0,
    }
    rel = path.relative_to(ASSETS).as_posix()
    for folder, stem, limit in SIZE_LIMITS:
        if folder in rel and stem in path.name.lower():
            p["process/size_limit"] = limit
    if r == "hdr":
        p.update({"compress/high_quality": "false", "mipmaps/generate": "false", "compress/hdr_compression": 1})
    elif r == "lut":
        p.update({"compress/mode": 0, "compress/high_quality": "false", "mipmaps/generate": "false"})
    elif r == "gray":
        p.update({"compress/high_quality": "false"})
    elif r == "card":
        p.update({
            "mipmaps/preserve_alpha_test_coverage": "true",
            "mipmaps/alpha_test_threshold": ALPHA_CARDS[path.name.lower()],
        })
    return p


def rewrite(import_path: pathlib.Path, params: dict) -> bool:
    text = import_path.read_text()
    head, sep, body = text.partition("[params]\n")
    if not sep:
        print(f"skip (no [params]): {import_path}", file=sys.stderr)
        return False
    lines = body.splitlines()
    seen = set()
    out = []
    for line in lines:
        key = line.split("=", 1)[0]
        if key in params:
            out.append(f"{key}={params[key]}")
            seen.add(key)
        else:
            out.append(line)
    for key, value in params.items():
        if key not in seen:
            out.append(f"{key}={value}")
    new = head + sep + "\n".join(out).rstrip("\n") + "\n"
    if new != text:
        import_path.write_text(new)
        return True
    return False


def main() -> int:
    changed = 0
    for path in sorted(ASSETS.rglob("*")):
        if path.suffix.lower() not in (".png", ".jpg", ".jpeg", ".exr"):
            continue
        imp = path.with_name(path.name + ".import")
        if not imp.exists():
            print(f"missing .import (run godot --import once): {path}", file=sys.stderr)
            continue
        if rewrite(imp, params_for(path)):
            changed += 1
            print(f"{role(path):5s} {path.relative_to(ROOT)}")
    print(f"{changed} import file(s) updated")
    return 0


if __name__ == "__main__":
    sys.exit(main())
