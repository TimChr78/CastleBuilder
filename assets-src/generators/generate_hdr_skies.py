"""Bake scene-linear Nordic panoramas with Blender and its bundled NumPy.

Run: blender --background --python assets-src/generators/generate_hdr_skies.py
"""

from pathlib import Path

import bpy
import numpy as np


WIDTH, HEIGHT = 2048, 1024
OUTPUT = Path(__file__).resolve().parents[2] / "game/assets/textures"
LUMA = np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)


def rgb(*values):
    return np.array(values, dtype=np.float32)


SKIES = [
    dict(name="sky_summer_golden", seed=812, elevation=15, peak=54,
         zenith=rgb(.075, .225, .56), horizon=rgb(.64, .56, .46),
         gold=rgb(1, .84, .65), shade=rgb(.22, .29, .40),
         stretch=1.25, threshold=.49, cloud_depth=.82, veil=.29, mie=.83),
    dict(name="sky_autumn_amber", seed=523, elevation=13, peak=48,
         zenith=rgb(.105, .22, .39), horizon=rgb(.71, .50, .34),
         gold=rgb(1, .73, .46), shade=rgb(.25, .25, .37),
         stretch=2.05, threshold=.51, cloud_depth=.65, veil=.32, mie=.85),
    dict(name="sky_winter_nordic", seed=963, elevation=10, peak=43,
         zenith=rgb(.25, .36, .50), horizon=rgb(.74, .66, .58),
         gold=rgb(1, .88, .74), shade=rgb(.31, .36, .43),
         stretch=3.5, threshold=.55, cloud_depth=.37, veil=.66, mie=.87),
]


