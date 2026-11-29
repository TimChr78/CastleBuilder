#!/usr/bin/env python3
"""Keepwright deterministic botanical tree generator (Blender 5.3).

Builds nine real branching trees (three Nordic oak, two Norway spruce, one Scots pine, three
silver birch) as single merged meshes with exactly two material slots:

    slot 0 "Bark"    -- tapered, root-flared branch tubes
    slot 1 "Foliage" -- intersecting, V-folded leaf cards

Everything is authored from a fixed SplitMix64 PRNG so runs are byte-stable.
Custom vertex data baked into the mesh:

    UVMap     0..1 leaf-card atlas coordinates / tiling bark coordinates
    Color     foliage: R = crown AO, G = wind sway, B = card jitter, A = 1
              bark:    R=G=B root-to-crown AO (plus birch lenticel bands)

Foliage split normals point radially outward from their sub-crown centre so a
cloud of intersecting cards shades as one soft volume.  Bark normals follow the
tapered tube surface.

Usage:
    blender --background --python assets-src/generators/generate_trees.py
"""

from __future__ import annotations

import math
import os

import bpy
from mathutils import Quaternion, Vector

OUT_DIR = os.path.join(os.path.dirname(__file__), "../../game/assets/models/trees")

TAU = math.pi * 2.0
MASK64 = (1 << 64) - 1


# ---------------------------------------------------------------------------
# Deterministic PRNG (SplitMix64) -- independent of Python's random module.
# ---------------------------------------------------------------------------


class RNG:
    def __init__(self, seed: int) -> None:
        self.state = seed & MASK64

    def next_u64(self) -> int:
        self.state = (self.state + 0x9E3779B97F4A7C15) & MASK64
        z = self.state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK64
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK64
        return (z ^ (z >> 31)) & MASK64

    def rand(self) -> float:
        return (self.next_u64() >> 11) / float(1 << 53)

    def uniform(self, a: float, b: float) -> float:
        return a + (b - a) * self.rand()

    def randint(self, a: int, b: int) -> int:
        return a + int(self.rand() * (b - a + 1))

    def unit_vector(self) -> Vector:
        """Uniformly distributed unit vector on the sphere."""
        z = self.uniform(-1.0, 1.0)
        a = self.uniform(0.0, TAU)
        r = math.sqrt(max(0.0, 1.0 - z * z))
        return Vector((r * math.cos(a), r * math.sin(a), z))

    def horizontal_angle(self) -> Vector:
        a = self.uniform(0.0, TAU)
        return Vector((math.cos(a), math.sin(a), 0.0))


def clamp(x: float, lo: float, hi: float) -> float:
    return lo if x < lo else hi if x > hi else x


