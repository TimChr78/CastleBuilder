#!/usr/bin/env python3
"""Deterministic 512x512 RGBA botanical meadow grass-tuft card generator.

Produces `game/assets/textures/grass_tuft_card.png` — 28 slender, gracefully
arched meadow blades fanning from a dense shaded root base (v=1) to fine
tapered tips (v=0.05..0.52), plus subtle golden seed-head stalks and low
clover/broadleaf shoots at the base. RGB is dilated outward from opaque pixels
so hardware mipmapping never bleeds dark fringes into alpha-scissored edges.
"""

from __future__ import annotations

import math
import random
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

SIZE = 512
OUT_PATH = Path(__file__).resolve().parents[2] / "game" / "assets" / "textures" / "grass_tuft_card.png"


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def lerp_rgb(c0: tuple[float, float, float], c1: tuple[float, float, float], t: float) -> tuple[int, int, int]:
    return (
        int(max(0, min(255, round(lerp(c0[0], c1[0], t))))),
        int(max(0, min(255, round(lerp(c0[1], c1[1], t))))),
        int(max(0, min(255, round(lerp(c0[2], c1[2], t))))),
    )


def draw_blade(
    draw: ImageDraw.ImageDraw,
    root_x: float,
    root_y: float,
    height: float,
    bend: float,
    half_width: float,
    base_col: tuple[float, float, float],
    mid_col: tuple[float, float, float],
    tip_col: tuple[float, float, float],
    seed_head: bool = False,
) -> None:
    steps = 22
    pts_left: list[tuple[float, float]] = []
    pts_right: list[tuple[float, float]] = []
    centres: list[tuple[float, float]] = []
    for i in range(steps + 1):
        t = i / steps
        # Natural botanical arch: rises mostly upright then curves gently outward.
        cx = root_x + bend * (t ** 1.75)
        cy = root_y - height * (t - 0.14 * (t ** 3.2) * min(abs(bend) / max(height, 1.0), 1.0))
        centres.append((cx, cy))
        # Tangent for perpendicular width
        dt = 0.02
        t2 = min(1.0, t + dt)
        cx2 = root_x + bend * (t2 ** 1.75)
        cy2 = root_y - height * (t2 - 0.14 * (t2 ** 3.2) * min(abs(bend) / max(height, 1.0), 1.0))
        tx, ty = cx2 - cx, cy2 - cy
        length = math.hypot(tx, ty) or 1.0
        nx, ny = -ty / length, tx / length
        # Smooth botanical taper from full base to razor tip
        w = half_width * ((1.0 - t) ** 0.78)
        if i == steps:
            w = 0.5
        pts_left.append((cx + nx * w, cy + ny * w))
        pts_right.append((cx - nx * w, cy - ny * w))

    # Draw segment by segment so vertical root-to-tip gradient is smooth
    for i in range(steps):
        t = (i + 0.5) / steps
        if t < 0.45:
            col = lerp_rgb(base_col, mid_col, t / 0.45)
        else:
            col = lerp_rgb(mid_col, tip_col, (t - 0.45) / 0.55)
        poly = [pts_left[i], pts_left[i + 1], pts_right[i + 1], pts_right[i]]
        draw.polygon(poly, fill=(col[0], col[1], col[2], 255))
        # Subtle bright midrib highlight along sunlit side
        if i > 2 and i < steps - 2:
            hi = (min(255, col[0] + 18), min(255, col[1] + 22), min(255, col[2] + 10), 220)
            draw.line([centres[i], centres[i + 1]], fill=hi, width=1)

    if seed_head:
        # Delicate golden-oat seed panicle near the tip
        for k in range(5):
            idx = steps - 1 - k
            if idx < 4:
                break
            sx, sy = centres[idx]
            rx = 4.5 + (k % 2) * 1.5
            ry = 2.6
            scol = (206, 186, 118, 255) if k % 2 == 0 else (188, 166, 98, 255)
            ox = (-4.5 if k % 2 == 0 else 4.5)
            draw.ellipse([sx + ox - rx, sy - ry, sx + ox + rx, sy + ry], fill=scol)