def smooth(low, high, value):
    t = np.clip((value - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def hg(cosine, g):
    """Henyey–Greenstein phase, scaled by 4 pi."""
    return (1 - g * g) / (1 + g * g - 2 * g * cosine) ** 1.5


class Clouds:
    def __init__(self, sky):
        self.sky = sky
        self.grid = np.random.default_rng(sky["seed"]).random((64, 64, 64), dtype=np.float32)

    def noise(self, x, y, z):
        """Smooth trilinear value noise in a repeating 3D lattice."""
        ix, iy, iz = (np.floor(a).astype(np.int32) for a in (x, y, z))
        fx, fy, fz = (smooth(0, 1, a - i).astype(np.float32)
                      for a, i in zip((x, y, z), (ix, iy, iz)))
        ix, iy, iz = ix & 63, iy & 63, iz & 63
        nx, ny, nz = (ix + 1) & 63, (iy + 1) & 63, (iz + 1) & 63
        grid = self.grid
        near = ((1 - fx) * grid[ix, iy, iz] + fx * grid[nx, iy, iz]) * (1 - fy)
        near += ((1 - fx) * grid[ix, ny, iz] + fx * grid[nx, ny, iz]) * fy
        far = ((1 - fx) * grid[ix, iy, nz] + fx * grid[nx, iy, nz]) * (1 - fy)
        far += ((1 - fx) * grid[ix, ny, nz] + fx * grid[nx, ny, nz]) * fy
        return near + (far - near) * fz

    def density(self, x, y, z):
        x = (x + .28 * z) / self.sky["stretch"]
        z = z - .19 * y
        weather = self.noise(x * .31 + 13, y * .28, z * .31)
        billows = self.noise(x * 1.18, y * 1.5 + 9, z * 1.18)
        lobes = self.noise(x * 3.1 + 11, y * 3.6, z * 3.1)
        erosion = self.noise(x * 8.0, y * 8.8, z * 8.0 + 21)
        h = (y - 1) / self.sky["cloud_depth"]
        envelope = smooth(0, .22, h) * (1 - smooth(.43, 1, h))
        coverage = .50 * weather + .33 * billows + .17 * lobes
        return envelope * smooth(
            self.sky["threshold"], self.sky["threshold"] + .18,
            coverage - .055 * erosion + .11 * envelope,
        )

    def composite(self, sky_rgb, ray, sun, cosine):
        x, up, z = ray
        # Clouds fade into the same horizon haze from either hemisphere.
        visible = smooth(.014, .16, up)
        slant = 1 / np.maximum(up, .045)
        sx, sy, sz = sun
        sky = self.sky

        # High ice-crystal veil seen through the cumulus layer.
        cx, cz = x * slant * 2.85, z * slant * 2.85
        shear = self.noise(cx * .24, 27, cz * .42) - .5
        band = self.noise(cx * .43, 33, cz * 1.8 + shear * 2.5 + cx * .45)
        filaments = self.noise(cx * .85 + 7, 29, cz * 7 + shear * 8 + cx * 1.75)
        veil = (1 - np.exp(-sky["veil"] * smooth(.40, .80, band * .77 + filaments * .23)
                           * np.sqrt(slant))) * visible
        ice_light = rgb(.60, .68, .83) + sky["gold"] * (.014 * hg(cosine, .70))[..., None]
        sky_rgb += (ice_light - sky_rgb) * veil[..., None]

        # Front-to-back extinction with a short secondary march toward the sun.
        depth = sky["cloud_depth"]
        step = depth / 18
        view_transmission = np.ones_like(cosine)
        scattered = np.zeros_like(sky_rgb)
        direct = sky["gold"] * (.73 + .044 * hg(cosine, .76))[..., None]
        # Keep the solar aperture clear within this baked weather preset.
        aperture = 1 - .94 * smooth(.982, .9998, cosine)
        for i in range(18):
            y = 1 + (i + .5) * step
            px, pz = x * slant * y, z * slant * y
            density = self.density(px, y, pz) * aperture
            light_depth = sum(
                self.density(px + sx * d, y + sy * d, pz + sz * d) * weight
                for d, weight in ((.13, .26), (.40, .28), (.76, .44), (1.30, .64))
            )
            optical_step = density * 11 * step * slant
            opacity = -np.expm1(-optical_step)
            light = np.exp(-8.5 * light_depth)
            rim = np.exp(-2.9 * light_depth) * np.exp(-1.5 * density)
            source = sky["shade"] + direct * (.57 * light + .43 * rim)[..., None]
            scattered += source * (view_transmission * opacity)[..., None]
            view_transmission *= 1 - opacity
        cloud_rgb = scattered + sky_rgb * view_transmission[..., None]
        return sky_rgb + (cloud_rgb - sky_rgb) * visible[..., None]


def render(sky):
    clouds = Clouds(sky)
    longitude = (np.arange(WIDTH, dtype=np.float32) + .5) * (2 * np.pi / WIDTH)
    # Godot panorama u = atan2(x, -z) / (2 pi), wrapped to [0, 1).
    # u = .5 is +Z, the local direction toward a yaw-zero DirectionalLight3D.
    elevation = np.deg2rad(sky["elevation"])
    sun = (0.0, float(np.sin(elevation)), float(np.cos(elevation)))
    pixels = np.ones((HEIGHT, WIDTH, 4), dtype=np.float32)
    for first in range(0, HEIGHT, 32):
        rows = np.arange(first, min(first + 32, HEIGHT), dtype=np.float32)
        latitude = (np.pi * (.5 - (rows + .5) / HEIGHT))[:, None]
        up = np.sin(latitude)
        x = np.cos(latitude) * np.sin(longitude)
        z = -np.cos(latitude) * np.cos(longitude)
        cosine = np.clip(up * sun[1] + z * sun[2], -1, 1)
        above = np.maximum(up, 0)
        clear = sky["zenith"] * (.88 + .16 * cosine * cosine)[..., None]
        haze = np.exp(-above * (7 if sky["name"].endswith("nordic") else 9))
        color = clear + (sky["horizon"] - clear) * haze[..., None]
        ground = smooth(0, .94, -up)
        color *= 1 - .49 * ground[..., None]
        aureole = .019 * hg(cosine, sky["mie"]) + .003 * hg(cosine, .955)
        color += sky["gold"] * (aureole * smooth(0, .09, up))[..., None]
        if np.any(up > 0):
            color = clouds.composite(color, (x, up, z), sun, cosine)
        angle = np.arccos(cosine)
        disc = 1 - smooth(.0038, .0062, angle)
        color += (sky["gold"] * (sky["peak"] / (sky["gold"] @ LUMA))) * disc[..., None]
        pixels[first:first + len(rows), :, :3] = color
    return pixels


def save(path, pixels, scene):
    image = bpy.data.images.new(path.stem, width=WIDTH, height=HEIGHT,
                                alpha=False, float_buffer=True)
    # Blender pixel buffers start at the bottom left, EXR scanlines at the top.
    image.pixels.foreach_set(np.ascontiguousarray(pixels[::-1]).ravel())
    image.save_render(str(path), scene=scene)
    bpy.data.images.remove(image)


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene
    settings = scene.render.image_settings
    settings.file_format = "OPEN_EXR"
    settings.color_mode = "RGB"
    settings.color_depth = "16"
    settings.exr_codec = "ZIP"

    for sky in SKIES:
        path = OUTPUT / (sky["name"] + ".exr")
        pixels = render(sky)
        save(path, pixels, scene)
        luma = pixels[..., :3] @ LUMA
        print(f"{path.name} {WIDTH}x{HEIGHT} | linear luminance min {luma.min():.3f}, "
              f"max {luma.max():.3f}, p99 {np.percentile(luma, 99):.3f} | "
              f"{path.stat().st_size:,} bytes", flush=True)


if __name__ == "__main__":
    main()