def smoothstep(a: float, b: float, x: float) -> float:
    if a == b:
        return 0.0
    t = clamp((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def nvec(v: Vector) -> Vector:
    l = v.length
    if l < 1e-9:
        return Vector((0.0, 0.0, 1.0))
    return v * (1.0 / l)


def tangent_frame(t: Vector, up: Vector) -> tuple[Vector, Vector]:
    """Return two orthogonal unit vectors spanning the plane perpendicular to t."""
    t = nvec(t)
    ref = up if abs(t.dot(up)) < 0.92 else Vector((1.0, 0.0, 0.0))
    u = nvec(t.cross(ref))
    v = nvec(t.cross(u))
    return u, v


# ---------------------------------------------------------------------------
# Mesh accumulation
# ---------------------------------------------------------------------------


class MeshBuilder:
    def __init__(self) -> None:
        self.verts: list[Vector] = []
        self.normals: list[Vector] = []
        self.colors: list[tuple[float, float, float, float]] = []
        self.faces: list[tuple[int, ...]] = []
        self.face_uvs: list[list[tuple[float, float]]] = []
        self.mats: list[int] = []

    def vertex(self, pos: Vector, normal: Vector, color: tuple[float, float, float, float]) -> int:
        self.verts.append(pos.copy())
        self.normals.append(nvec(normal.copy()))
        self.colors.append(color)
        return len(self.verts) - 1

    def face(self, idxs: list[int], uvs: list[tuple[float, float]], mat: int) -> None:
        self.faces.append(tuple(idxs))
        self.face_uvs.append(uvs)
        self.mats.append(mat)


def add_tube(
    mb: MeshBuilder,
    points: list[Vector],
    radii: list[float],
    sides: int,
    species: str,
    height: float,
    cap_start: bool = False,
    cap_end: bool = False,
    flute_count: int = 0,
    flute_amp: float = 0.0,
    flute_phase: float = 0.0,
) -> None:
    """Add a tapered, optionally fluted branch/trunk tube."""
    assert len(points) == len(radii) >= 2
    up = Vector((0.0, 0.0, 1.0))
    ring_ids: list[list[int]] = []
    ring_v: list[float] = []
    arc = 0.0

    for i, p in enumerate(points):
        if i == 0:
            t = nvec(points[1] - points[0])
        elif i == len(points) - 1:
            t = nvec(points[-1] - points[-2])
        else:
            t = nvec(points[i + 1] - points[i - 1])
        if i > 0:
            arc += (points[i] - points[i - 1]).length
        u, v = tangent_frame(t, up)
        r = radii[i]

        # Taper slope for the surface normal.
        if i == 0:
            ds = (points[1] - points[0]).length
            dr = (radii[1] - radii[0]) / max(ds, 1e-6)
        elif i == len(points) - 1:
            ds = (points[-1] - points[-2]).length
            dr = (radii[-1] - radii[-2]) / max(ds, 1e-6)
        else:
            ds = (points[i + 1] - points[i - 1]).length
            dr = (radii[i + 1] - radii[i - 1]) / max(ds, 1e-6)

        ids: list[int] = []
        for j in range(sides):
            a = TAU * j / sides
            ca, sa = math.cos(a), math.sin(a)
            radial = u * ca + v * sa
            rr = r
            if flute_count:
                fade = 1.0 - clamp(p.z / max(0.75, height * 0.09), 0.0, 1.0)
                rr *= 1.0 + flute_amp * fade * math.cos(flute_count * a + flute_phase)
            pos = p + radial * rr
            normal = nvec(radial - t * dr)
            shade = bark_shade(species, pos.z, height, p.z)
            ids.append(mb.vertex(pos, normal, (shade, shade, shade, 1.0)))
        ring_ids.append(ids)
        ring_v.append(arc)

    for i in range(len(points) - 1):
        for j in range(sides):
            j2 = (j + 1) % sides
            uv0 = (j / sides, ring_v[i] / 1.4)
            uv1 = (j2 / sides, ring_v[i] / 1.4)
            uv2 = (j2 / sides, ring_v[i + 1] / 1.4)
            uv3 = (j / sides, ring_v[i + 1] / 1.4)
            mb.face(
                [ring_ids[i][j], ring_ids[i][j2], ring_ids[i + 1][j2], ring_ids[i + 1][j]],
                [uv0, uv1, uv2, uv3],
                0,
            )

    if cap_start:
        t0 = nvec(points[0] - points[1])
        ids = ring_ids[0]
        shade = bark_shade(species, points[0].z, height, points[0].z)
        c = mb.vertex(points[0], t0, (shade, shade, shade, 1.0))
        for j in range(sides):
            j2 = (j + 1) % sides
            mb.face(
                [c, ids[j2], ids[j]],
                [(0.5, 0.5), (j2 / sides, 0.0), (j / sides, 0.0)],
                0,
            )

    if cap_end:
        t1 = nvec(points[-1] - points[-2])
        ids = ring_ids[-1]
        shade = bark_shade(species, points[-1].z, height, points[-1].z)
        c = mb.vertex(points[-1], t1, (shade, shade, shade, 1.0))
        for j in range(sides):
            j2 = (j + 1) % sides
            mb.face(
                [c, ids[j], ids[j2]],
                [(0.5, 0.5), (j / sides, 0.0), (j2 / sides, 0.0)],
                0,
            )


def bark_shade(species: str, z: float, height: float, ring_z: float) -> float:
    """Bark vertex brightness: root AO plus birch base and lenticel bands."""
    base = 0.55 + 0.45 * clamp(z / max(height * 0.42, 1e-4), 0.0, 1.0)
    if species == "birch":
        # Dark, rough base where the silvery bark meets the ground.
        if z < 0.85:
            base *= 0.58 + 0.42 * smoothstep(0.0, 0.85, z)
        # Horizontal dark lenticel bands. Ring spacing makes these read as
        # broken striations rather than hard hoops.
        band = (ring_z / 0.19 + 0.41) % 1.0
        if band < 0.24:
            base *= 0.52 + 0.20 * (band / 0.24)
        elif band < 0.34:
            base *= 0.72
    return clamp(base, 0.2, 1.0)


def add_leaf_card(
    mb: MeshBuilder,
    center: Vector,
    normal: Vector,
    width: float,
    height: float,
    fold: float,
    sub_center: Vector,
    sub_radius: float,
    crown_radius: float,
    jitter: float,
    rng: RNG,
    tree_height: float,
    deep_card: bool = False,
) -> None:
    """Six-vertex V-folded leaf card with authored AO / sway / jitter."""
    n = nvec(normal)
    up = Vector((0.0, 0.0, 1.0))
    u, v = tangent_frame(n, up)
    # Random roll keeps cards from sharing an obvious plane.
    q = Quaternion(n, rng.uniform(0.0, TAU))
    u = nvec(q @ u)
    v = nvec(q @ v)

    hu = width * 0.5
    hv = height * 0.5
    corners = [
        center - u * hu + v * hv,  # A top-left
        center + v * hv,           # B top-centre
        center + u * hu + v * hv,  # C top-right
        center - u * hu - v * hv,  # D bottom-left
        center - v * hv,           # E bottom-centre
        center + u * hu - v * hv,  # F bottom-right
    ]
    corners[1] = corners[1] + n * fold
    corners[4] = corners[4] + n * fold

    # Spherical out-facing normals shared by the whole sub-crown.
    ids: list[int] = []
    for corner in corners:
        normal_out = nvec(corner - sub_center + up * 0.35)
        # AO: deep core -> 0.25, sunlit outer/upper shell -> 1.0.
        d = corner - sub_center
        radial = clamp(d.length / max(sub_radius, 1e-4), 0.0, 1.25) / 1.25
        upness = clamp((d.z / max(sub_radius, 1e-4)) * 0.55 + 0.5, 0.0, 1.0)
        t = clamp(0.62 * radial + 0.38 * upness, 0.0, 1.0)
        # Sunlit crown top, used both by the shell AO and the core cards.
        height_term = smoothstep(0.30, 0.95, corner.z / max(tree_height, 1e-4))
        if deep_card:
            # Deliberately buried cards carry the deep crown-core shade.
            ao = 0.25 + 0.30 * smoothstep(0.50, 1.0, t)
            ao = ao + (1.0 - ao) * 0.30 * height_term
        else:
            ao = 0.25 + 0.75 * smoothstep(0.16, 1.02, t)
            # Raise interior cards toward the sky-lit shell so the apex never
            # reads as a dark hole in an otherwise bright crown.
            ao = ao + (1.0 - ao) * 0.55 * height_term
        # Wind sway grows from the protected trunk core to the outer tips.
        axial = math.hypot(corner.x, corner.y)
        if deep_card:
            # Cards buried in the crown core are shielded from the breeze.
            sway = 0.15 + 0.15 * clamp(axial / max(crown_radius, 1e-4), 0.0, 1.0)
        else:
            sway = 0.15 + 0.85 * clamp(axial / max(crown_radius, 1e-4), 0.0, 1.0)
        ids.append(mb.vertex(corner, normal_out, (ao, sway, jitter, 1.0)))

    uvs = [(0.0, 1.0), (0.5, 1.0), (1.0, 1.0), (0.0, 0.0), (0.5, 0.0), (1.0, 0.0)]
    a, b, c, d, e, f = ids
    mb.face([a, b, e], [uvs[0], uvs[1], uvs[4]], 1)
    mb.face([a, e, d], [uvs[0], uvs[4], uvs[3]], 1)
    mb.face([b, c, f], [uvs[1], uvs[2], uvs[5]], 1)
    mb.face([b, f, e], [uvs[1], uvs[5], uvs[4]], 1)


# ---------------------------------------------------------------------------
# Branch helpers
# ---------------------------------------------------------------------------


def curved_branch(
    start: Vector,
    direction: Vector,
    length: float,
    segments: int,
    bend: Vector,
    rng: RNG,
    jitter: float,
) -> list[Vector]:
    """Sample a gently gnarled polyline from start along direction."""
    pts = [start.copy()]
    d = nvec(direction)
    step = length / segments
    p = start.copy()
    for i in range(segments):
        nudge = Vector(
            (
                rng.uniform(-jitter, jitter),
                rng.uniform(-jitter, jitter),
                rng.uniform(-jitter, jitter),
            )
        )
        d = nvec(d + bend * (step / max(length, 1e-4)) + nudge * 0.11)
        p = p + d * step
        pts.append(p.copy())
    return pts


def radii_taper(r0: float, r1: float, n: int, power: float = 1.0) -> list[float]:
    out = []
    for i in range(n):
        t = i / (n - 1)
        out.append(r0 + (r1 - r0) * (t ** power))
    return out


def pick_clusters(
    candidates: list[tuple[Vector, float]],
    count: int,
    min_dist: float,
    rng: RNG,
) -> list[tuple[Vector, float]]:
    """Greedy farthest-ish deterministic selection of sub-crown centres."""
    available = [(p.copy(), r) for p, r in candidates]
    if not available:
        return []
    first = available.pop(int(rng.rand() * len(available)))
    chosen = [first]
    while len(chosen) < count and available:
        best_i = 0
        best_score = -1.0
        for i, (p, r) in enumerate(available):
            dmin = min((p - c[0]).length for c in chosen)
            score = dmin + r * 0.15
            if score > best_score:
                best_score = score
                best_i = i
        p, r = available.pop(best_i)
        if best_score < min_dist and len(chosen) >= max(2, count - 1):
            break
        chosen.append((p, r))
    return chosen


def scatter_cards(
    mb: MeshBuilder,
    clusters: list[tuple[Vector, float]],
    card_count: int,
    width_range: tuple[float, float],
    height_range: tuple[float, float],
    crown_radius: float,
    rng: RNG,
    flatness: float,
    horizontal_bias: float,
    shell_bias: float,
    tree_height: float,
) -> None:
    for i in range(card_count):
        center, radius = clusters[i % len(clusters)]

        direction = rng.unit_vector()
        # Bias cards toward the sub-crown shell so the interior stays sparse
        # and real sky gaps survive between neighbouring clusters.
        bias = shell_bias
        # A sprinkle of interior cards fills the crown core so the baked AO
        # actually reaches its deep-shade end (0.25) inside every sub-crown.
        deep_card = rng.rand() < 0.12 and center.z < 0.78 * tree_height
        if deep_card:
            bias *= 0.10
        dist = radius * (bias + (1.0 - bias) * (rng.rand() ** 0.42))
        pos = center + Vector(
            (direction.x, direction.y, direction.z * flatness)
        ) * dist
        # Outward card normal with a little natural variation.
        out = nvec(pos - center)
        normal = nvec(out + rng.unit_vector() * 0.55)
        if horizontal_bias > 0.0:
            normal = nvec(
                normal * (1.0 - horizontal_bias)
                + Vector((0.0, 0.0, 1.0)) * horizontal_bias
            )

        width = rng.uniform(*width_range)
        height = rng.uniform(*height_range)
        fold = width * rng.uniform(0.12, 0.20)
        add_leaf_card(
            mb,
            pos,
            normal,
            width,
            height,
            fold,
            center,
            radius,
            crown_radius,
            rng.rand(),
            rng,
            tree_height,
            deep_card,
        )


def cover_tips(
    mb: MeshBuilder,
    tips: list[tuple[Vector, Vector]],
    width_range: tuple[float, float],
    height_range: tuple[float, float],
    crown_radius: float,
    rng: RNG,
    tree_height: float,
) -> int:
    """Layer three pitched cards around every woody endpoint."""
    for tip, direction in tips:
        width = rng.uniform(*width_range)
        height = rng.uniform(*height_range)
        center = tip + direction * width * 0.13
        for i in range(3):
            angle = i * TAU / 3
            normal = Vector((math.cos(angle), math.sin(angle), 0.42 if i == 0 else 0.72))
            add_leaf_card(
                mb, center, normal, width, height, width * 0.08,
                center, width * 0.5, crown_radius, rng.rand(), rng, tree_height,
            )
    return len(tips) * 3


# ---------------------------------------------------------------------------
# Species generators
# ---------------------------------------------------------------------------


def build_oak(seed: int) -> tuple[MeshBuilder, float, dict]:
    rng = RNG(seed)
    height = rng.uniform(8.5, 10.5)
    mb = MeshBuilder()
    trunk_top = rng.uniform(3.05, 3.65)
    root_r = rng.uniform(0.36, 0.385)
    up = Vector((0.0, 0.0, 1.0))

    # Gnarled, slightly leaning trunk with an exaggerated root buttress.
    lean_dir = rng.horizontal_angle()
    lean = rng.uniform(0.055, 0.10)
    phase = rng.uniform(0.0, TAU)
    zs = [0.0, 0.22, 0.55, trunk_top * 0.40, trunk_top * 0.68, trunk_top * 0.88, trunk_top]
    trunk_pts: list[Vector] = []
    for i, z in enumerate(zs):
        t = z / trunk_top
        off = lean * trunk_top * t * t
        wob = 0.055 * math.sin(t * 5.1 + phase) + 0.025 * math.sin(t * 11.0 + phase * 2.0)
        if z <= 0.0:
            trunk_pts.append(Vector((0.0, 0.0, 0.0)))
        else:
            trunk_pts.append(
                Vector(
                    (
                        lean_dir.x * off + wob * math.cos(phase),
                        lean_dir.y * off + wob * math.sin(phase),
                        z,
                    )
                )
            )
    trunk_radii = [
        root_r,
        root_r * 0.88,
        root_r * 0.70,
        root_r * 0.53,
        root_r * 0.38,
        root_r * 0.30,
        root_r * 0.24,
    ]
    add_tube(
        mb,
        trunk_pts,
        trunk_radii,
        10,
        "oak",
        height,
        cap_start=True,
        flute_count=5,
        flute_amp=0.12,
        flute_phase=phase,
    )

    def trunk_point(t: float) -> tuple[Vector, float]:
        ft = clamp(t, 0.0, 1.0) * (len(trunk_pts) - 1)
        i = min(int(ft), len(trunk_pts) - 2)
        f = ft - i
        p = trunk_pts[i].lerp(trunk_pts[i + 1], f)
        r = trunk_radii[i] * (1.0 - f) + trunk_radii[i + 1] * f
        return p, r

    primary_count = rng.randint(4, 6)
    tips: list[tuple[Vector, Vector]] = []
    for k in range(primary_count):
        ang = TAU * k / primary_count + rng.uniform(-0.35, 0.35)
        outward = Vector((math.cos(ang), math.sin(ang), 0.0))
        base_t = rng.uniform(0.66, 0.96)
        start, br = trunk_point(base_t)
        start = start + outward * br * 0.25
        elev = math.radians(rng.uniform(49.0, 68.0))
        d = nvec(outward * math.cos(elev) + up * math.sin(elev))
        length = rng.uniform(0.42, 0.52) * height
        bend = nvec(outward * rng.uniform(0.2, 0.8) + up * rng.uniform(-0.05, 0.35))
        pts = curved_branch(start, d, length, 4, bend, rng, 0.35)
        radii = radii_taper(br * 0.82, 0.055, len(pts), 1.15)
        add_tube(mb, pts, radii, 7, "oak", height, cap_end=True, flute_count=0)
        tip_dir = nvec(pts[-1] - pts[-2])
        tips.append((pts[-1], tip_dir))

        # 2-3 crooked secondary limbs per primary.
        sec_count = rng.randint(2, 3)
        for s in range(sec_count):
            st = rng.uniform(0.38, 0.78)
            si = int(st * (len(pts) - 1))
            sf = st * (len(pts) - 1) - si
            s_start = pts[si].lerp(pts[si + 1], sf)
            s_r = radii[si] * (1.0 - sf) + radii[si + 1] * sf
            sa = ang + rng.uniform(-1.15, 1.15)
            s_out = Vector((math.cos(sa), math.sin(sa), 0.0))
            selev = math.radians(rng.uniform(18.0, 50.0))
            sd = nvec(s_out * math.cos(selev) + up * math.sin(selev))
            slen = length * rng.uniform(0.38, 0.60)
            spts = curved_branch(
                s_start,
                sd,
                slen,
                3,
                nvec(s_out * 0.7 + up * rng.uniform(-0.15, 0.35)),
                rng,
                0.42,
            )
            sr = radii_taper(s_r * 0.62, 0.028, len(spts), 1.1)
            add_tube(mb, spts, sr, 5, "oak", height, cap_end=True)
            stipdir = nvec(spts[-1] - spts[-2])
            tips.append((spts[-1], stipdir))

            # Twig tips extend the silhouette one more order.
            twig_count = rng.randint(1, 2)
            for tw in range(twig_count):
                tt = rng.uniform(0.55, 0.9)
                ti = int(tt * (len(spts) - 1))
                tf = tt * (len(spts) - 1) - ti
                t_start = spts[ti].lerp(spts[ti + 1], tf)
                t_r = sr[ti] * (1.0 - tf) + sr[ti + 1] * tf
                ta = sa + rng.uniform(-1.0, 1.0)
                t_out = Vector((math.cos(ta), math.sin(ta), 0.0))
                te = math.radians(rng.uniform(10.0, 45.0))
                td = nvec(t_out * math.cos(te) + up * math.sin(te))
                tlen = slen * rng.uniform(0.30, 0.52)
                tpts = curved_branch(
                    t_start,
                    td,
                    tlen,
                    2,
                    nvec(t_out * 0.6 + up * rng.uniform(0.05, 0.3)),
                    rng,
                    0.4,
                )
                tr = radii_taper(max(t_r * 0.65, 0.014), 0.012, len(tpts), 1.0)
                add_tube(mb, tpts, tr, 4, "oak", height, cap_end=False)
                tdir = nvec(tpts[-1] - tpts[-2])
                tips.append((tpts[-1], tdir))

    # Billowing outer lobes surround a higher crown on the central fork.
    cluster_count = rng.randint(5, 7)
    cluster_candidates = []
    for p, _ in tips:
        cluster_candidates.append((p + up * rng.uniform(0.15, 0.5), rng.uniform(1.15, 1.75)))
    clusters = pick_clusters(cluster_candidates, cluster_count, 1.25, rng)
    leader_tip = trunk_pts[-1] + lean_dir * 0.65
    leader_tip.z = height * 0.84
    leader = [
        trunk_pts[-1],
        trunk_pts[-1].lerp(leader_tip, 0.46) - lean_dir * 0.20,
        trunk_pts[-1].lerp(leader_tip, 0.77),
        leader_tip,
    ]
    add_tube(mb, leader, [root_r * 0.22, 0.062, 0.038, 0.013], 6, "oak", height, cap_end=True)
    tips.append((leader_tip, up))
    clusters.extend([
        (leader_tip + up * 0.40, 1.0),
        (leader[-2] + up * 0.25, 1.30),
    ])

    crown_max = max(math.hypot(p.x, p.y) for p, _ in clusters)
    crown_radius = crown_max + max(r for _, r in clusters) * 0.8
    card_count = rng.randint(350, 380)
    width_range = (0.85, 1.18)
    height_range = (0.65, 0.92)
    tip_cards = cover_tips(mb, tips, width_range, height_range, crown_radius, rng, height)
    scatter_cards(
        mb,
        clusters,
        card_count - tip_cards,
        width_range,
        height_range,
        crown_radius,
        rng,
        flatness=0.90,
        horizontal_bias=0.0,
        shell_bias=0.22,
        tree_height=height,
    )

    stats = {
        "species": "oak",
        "seed": seed,
        "height": height,
        "clusters": len(clusters),
        "cards": card_count,
        "root_r": root_r,
    }
    return mb, height, stats


def build_pine(seed: int, *, spruce: bool) -> tuple[MeshBuilder, float, dict]:
    rng = RNG(seed)
    height = rng.uniform(11.5, 13.5) if not spruce else rng.uniform(11.0, 14.0)
    mb = MeshBuilder()
    root_r = rng.uniform(0.285, 0.325)
    up = Vector((0.0, 0.0, 1.0))
    lean_dir = rng.horizontal_angle()
    phase = rng.uniform(0.0, TAU)

    # Spruce keeps a straight leader. Scots pine exposes a sinuous bole.
    n_trunk = 9
    trunk_pts: list[Vector] = []
    trunk_radii: list[float] = []
    for i in range(n_trunk):
        t = i / (n_trunk - 1)
        z = height * t * 0.96
        bend = (0.025 if spruce else 0.063) * height * (t ** 1.7)
        wob = 0.10 * math.sin(t * 3.6 + phase) * height * 0.08
        if z <= 0.0:
            trunk_pts.append(Vector((0.0, 0.0, 0.0)))
        else:
            trunk_pts.append(
                Vector(
                    (
                        lean_dir.x * bend + wob * math.cos(phase + 1.3),
                        lean_dir.y * bend + wob * math.sin(phase + 1.3),
                        z,
                    )
                )
            )
        trunk_radii.append(root_r * (1.0 - 0.96 * (t ** 0.78)))
    add_tube(
        mb,
        trunk_pts,
        trunk_radii,
        9,
        "pine",
        height,
        cap_start=True,
        flute_count=0,
    )

    def trunk_point(t: float) -> tuple[Vector, float]:
        ft = clamp(t, 0.0, 1.0) * (len(trunk_pts) - 1)
        i = min(int(ft), len(trunk_pts) - 2)
        f = ft - i
        return (
            trunk_pts[i].lerp(trunk_pts[i + 1], f),
            trunk_radii[i] * (1.0 - f) + trunk_radii[i + 1] * f,
        )

    bare_frac = rng.uniform(0.22, 0.25) if spruce else rng.uniform(0.58, 0.64)
    tier_count = 8 if spruce else 6
    clusters: list[tuple[Vector, float]] = []
    tips = [(trunk_pts[-1], up)]
    for tier in range(tier_count):
        fraction = tier / (tier_count - 1)
        tier_height = bare_frac + (0.95 - bare_frac) * fraction
        bough_count = (5 if tier < 4 else 4) if spruce else 4
        base_angle = phase + tier * 1.17
        for bough in range(bough_count):
            angle = base_angle + TAU * bough / bough_count + rng.uniform(-0.23, 0.23)
            outward = Vector((math.cos(angle), math.sin(angle), 0.0))
            start, trunk_radius = trunk_point(tier_height + rng.uniform(-0.018, 0.018))
            if spruce:
                length = height * (0.025 + 0.235 * (1.0 - fraction)) * rng.uniform(0.80, 1.12)
                rise = rng.uniform(0.02, 0.18)
                bend = outward * 0.28 - up * 0.60
                radius = 0.30 + 0.37 * (1.0 - fraction)
            else:
                # Stagger rounded bough clusters through the whole upper crown.
                length = height * (0.05 + 0.20 * math.sin(math.pi * (0.20 + fraction * 0.75)))
                length *= rng.uniform(0.65, 1.15)
                rise = rng.uniform(0.20, 0.55)
                bend = outward * 0.25 + up * rng.uniform(-0.30, 0.30)
                radius = rng.uniform(0.53, 0.85)
            points = curved_branch(start, outward + up * rise, length, 3, bend, rng, 0.28)
            end = points[-1]
            tip_direction = nvec(end - points[-2])
            # End the wood inside the needle volume, where alpha cutouts
            # cannot expose a long orange tip beyond the crown.
            points[-1] = points[-2].lerp(end, 0.58)
            radii = radii_taper(trunk_radius * 0.62, 0.008, len(points), 1.2)
            add_tube(mb, points, radii, 5, "pine", height, cap_end=True)
            tips.append((points[-1], tip_direction))
            clusters.append((end, radius))
            clusters.append((points[1].lerp(points[2], 0.35), radius * 0.88))

    clusters.append((trunk_pts[-1] + up * 0.16, 0.29))
    crown_radius = max(math.hypot(p.x, p.y) + r for p, r in clusters)
    card_count = 435 if spruce else 405
    width_range = (0.82, 1.22) if spruce else (0.88, 1.30)
    height_range = (0.73, 1.06) if spruce else (0.73, 1.05)
    tip_cards = cover_tips(mb, tips, width_range, height_range, crown_radius, rng, height)
    scatter_cards(
        mb, clusters, card_count - tip_cards, width_range, height_range,
        crown_radius, rng, flatness=0.78 if spruce else 1.08,
        horizontal_bias=0.18, shell_bias=0.15, tree_height=height,
    )

    stats = {
        "species": "pine",
        "seed": seed,
        "height": height,
        "clusters": len(clusters),
        "cards": card_count,
        "root_r": root_r,
        "bare_frac": bare_frac,
    }
    return mb, height, stats


def build_birch(seed: int) -> tuple[MeshBuilder, float, dict]:
    rng = RNG(seed)
    height = rng.uniform(8.5, 10.5)
    mb = MeshBuilder()
    root_r = rng.uniform(0.16, 0.185)
    up = Vector((0.0, 0.0, 1.0))
    lean_dir = rng.horizontal_angle()
    phase = rng.uniform(0.0, TAU)

    # Slender, graceful, slightly arching white bole.
    n_trunk = 16
    trunk_pts: list[Vector] = []
    trunk_radii: list[float] = []
    top_t = 0.93
    for i in range(n_trunk):
        t = (i / (n_trunk - 1)) * top_t
        z = height * t
        bend = 0.085 * height * (t ** 1.55)
        wob = 0.045 * math.sin(t * 4.2 + phase) * height * 0.09
        if z <= 0.0:
            trunk_pts.append(Vector((0.0, 0.0, 0.0)))
        else:
            trunk_pts.append(
                Vector(
                    (
                        lean_dir.x * bend + wob * math.cos(phase),
                        lean_dir.y * bend + wob * math.sin(phase),
                        z,
                    )
                )
            )
        trunk_radii.append(root_r * (1.0 - 0.80 * (t ** 0.72)))
    trunk_radii[-1] = max(0.028, trunk_radii[-1])
    add_tube(
        mb,
        trunk_pts,
        trunk_radii,
        9,
        "birch",
        height,
        cap_start=True,
        flute_count=4,
        flute_amp=0.10,
        flute_phase=phase,
    )

    def trunk_point(t: float) -> tuple[Vector, float]:
        ft = clamp(t, 0.0, 1.0) * (len(trunk_pts) - 1)
        i = min(int(ft), len(trunk_pts) - 2)
        f = ft - i
        return (
            trunk_pts[i].lerp(trunk_pts[i + 1], f),
            trunk_radii[i] * (1.0 - f) + trunk_radii[i + 1] * f,
        )

    branch_count = rng.randint(6, 9)
    tips = [(trunk_pts[-1], up)]
    branch_ends: list[tuple[Vector, float]] = []
    for k in range(branch_count):
        ang = TAU * k / branch_count + rng.uniform(-0.3, 0.3)
        outward = Vector((math.cos(ang), math.sin(ang), 0.0))
        base_t = rng.uniform(0.32, 0.88)
        start, br = trunk_point(base_t)
        start = start + outward * br * 0.2
        elev = math.radians(rng.uniform(38.0, 66.0))
        d = nvec(outward * math.cos(elev) + up * math.sin(elev))
        length = height * rng.uniform(0.33, 0.47)
        # Ascending near the trunk, then drooping at the tips.
        pts = [start.copy()]
        p = start.copy()
        dir_cur = d.copy()
        for i in range(4):
            rel = (i + 0.5) / 4
            droop = -1.15 * (rel ** 1.6)
            target = nvec(outward * (1.0 - 0.15 * rel) + up * (math.sin(elev) + droop))
            dir_cur = nvec(dir_cur.lerp(target, 0.55) + rng.unit_vector() * 0.07)
            p = p + dir_cur * (length / 4)
            pts.append(p.copy())
        radii = radii_taper(max(0.030, br * rng.uniform(0.50, 0.68)), 0.010, len(pts), 1.1)
        add_tube(mb, pts, radii, 6, "birch", height, cap_end=True)
        tipdir = nvec(pts[-1] - pts[-2])
        end = pts[-1] + tipdir * 0.18
        tips.append((pts[-1], tipdir))
        branch_ends.append((end, rng.uniform(0.85, 1.25)))

        # Delicate drooping twiglets.
        for tw in range(rng.randint(2, 3)):
            tt = rng.uniform(0.5, 0.82)
            ti = int(tt * (len(pts) - 1))
            tf = tt * (len(pts) - 1) - ti
            t_start = pts[ti].lerp(pts[ti + 1], tf)
            t_r = radii[ti] * (1.0 - tf) + radii[ti + 1] * tf
            ta = ang + rng.uniform(-1.1, 1.1)
            t_out = Vector((math.cos(ta), math.sin(ta), 0.0))
            tpts = [t_start.copy()]
            tp = t_start.copy()
            td = nvec(t_out * 0.85 + up * 0.35)
            for i in range(3):
                rel = (i + 0.5) / 3
                target = nvec(t_out * (1.0 - 0.1 * rel) + up * (0.25 - 1.2 * rel * rel))
                td = nvec(td.lerp(target, 0.6) + rng.unit_vector() * 0.05)
                tp = tp + td * (length * 0.30 / 3)
                tpts.append(tp.copy())
            tradii = radii_taper(max(0.012, t_r * 0.55), 0.008, len(tpts), 1.0)
            add_tube(mb, tpts, tradii, 5, "birch", height, cap_end=False)
            tdir = nvec(tpts[-1] - tpts[-2])
            tips.append((tpts[-1], tdir))

    # Airy, feathery lobes: 7-9 small separated sub-crowns.
    cluster_count = rng.randint(7, 9)
    candidates = [(p + up * rng.uniform(-0.1, 0.22), r) for p, r in branch_ends]
    candidates += [(p - up * 0.32, rng.uniform(0.60, 0.94)) for p, _ in tips]
    # A small tuft at the leader hides the bare white trunk tip and gives the
    # birch its characteristic fine, tapering crown apex.
    crown_apex = (trunk_pts[-1] + up * rng.uniform(0.05, 0.18), rng.uniform(0.55, 0.78))
    clusters = [crown_apex] + pick_clusters(candidates, max(1, cluster_count - 1), 0.9, rng)
    clusters = [(p, min(r, 1.35)) for p, r in clusters]
    crown_max = max(math.hypot(p.x, p.y) for p, _ in clusters)
    crown_radius = crown_max + max(r for _, r in clusters) * 0.9
    card_count = rng.randint(280, 310)
    width_range = (0.78, 1.08)
    height_range = (0.70, 1.02)
    tip_cards = cover_tips(mb, tips, width_range, height_range, crown_radius, rng, height)
    scatter_cards(
        mb,
        clusters,
        card_count - tip_cards,
        width_range,
        height_range,
        crown_radius,
        rng,
        flatness=1.22,
        horizontal_bias=0.08,
        shell_bias=0.30,
        tree_height=height,
    )

    stats = {
        "species": "birch",
        "seed": seed,
        "height": height,
        "clusters": len(clusters),
        "cards": card_count,
        "root_r": root_r,
    }
    return mb, height, stats


# ---------------------------------------------------------------------------
# Blender object creation + glTF export
# ---------------------------------------------------------------------------

BARK_COLORS = {
    "oak": (0.155, 0.090, 0.052, 1.0),
    "pine": (0.285, 0.125, 0.058, 1.0),
    "birch": (0.735, 0.725, 0.665, 1.0),
}
FOLIAGE_COLORS = {
    "oak": (0.075, 0.140, 0.042, 1.0),
    "pine": (0.042, 0.100, 0.040, 1.0),
    "birch": (0.120, 0.195, 0.065, 1.0),
}


def make_material(name: str, color: tuple[float, float, float, float], roughness: float, two_sided: bool) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.use_backface_culling = not two_sided
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = roughness
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.25
    # Multiply the authored vertex colour into the base so Blender previews and
    # any MATERIAL-mode glTF export both carry the baked shading.
    attr = nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "Color"
    attr.location = (-420, 160)
    mix = nodes.new("ShaderNodeMixRGB")
    mix.blend_type = "MULTIPLY"
    mix.inputs[0].default_value = 1.0
    mix.inputs[1].default_value = color
    mix.location = (-220, 220)
    links.new(attr.outputs["Color"], mix.inputs[2])
    links.new(mix.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


def create_object(name: str, mb: MeshBuilder, species: str, target_height: float) -> tuple[bpy.types.Object, dict]:
    # Normalise the finished silhouette to the requested species height.
    max_z = max(v.z for v in mb.verts)
    scale = target_height / max_z if max_z > 1e-6 else 1.0
    for v in mb.verts:
        v *= scale

    mesh = bpy.data.meshes.new(name + "Mesh")
    mesh.from_pydata([tuple(v) for v in mb.verts], [], [list(f) for f in mb.faces])
    mesh.update()

    bark = make_material("Bark", BARK_COLORS[species], 0.92, False)
    foliage = make_material("Foliage", FOLIAGE_COLORS[species], 0.86, True)
    mesh.materials.append(bark)
    mesh.materials.append(foliage)

    for poly, mat_index in zip(mesh.polygons, mb.mats):
        poly.material_index = mat_index
        poly.use_smooth = True

    uv_layer = mesh.uv_layers.new(name="UVMap")
    flat_uvs = []
    for uvs in mb.face_uvs:
        flat_uvs.extend(uvs)
    for i, uv in enumerate(flat_uvs):
        uv_layer.data[i].uv = uv

    color_attr = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="POINT")
    for i, c in enumerate(mb.colors):
        color_attr.data[i].color = c
    mesh.color_attributes.active_color = color_attr
    mesh.color_attributes.render_color_index = 0

    # Custom split normals: per-loop normals from the authored per-vertex data.
    loop_normals = [tuple(mb.normals[loop.vertex_index]) for loop in mesh.loops]
    mesh.normals_split_custom_set(loop_normals)
    mesh.update()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = (0.0, 0.0, 0.0)

    mesh.calc_loop_triangles()
    tris = len(mesh.loop_triangles)
    xs = [v.x for v in mb.verts]
    ys = [v.y for v in mb.verts]
    zs = [v.z for v in mb.verts]
    info = {
        "triangles": tris,
        "verts": len(mb.verts),
        "faces": len(mb.faces),
        "height_final": max(zs),
        "width": max(xs) - min(xs),
        "depth": max(ys) - min(ys),
        "scale": scale,
        "materials": [m.name for m in mesh.materials],
    }
    return obj, info


def export_glb(obj: bpy.types.Object, path: str) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_normals=True,
        export_texcoords=True,
        export_vertex_color="ACTIVE",
        export_all_vertex_colors=False,
        export_materials="EXPORT",
        export_cameras=False,
        export_lights=False,
        export_extras=False,
    )


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    jobs = [
        ("oak_0", "oak", 1101),
        ("oak_1", "oak", 1102),
        ("oak_2", "oak", 1103),
        ("pine_0", "pine", 2201),
        ("pine_1", "pine", 2202),
        ("pine_2", "pine", 2203),
        ("birch_0", "birch", 3301),
        ("birch_1", "birch", 3302),
        ("birch_2", "birch", 3303),
    ]
    builders = {"oak": build_oak, "birch": build_birch}
    summary = []

    for name, species, seed in jobs:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        if species == "pine":
            mb, target, stats = build_pine(seed, spruce=name != "pine_2")
        else:
            mb, target, stats = builders[species](seed)
        obj, info = create_object("TreeMesh", mb, species, target)
        path = os.path.join(OUT_DIR, name + ".glb")
        export_glb(obj, path)
        size = os.path.getsize(path)
        summary.append((name, species, stats, info, size))
        print(
            f"[tree] {name}.glb  species={species}  seed={seed}  "
            f"tris={info['triangles']}  verts={info['verts']}  "
            f"h={info['height_final']:.2f}m  scale={info['scale']:.3f}  clusters={stats['clusters']}  "
            f"cards={stats['cards']}  size={size} bytes"
        )

    print("\n=== tree generation summary ===")
    for name, species, stats, info, size in summary:
        print(
            f"{name:8s} {species:5s} tris={info['triangles']:4d} "
            f"verts={info['verts']:4d} h={info['height_final']:.2f} "
            f"w={info['width']:.2f} d={info['depth']:.2f} "
            f"mats={info['materials']} size={size}"
        )


if __name__ == "__main__":
    main()
