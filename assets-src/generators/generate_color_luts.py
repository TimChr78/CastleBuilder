#!/usr/bin/env python3
"""Bake Keepwright's seasonal SDR LUTs (requires NumPy and Pillow).

Run without arguments to reproduce the shipped PNGs. To refit, pass
--fit-from-refs HEADLAND BOHUS_SUMMER BOHUS_WINTER and --renders with the four
Phase 58 captures without seasonal LUTs in Headland, Bohus Summer/Autumn/Winter order.
The fit prints the rounded parameters used to bake the new strips.
"""

from __future__ import annotations

import argparse
from pathlib import Path
from pprint import pprint

import numpy as np
from PIL import Image, ImageOps

SIZE = 33
OUTPUT = Path(__file__).resolve().parents[2] / "game/assets/textures"
PROFILES = {
    # Blend strength, contrast/gamma/saturation priors, and Lab a*/b* priors
    # for the three tonal bands. Autumn uses both warm-season references.
    "summer_golden": (0.46, 0.18, 1.00, 0.91, ((-0.8, -5), (0.6, 1.5), (2, 6))),
    "autumn_amber": (0.53, 0.19, 1.00, 0.90, ((1, -5), (3.5, 7), (3, 8))),
    "winter_nordic": (0.50, 0.26, 1.04, 0.92, ((0.2, -6), (-0.5, -2), (-0.6, -2))),
}

# Rounded fit from the three photo references and four Phase 58 captures.
FITTED = {
    "summer_golden": (
        0.24, 1.0028, 0.9211, ((-0.2629, -4.507), (1.6402, 1.5563), (2.9777, 5.6767)),
    ),
    "autumn_amber": (
        0.25, 0.9921, 0.9147, ((0.6819, -4.3652), (4.0092, 7.6145), (3.6855, 9.4195)),
    ),
    "winter_nordic": (
        0.32, 1.0407, 0.9304, ((-0.0847, -7.5938), (-0.2054, -3.6541), (-0.1368, -2.8898)),
    ),
}

RGB_TO_XYZ = np.array([
    [0.4124564, 0.3575761, 0.1804375],
    [0.2126729, 0.7151522, 0.0721750],
    [0.0193339, 0.1191920, 0.9503041],
])
XYZ_TO_RGB = np.linalg.inv(RGB_TO_XYZ)
WHITE = np.array([0.95047, 1.0, 1.08883])
LAB_BREAK = 6 / 29
BAND_LIGHTNESS = (25, 55, 82)


def srgb_to_lab(rgb: np.ndarray) -> np.ndarray:
    linear = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    xyz = (linear @ RGB_TO_XYZ.T) / WHITE
    x, y, z = np.where(
        xyz > LAB_BREAK**3, np.cbrt(xyz), xyz / (3 * LAB_BREAK**2) + 4 / 29
    ).T
    return np.stack((116 * y - 16, 500 * (x - y), 200 * (y - z)), axis=-1)


def lab_to_srgb(lightness: float, a: float, b: float) -> np.ndarray:
    y = (lightness + 16) / 116
    lab = np.array([y + a / 500, y, y - b / 200])
    xyz = np.where(lab > LAB_BREAK, lab**3, 3 * LAB_BREAK**2 * (lab - 4 / 29))
    linear = (xyz * WHITE) @ XYZ_TO_RGB.T
    return np.where(
        linear <= 0.0031308, 12.92 * linear,
        1.055 * np.maximum(linear, 0) ** (1 / 2.4) - 0.055,
    )


def read_lab(path: Path) -> np.ndarray:
    with Image.open(path) as image:
        rgb = np.asarray(ImageOps.exif_transpose(image).convert("RGB"), dtype=float)
    # A fixed sampling grid gives every viewpoint equal weight.
    ys = np.linspace(0, rgb.shape[0] - 1, 256, dtype=int)
    xs = np.linspace(0, rgb.shape[1] - 1, 384, dtype=int)
    return srgb_to_lab(rgb[ys[:, None], xs].reshape(-1, 3) / 255)


def band_chroma(lab: np.ndarray) -> np.ndarray:
    # Prefer near-neutral surfaces so differing sky/grass coverage has less
    # leverage on the color cast. Soft bands avoid abrupt lighting boundaries.
    weights = np.exp(-0.5 * ((lab[:, :1] - BAND_LIGHTNESS) / 13) ** 2)
    weights *= np.exp(-0.5 * (np.linalg.norm(lab[:, 1:], axis=1)[:, None] / 18) ** 2)
    return (weights.T @ lab[:, 1:]) / np.maximum(weights.sum(axis=0)[:, None], 1e-12)