def dilate_rgb(img: Image.Image, passes: int = 12) -> Image.Image:
    """Bleed opaque RGB into transparent pixels to prevent mipmap dark fringes."""
    rgba = img.load()
    w, h = img.size
    # Work on a copy of RGB while keeping original alpha untouched
    orig_alpha = [[rgba[x, y][3] for x in range(w)] for y in range(h)]
    cur = [[rgba[x, y] for x in range(w)] for y in range(h)]
    for _ in range(passes):
        nxt = [row[:] for row in cur]
        changed = False
        for y in range(h):
            for x in range(w):
                if cur[y][x][3] > 0:
                    continue
                r_sum = g_sum = b_sum = count = 0
                for dy in (-1, 0, 1):
                    ny = y + dy
                    if ny < 0 or ny >= h:
                        continue
                    for dx in (-1, 0, 1):
                        nx = x + dx
                        if nx < 0 or nx >= w or (dx == 0 and dy == 0):
                            continue
                        p = cur[ny][nx]
                        if p[3] > 0:
                            r_sum += p[0]
                            g_sum += p[1]
                            b_sum += p[2]
                            count += 1
                if count > 0:
                    nxt[y][x] = (r_sum // count, g_sum // count, b_sum // count, 255)
                    changed = True
        cur = nxt
        if not changed:
            break
    out = Image.new("RGBA", (w, h))
    out_px = out.load()
    for y in range(h):
        for x in range(w):
            r, g, b, _ = cur[y][x]
            out_px[x, y] = (r, g, b, orig_alpha[y][x])
    return out


def generate() -> None:
    rng = random.Random(20260401)
    # Render at 2x (1024x1024) and downsample with LANCZOS for crisp anti-aliased edges
    hi = SIZE * 2
    img = Image.new("RGBA", (hi, hi), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    root_y = hi - 2

    # Layer 1: Back darker blades for lush depth
    for i in range(14):
        rx = lerp(hi * 0.14, hi * 0.86, (i + rng.uniform(-0.3, 0.3)) / 13.0)
        h = rng.uniform(hi * 0.42, hi * 0.84)
        bias = (rx - hi * 0.5) / (hi * 0.5)
        bend = bias * rng.uniform(90, 210) + rng.uniform(-65, 65)
        hw = rng.uniform(11.0, 17.0)
        draw_blade(
            draw,
            rx,
            root_y,
            h,
            bend,
            hw,
            base_col=(46, 62, 32),
            mid_col=(82, 108, 48),
            tip_col=(128, 152, 68),
            seed_head=False,
        )

    # Layer 2: Mid lush meadow blades + 3 golden seed stalks
    for i in range(16):
        rx = lerp(hi * 0.12, hi * 0.88, (i + rng.uniform(-0.25, 0.25)) / 15.0)
        is_seed = i in (3, 9, 13)
        h = rng.uniform(hi * 0.68, hi * 0.93) if is_seed else rng.uniform(hi * 0.46, hi * 0.88)
        bias = (rx - hi * 0.5) / (hi * 0.5)
        bend = bias * rng.uniform(80, 230) + rng.uniform(-75, 75)
        hw = rng.uniform(7.5, 11.0) if is_seed else rng.uniform(10.5, 16.5)
        if is_seed:
            draw_blade(
                draw,
                rx,
                root_y,
                h,
                bend,
                hw,
                base_col=(66, 78, 38),
                mid_col=(128, 132, 64),
                tip_col=(196, 176, 104),
                seed_head=True,
            )
        else:
            warm = rng.uniform(-12, 16)
            draw_blade(
                draw,
                rx,
                root_y,
                h,
                bend,
                hw,
                base_col=(56 + warm * 0.4, 76 + warm * 0.3, 36),
                mid_col=(104 + warm, 136 + warm * 0.6, 56),
                tip_col=(156 + warm, 182 + warm * 0.5, 82),
                seed_head=False,
            )

    # Layer 3: Low fine shoots & clover-like leaves near the root crown to hide
    # the straight ground intersection line.
    for i in range(14):
        rx = lerp(hi * 0.10, hi * 0.90, i / 13.0) + rng.uniform(-18, 18)
        h = rng.uniform(hi * 0.20, hi * 0.42)
        bend = rng.uniform(-130, 130)
        hw = rng.uniform(11.0, 17.5)
        draw_blade(
            draw,
            rx,
            root_y,
            h,
            bend,
            hw,
            base_col=(42, 58, 28),
            mid_col=(88, 118, 48),
            tip_col=(138, 164, 72),
            seed_head=False,
        )

    img = img.resize((SIZE, SIZE), Image.Resampling.LANCZOS)
    # Dilate RGB into transparent pixels so mipmaps stay clean meadow green
    img = dilate_rgb(img, passes=10)
    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    img.save(OUT_PATH, "PNG", optimize=True)
    print(f"Wrote {OUT_PATH} ({OUT_PATH.stat().st_size} bytes)")


if __name__ == "__main__":
    generate()
