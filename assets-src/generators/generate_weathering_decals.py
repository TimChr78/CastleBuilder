#!/usr/bin/env python3
"""Deterministic generator for Keepwright architectural weathering decals.

Produces two 512x512 RGBA textures in game/assets/textures/decals/:
  - grime_streak.png   : dark rainwater runoff streaks for under windows & eaves
  - wall_base_moss.png : damp earth + olive moss band for wall & tower bases
"""

from __future__ import annotations

from pathlib import Path
import numpy as np
from PIL import Image

OUT_DIR = Path(__file__).resolve().parents[2] / "game" / "assets" / "textures" / "decals"
SIZE = 512


def smoothstep(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def value_noise_2d(h: int, w: int, freq_y: int, freq_x: int, seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    grid = rng.random((freq_y + 1, freq_x + 1), dtype=np.float32)
    ys = np.linspace(0.0, freq_y, h, endpoint=False, dtype=np.float32)
    xs = np.linspace(0.0, freq_x, w, endpoint=False, dtype=np.float32)
    yi = np.floor(ys).astype(np.int32)
    xi = np.floor(xs).astype(np.int32)
    yf = ys - yi
    xf = xs - xi
    yf = yf * yf * (3.0 - 2.0 * yf)
    xf = xf * xf * (3.0 - 2.0 * xf)

    g00 = grid[yi[:, None], xi[None, :]]
    g10 = grid[yi[:, None], xi[None, :] + 1]
    g01 = grid[yi[:, None] + 1, xi[None, :]]
    g11 = grid[yi[:, None] + 1, xi[None, :] + 1]

    top = g00 * (1.0 - xf[None, :]) + g10 * xf[None, :]
    bot = g01 * (1.0 - xf[None, :]) + g11 * xf[None, :]
    return top * (1.0 - yf[:, None]) + bot * yf[:, None]


def fbm(h: int, w: int, base_y: int, base_x: int, octaves: int, seed: int) -> np.ndarray:
    acc = np.zeros((h, w), dtype=np.float32)
    amp = 0.5
    norm = 0.0
    for i in range(octaves):
        acc += amp * value_noise_2d(h, w, base_y * (1 << i), base_x * (1 << i), seed + i * 37)
        norm += amp
        amp *= 0.5
    return acc / norm


def generate_grime_streak() -> Image.Image:
    v, u = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / float(SIZE - 1)

    # Horizontal feathering so the decal never shows hard left/right edges.
    horiz = smoothstep(0.04, 0.24, u) * smoothstep(0.96, 0.76, u)
    # Strongest just below the sill/eave, tapering down into drips.
    top_fade = smoothstep(0.0, 0.09, v)
    # Multi-scale vertical drip columns (high horizontal frequency, low vertical).
    drips = (
        0.55 * fbm(SIZE, SIZE, 2, 18, 4, seed=101)
        + 0.45 * fbm(SIZE, SIZE, 4, 42, 3, seed=211)
    )
    drip_len = 0.28 + 0.68 * drips
    vert = top_fade * (1.0 - smoothstep(drip_len * 0.45, drip_len, v))

    # Subtle mottled fine grime texture.
    grain = fbm(SIZE, SIZE, 16, 16, 4, seed=307)
    alpha = np.clip(horiz * vert * (0.55 + 0.75 * grain) * 0.82, 0.0, 0.82)

    # Dark charcoal-umber rainwater soot with slight mossy tint near the sill.
    moss_hint = smoothstep(0.55, 0.85, grain) * (1.0 - smoothstep(0.0, 0.45, v))
    r = np.clip(0.08 + 0.06 * grain + 0.04 * moss_hint, 0.0, 1.0)
    g = np.clip(0.08 + 0.05 * grain + 0.09 * moss_hint, 0.0, 1.0)
    b = np.clip(0.07 + 0.04 * grain, 0.0, 1.0)

    rgba = np.stack([r, g, b, alpha], axis=-1)
    return Image.fromarray((rgba * 255.0).astype(np.uint8), mode="RGBA")


def generate_wall_base_moss() -> Image.Image:
    v, u = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) / float(SIZE - 1)

    # Soft horizontal feathering so tiled/adjacent base decals blend seamlessly.
    horiz = smoothstep(0.02, 0.16, u) * smoothstep(0.98, 0.84, u)
    # Rises from the bottom (v=1.0) with an organic uneven top silhouette.
    rise_noise = fbm(SIZE, SIZE, 3, 10, 4, seed=409)
    fine_noise = fbm(SIZE, SIZE, 20, 20, 4, seed=521)
    top_edge = 0.22 + 0.44 * rise_noise
    vert = smoothstep(top_edge, top_edge + 0.32, v) * smoothstep(1.0, 0.96, v)

    alpha = np.clip(horiz * vert * (0.60 + 0.60 * fine_noise) * 0.85, 0.0, 0.85)

    # Damp dark earth near ground (v > 0.72), weathered olive-moss creeping above.
    moss_mix = smoothstep(0.84, 0.42, v) * smoothstep(0.32, 0.68, fine_noise)
    r = np.clip(0.09 + 0.07 * moss_mix + 0.04 * fine_noise, 0.0, 1.0)
    g = np.clip(0.09 + 0.15 * moss_mix + 0.05 * fine_noise, 0.0, 1.0)
    b = np.clip(0.07 + 0.03 * moss_mix + 0.02 * fine_noise, 0.0, 1.0)

    rgba = np.stack([r, g, b, alpha], axis=-1)
    return Image.fromarray((rgba * 255.0).astype(np.uint8), mode="RGBA")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    generate_grime_streak().save(OUT_DIR / "grime_streak.png", optimize=True)
    generate_wall_base_moss().save(OUT_DIR / "wall_base_moss.png", optimize=True)
    print(f"Generated weathering decals in {OUT_DIR}")


if __name__ == "__main__":
    main()
