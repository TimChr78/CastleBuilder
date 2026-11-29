#!/usr/bin/env python3
"""Deterministic botanical foliage cards for Keepwright tree leaf billboards.

Renders three 512x512 RGBA leaf-cluster cards with a 2x supersampled
rasteriser, alpha-bleeds the transparent background with the average dark
foliage colour (so mipmaps never fringe), and guarantees a clear margin
around the card so alpha-scissored quads never show rectangular edges.

Run:  python3 assets-src/generators/generate_foliage_cards.py
"""

from __future__ import annotations

import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

SEED = 4801
SIZE = 512
SS = 2  # supersampling factor
N = SIZE * SS

OUT_DIR = Path(__file__).resolve().parents[2] / "game" / "assets" / "textures"


# --------------------------------------------------------------------------
# Canvas: supersampled straight-alpha RGBA composite buffer
# --------------------------------------------------------------------------
class Canvas:
    def __init__(self) -> None:
        self.rgb = np.zeros((N, N, 3), dtype=np.float32)
        self.a = np.zeros((N, N), dtype=np.float32)

    def mask_layer(self) -> tuple[Image.Image, ImageDraw.ImageDraw]:
        img = Image.new("L", (N, N), 0)
        return img, ImageDraw.Draw(img)

    def composite_mask(self, mask: Image.Image, color) -> None:
        m = np.asarray(mask, dtype=np.float32) / 255.0
        c = np.asarray(color, dtype=np.float32)
        self.rgb = self.rgb * (1.0 - m[..., None]) + c * m[..., None]
        self.a = self.a * (1.0 - m) + m

    def shade_mask(self, mask: Image.Image, keep: Image.Image, factor: float, strength: float = 0.55) -> None:
        m = (np.asarray(mask, dtype=np.float32) / 255.0) * (np.asarray(keep, dtype=np.float32) / 255.0)
        f = 1.0 - (1.0 - factor) * strength * m
        self.rgb *= f[..., None]

    def save(self, path: Path) -> None:
        # Premultiplied downsample: avoid dark halos from unfilled transparent texels.
        a = self.a.reshape(SIZE, SS, SIZE, SS).mean(axis=(1, 3))
        premul = self.rgb * self.a[..., None]
        p = premul.reshape(SIZE, SS, SIZE, SS, 3).mean(axis=(1, 3))
        safe = np.maximum(a, 1e-6)[..., None]
        rgb = np.where(a[..., None] > 1e-6, p / safe, 0.0)

        # Clear border ring so cards never clip into a rectangle.
        a[:4, :] = 0.0
        a[-4:, :] = 0.0
        a[:, :4] = 0.0
        a[:, -4:] = 0.0

        # Alpha bleed: fill fully transparent texels with the average *dark*
        # foliage colour so GPU mipmaps blur foliage colour, never black/white.
        opaque = a >= (128.0 / 255.0)
        if opaque.any():
            mean = rgb[opaque].mean(axis=0) * 0.72
        else:  # pragma: no cover - defensive
            mean = np.array([70.0, 92.0, 48.0], dtype=np.float32)
        rgb[a <= 1e-6] = mean

        out = np.empty((SIZE, SIZE, 4), dtype=np.uint8)
        out[..., :3] = np.clip(np.rint(rgb), 0, 255).astype(np.uint8)
        out[..., 3] = np.clip(np.rint(a * 255.0), 0, 255).astype(np.uint8)
        Image.fromarray(out, mode="RGBA").save(path, optimize=True)


def px(x: float, y: float) -> tuple[float, float]:
    return x * SS, y * SS


def polygon_mask(points: list[tuple[float, float]]) -> Image.Image:
    img, d = Canvas().mask_layer()
    d.polygon([px(x, y) for x, y in points], fill=255)
    return img


def segment_mask(p1, p2, w1: float, w2: float) -> Image.Image:
    """Tapered quad along a segment (widths in final-resolution pixels)."""
    x1, y1 = p1
    x2, y2 = p2
    dx, dy = x2 - x1, y2 - y1
    ln = math.hypot(dx, dy) or 1.0
    nx, ny = -dy / ln, dx / ln
    pts = [
        (x1 + nx * w1 / 2, y1 + ny * w1 / 2),
        (x2 + nx * w2 / 2, y2 + ny * w2 / 2),
        (x2 - nx * w2 / 2, y2 - ny * w2 / 2),
        (x1 - nx * w1 / 2, y1 - ny * w1 / 2),
    ]
    return polygon_mask(pts)