def fit(profile: tuple, source: np.ndarray, target: np.ndarray) -> tuple:
    _, contrast, gamma, saturation, tones = profile
    src = np.percentile(source[:, 0], [15, 50, 85])
    dst = np.percentile(target[:, 0], [15, 50, 85])
    contrast += np.clip(((dst[2] - dst[0]) - (src[2] - src[0])) / 180, -0.06, 0.06)
    gamma += np.clip((src[1] - dst[1]) / 300, -0.035, 0.035)
    src_chroma = np.median(np.linalg.norm(source[:, 1:], axis=1))
    dst_chroma = np.median(np.linalg.norm(target[:, 1:], axis=1))
    saturation += np.clip((dst_chroma - src_chroma) / 180, -0.05, 0.04)
    tones = np.asarray(tones) + np.clip((band_chroma(target) - band_chroma(source)) * 0.32, -2, 2)
    return (
        round(float(contrast), 4), round(float(gamma), 4), round(float(saturation), 4),
        tuple(tuple(round(float(value), 4) for value in row) for row in tones),
    )


def bake(strength: float, params: tuple) -> tuple[np.ndarray, str]:
    contrast, gamma, saturation, tones = params
    axis = np.linspace(0, 1, SIZE)
    blue, green, red = np.meshgrid(axis, axis, axis, indexing="ij")
    rgb = np.stack((red, green, blue), axis=-1)

    # Pull bright green toward its neighbors using a smooth green excess.
    # The S-curve and split tones act on the resulting channels and vanish
    # at the endpoints. The final saturation mix stays inside the RGB cube.
    grade = rgb.copy()
    excess = np.maximum(green - np.maximum(red, blue), 0)
    grade[..., 1] -= 0.12 * excess**2
    x = grade**gamma
    grade = x + contrast * x * (1 - x) * (2 * x - 1)
    tints = np.array([
        lab_to_srgb(lightness, *ab) - lab_to_srgb(lightness, 0, 0)
        for lightness, ab in zip(BAND_LIGHTNESS, tones)
    ])
    grade += 5 * x * (1 - x) * (
        (1 - x)**2 * tints[0] + 2 * x * (1 - x) * tints[1] + x**2 * tints[2]
    )
    luma = grade @ (RGB_TO_XYZ[1] / RGB_TO_XYZ[1].sum())
    grade = (1 - strength) * rgb + strength * (
        saturation * grade + (1 - saturation) * luma[..., None]
    )
    if np.min(grade) < -1e-9 or np.max(grade) > 1 + 1e-9:
        raise ValueError("Grade exceeds the RGB gamut")
    lut = np.rint(grade * 255).astype(np.uint8)
    neutral = lut[np.arange(SIZE), np.arange(SIZE), np.arange(SIZE)].astype(int)
    neutral_steps = np.diff(neutral, axis=0)
    if np.any(neutral_steps < 4) or np.any(neutral_steps > 13):
        raise ValueError("Neutral ramp has a flat spot or an abrupt step")
    if np.any(neutral[0]) or np.any(neutral[-1] != 255):
        raise ValueError("Black and white must be identity")
    if np.any(np.abs(neutral[-2] - 247) > 4):
        raise ValueError("Near-white must stay close to identity")

    for channel in range(3):
        steps = np.diff(lut[..., channel].astype(int), axis=2 - channel)
        if np.any(steps < 1) or np.any(steps > 14):
            raise ValueError("RGB channel sweep has a flat spot or an abrupt step")
    stats = (
        f"neutral steps {neutral_steps.min()}–{neutral_steps.max()} codes, "
        f"first grey {neutral[1].tolist()}, near-white {neutral[-2].tolist()}, "
        f"max shift {np.abs(lut.astype(int) - np.rint(rgb * 255)).max():.0f} codes"
    )
    # Cube axes are [blue slice, green row, red column]. Place the blue
    # slices side by side, with red increasing fastest within each slice.
    return lut.transpose(1, 0, 2, 3).reshape(SIZE, SIZE * SIZE, 3), stats


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fit-from-refs", nargs=3, type=Path,
                        metavar=("HEADLAND", "BOHUS_SUMMER", "BOHUS_WINTER"))
    parser.add_argument("--renders", nargs=4, type=Path,
                        metavar=("HEADLAND", "BOHUS_SUMMER", "BOHUS_AUTUMN", "BOHUS_WINTER"))
    parser.add_argument("--output-dir", type=Path, default=OUTPUT)
    args = parser.parse_args()
    if bool(args.fit_from_refs) != bool(args.renders):
        parser.error("--fit-from-refs and --renders must be supplied together")

    params = FITTED
    if args.fit_from_refs:
        headland, summer, winter = map(read_lab, args.fit_from_refs)
        base_headland, base_summer, base_autumn, base_winter = map(read_lab, args.renders)
        warm_refs = np.concatenate((headland, summer))
        pairs = (
            (np.concatenate((base_headland, base_summer)), warm_refs),
            (base_autumn, warm_refs),
            (base_winter, winter),
        )
        params = {
            name: fit(profile, source, target)
            for (name, profile), (source, target) in zip(PROFILES.items(), pairs)
        }
        pprint(params, sort_dicts=False)

    args.output_dir.mkdir(parents=True, exist_ok=True)
    for name, profile in PROFILES.items():
        strip, stats = bake(profile[0], params[name])
        Image.fromarray(strip).save(args.output_dir / f"lut_{name}.png", compress_level=9)
        print(f"{name}: {stats}")


if __name__ == "__main__":
    main()