def stem(canvas: Canvas, pts: list[tuple[float, float]], w0: float, w1: float, color) -> None:
    n = len(pts) - 1
    for i in range(n):
        w_a = w0 + (w1 - w0) * (i / n)
        w_b = w0 + (w1 - w0) * ((i + 1) / n)
        canvas.composite_mask(segment_mask(pts[i], pts[i + 1], w_a, w_b), color)


MIN_W = 0.16


def leaf_polygon(
    cx: float,
    cy: float,
    length: float,
    width: float,
    angle: float,
    lobes: int = 0,
    serration: float = 0.0,
    samples: int = 64,
) -> list[tuple[float, float]]:
    """Pointed ovate / lobed leaf outline rooted at (cx, cy), growing along angle."""
    ca, sa = math.cos(angle), math.sin(angle)
    base = []
    for i in range(samples + 1):
        t = i / samples
        w = math.sin(math.pi * t) ** 0.74
        if lobes:
            w *= max(MIN_W, 1.0 + 0.20 * math.sin(2 * math.pi * (t * lobes + 0.12)))
        if serration:
            w *= 1.0 - serration * (i % 2)
        base.append(w * width / 2.0)
    pts = []
    for i in range(samples + 1):  # one edge, base -> tip
        t = i / samples
        off = base[i]
        pts.append((cx + ca * t * length + -sa * off, cy + sa * t * length + ca * off))
    for i in range(samples, -1, -1):  # other edge, tip -> base
        t = i / samples
        off = base[i]
        pts.append((cx + ca * t * length + sa * off, cy + sa * t * length + -ca * off))
    return pts


def draw_leaf(
    canvas: Canvas,
    cx: float,
    cy: float,
    length: float,
    width: float,
    angle: float,
    color,
    lobes: int = 0,
    serration: float = 0.0,
) -> None:
    mask = polygon_mask(leaf_polygon(cx, cy, length, width, angle, lobes, serration))
    canvas.composite_mask(mask, color)

    # Central midrib, clipped to the leaf silhouette.
    vimg, vd = canvas.mask_layer()
    ca, sa = math.cos(angle), math.sin(angle)
    w = max(1.0, length * 0.022)
    vd.line(
        [px(cx + ca * length * 0.06, cy + sa * length * 0.06),
         px(cx + ca * length * 0.92, cy + sa * length * 0.92)],
        fill=255,
        width=max(2, int(round(w * SS))),
    )
    canvas.shade_mask(vimg, mask, 0.80, strength=0.55)


# --------------------------------------------------------------------------
# Broadleaf card (Nordic oak / ash)
# --------------------------------------------------------------------------
def build_broadleaf() -> None:
    rng = np.random.default_rng(SEED)
    c = Canvas()
    bark = (52, 40, 28)

    twigs = [
        [(256, 494), (255, 434), (259, 378), (264, 334)],
        [(255, 426), (206, 390), (172, 344), (150, 302), (140, 264)],
        [(256, 408), (310, 372), (348, 328), (368, 284), (374, 246)],
        [(257, 380), (212, 328), (186, 276), (172, 228), (169, 190)],
        [(258, 360), (306, 314), (334, 260), (342, 216), (342, 182)],
        [(259, 336), (263, 280), (270, 230), (278, 190), (282, 154)],
    ]
    for k, path in enumerate(twigs):
        stem(c, path, 7.0 if k == 0 else 4.6, 2.0, bark)

    leaves: list[tuple[float, float, float, float, float, int]] = []

    def add_twig_leaves(path, count, seed_idx):
        # place leaves along the twig, alternating sides, plus a terminal leaf
        for i in range(count):
            t = 0.22 + 0.62 * (i / max(1, count - 1))
            seg = min(int(t * (len(path) - 1)), len(path) - 2)
            lt = t * (len(path) - 1) - seg
            x = path[seg][0] + (path[seg + 1][0] - path[seg][0]) * lt
            y = path[seg][1] + (path[seg + 1][1] - path[seg][1]) * lt
            ang = math.atan2(path[seg + 1][1] - path[seg][1], path[seg + 1][0] - path[seg][0])
            side = 1 if (i + seed_idx) % 2 == 0 else -1
            spread = math.radians(rng.uniform(38, 78))
            la = ang + side * spread + math.radians(rng.uniform(-12, 12))
            length = rng.uniform(72, 105)
            width = length * rng.uniform(0.46, 0.58)
            leaves.append((x, y, length, width, la, rng.choice([0, 0, 4, 5])))
        # terminal leaf continuing the twig direction
        x, y = path[-1]
        ang = math.atan2(path[-1][1] - path[-2][1], path[-1][0] - path[-2][0])
        length = rng.uniform(82, 105)
        leaves.append((x, y, length, length * rng.uniform(0.50, 0.62),
                       ang + math.radians(rng.uniform(-10, 10)), rng.choice([0, 4, 5])))

    counts = [5, 6, 6, 6, 6, 5]
    for i, path in enumerate(twigs):
        add_twig_leaves(path, counts[i], i)

    # small inner fillers so the crown reads dense without looking like a blob
    for _ in range(2):
        t = rng.uniform(0.25, 0.75)
        leaves.append((256 + rng.uniform(-18, 18), 480 - 260 * t,
                       rng.uniform(62, 84), rng.uniform(30, 40),
                       rng.uniform(-math.pi, math.pi), 0))

    rng.shuffle(leaves)  # deterministic painter's order
    for x, y, length, width, ang, lobes in leaves:
        col = np.array([
            rng.integers(72, 136),
            rng.integers(98, 157),
            rng.integers(45, 83),
        ], dtype=np.float32)
        draw_leaf(c, x, y, length, width, ang, col, lobes=lobes)

    c.save(OUT_DIR / "foliage_broadleaf_card.png")


# --------------------------------------------------------------------------
# Pine card (Scots pine)
# --------------------------------------------------------------------------
def build_pine() -> None:
    rng = np.random.default_rng(SEED + 17)
    c = Canvas()
    shoot = (94, 58, 34)

    branches = [
        [(256, 494), (255, 428), (260, 366), (264, 322)],
        [(255, 440), (202, 400), (162, 356), (142, 308), (132, 262)],
        [(256, 420), (312, 382), (354, 340), (376, 296), (382, 252)],
        [(257, 392), (210, 342), (182, 290), (166, 240), (160, 196)],
        [(258, 370), (308, 324), (338, 272), (350, 224), (352, 180)],
        [(259, 348), (264, 292), (272, 242), (278, 196), (282, 152)],
    ]
    for k, path in enumerate(branches):
        stem(c, path, 8.0 if k == 0 else 5.4, 2.2, shoot)

    rosettes: list[tuple[float, float, float, float]] = []
    for k, path in enumerate(branches):
        for i in range(3):
            t = 0.28 + 0.60 * (i / 2)
            seg = min(int(t * (len(path) - 1)), len(path) - 2)
            lt = t * (len(path) - 1) - seg
            x = path[seg][0] + (path[seg + 1][0] - path[seg][0]) * lt
            y = path[seg][1] + (path[seg + 1][1] - path[seg][1]) * lt
            ang = math.atan2(path[seg + 1][1] - path[seg][1],
                             path[seg + 1][0] - path[seg][0])
            rosettes.append((x + rng.uniform(-6, 6), y + rng.uniform(-6, 6), 1.0, ang))
    # terminal tufts plus two core tufts
    rosettes.append((282, 148, 1.0, -math.pi / 2))
    rosettes.append((355, 176, 1.0, -math.pi / 2))
    rosettes.append((256, 344, 1.05, -math.pi / 2))
    rosettes.append((242, 262, 1.0, -math.pi / 2))

    for cx, cy, scale, branch_ang in rosettes:
        n_needles = int(rng.integers(60, 79))
        phase = rng.uniform(0, math.tau)
        for j in range(n_needles):
            ang = phase + math.tau * j / n_needles + rng.uniform(-0.10, 0.10)
            length = rng.uniform(26, 50) * scale
            length *= 0.62 + 0.75 * abs(math.cos(ang - branch_ang))
            width = rng.uniform(3.0, 4.2)
            x2 = cx + math.cos(ang) * length
            y2 = cy + math.sin(ang) * length
            base_col = np.array([
                rng.integers(42, 85),
                rng.integers(72, 119),
                rng.integers(48, 77),
            ], dtype=np.float32)
            # base half of the needle: dark pine green
            xm = cx + math.cos(ang) * length * 0.62
            ym = cy + math.sin(ang) * length * 0.62
            c.composite_mask(segment_mask((cx, cy), (xm, ym), width, width * 0.8), base_col)
            # sunlit tip: warmer, lighter, slightly narrower
            tip_col = np.clip(base_col * 1.38 + np.array([16, 20, 8]), 0, 255)
            c.composite_mask(segment_mask((xm, ym), (x2, y2), width * 0.8, 1.2), tip_col)

    c.save(OUT_DIR / "foliage_pine_card.png")


# --------------------------------------------------------------------------
# Birch card (silver birch)
# --------------------------------------------------------------------------
def build_birch() -> None:
    rng = np.random.default_rng(SEED + 41)
    c = Canvas()
    bark = (46, 38, 32)

    twigs = [
        [(256, 494), (254, 432), (258, 374), (266, 326)],
        [(255, 438), (208, 410), (178, 376), (164, 344), (160, 372), (158, 398)],
        [(256, 424), (304, 398), (332, 366), (344, 334), (342, 362), (338, 388)],
        [(257, 402), (214, 372), (190, 334), (180, 298), (184, 332), (188, 358)],
        [(258, 386), (300, 360), (320, 326), (324, 292), (318, 320), (312, 344)],
        [(259, 362), (240, 324), (232, 286), (236, 252), (246, 284), (252, 312)],
        [(259, 344), (286, 312), (296, 276), (294, 244), (288, 274), (284, 300)],
        [(260, 326), (258, 286), (266, 248), (272, 214)],
    ]
    for k, path in enumerate(twigs):
        stem(c, path, 6.0 if k == 0 else 2.8, 1.1, bark)

    leaves: list[tuple[float, float, float, float, float]] = []
    for k, path in enumerate(twigs):
        count = (3, 4, 4, 5, 5, 5, 5, 5)[k]
        for i in range(count):
            t = 0.18 + 0.72 * (i / max(1, count - 1))
            seg = min(int(t * (len(path) - 1)), len(path) - 2)
            lt = t * (len(path) - 1) - seg
            x = path[seg][0] + (path[seg + 1][0] - path[seg][0]) * lt
            y = path[seg][1] + (path[seg + 1][1] - path[seg][1]) * lt
            ang = math.atan2(path[seg + 1][1] - path[seg][1], path[seg + 1][0] - path[seg][0])
            side = 1 if (i + k) % 2 == 0 else -1
            la = ang + side * math.radians(rng.uniform(46, 88)) + math.radians(rng.uniform(-10, 10))
            length = rng.uniform(50, 65)
            leaves.append((x, y, length, length * rng.uniform(0.72, 0.86), la))
        x, y = path[-1]
        ang = math.atan2(path[-1][1] - path[-2][1], path[-1][0] - path[-2][0])
        leaves.append((x, y, rng.uniform(52, 65), rng.uniform(36, 54),
                       ang + math.radians(rng.uniform(-12, 12))))

    # inner fillers keep the crown dense while edges stay lacy
    for _ in range(11):
        leaves.append((256 + rng.uniform(-30, 30), rng.uniform(220, 420),
                       rng.uniform(50, 65), rng.uniform(34, 52),
                       rng.uniform(-math.pi, math.pi)))

    rng.shuffle(leaves)
    for x, y, length, width, ang in leaves:
        col = np.array([
            rng.integers(90, 153),
            rng.integers(118, 173),
            rng.integers(56, 93),
        ], dtype=np.float32)
        draw_leaf(c, x, y, length, width, ang, col, serration=0.14)

    c.save(OUT_DIR / "foliage_birch_card.png")


def report(path: Path) -> None:
    a = np.asarray(Image.open(path).getchannel("A"), dtype=np.uint8)
    cov = float((a >= 128).mean())
    box = a[102:410, 102:410]
    centre = float((box >= 128).mean())
    ring = np.concatenate([a[:4, :].ravel(), a[-4:, :].ravel(),
                           a[:, :4].ravel(), a[:, -4:].ravel()])
    print(f"{path.name}: size={a.shape[1]}x{a.shape[0]} "
          f"coverage={cov*100:.1f}% centre={centre*100:.1f}% "
          f"border_max_alpha={int(ring.max())}")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_broadleaf()
    build_pine()
    build_birch()
    for name in ("foliage_broadleaf_card.png", "foliage_pine_card.png",
                 "foliage_birch_card.png"):
        report(OUT_DIR / name)


if __name__ == "__main__":
    main()
