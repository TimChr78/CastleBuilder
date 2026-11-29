#!/usr/bin/env python3
"""Build the five Keepwright granite outcrops with Blender 5.3.0.

Run with blender --background --python assets-src/generators/generate_cliffs.py.
Dimensions are East/West, North/South, and up in Blender metres. The glTF
exporter converts them to Godot's Y-up basis.
"""

from math import cos, pi, sin, sqrt, tau
from pathlib import Path
from random import Random
import tomllib

import bpy
from mathutils import Vector, noise
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "game/assets/models/cliffs"
SEGMENTS = 54

# Footprint, crown height, summit drift, and (height fraction, radial scale)
# beds. Short returns beneath projecting lips form the undercut strata.
PROFILES = (
    (3.05, 2.45, 2.25, (0.24, 0.16), (
        (0, 1), (.23, .97), (.27, .86), (.49, .84), (.53, .76),
        (.75, .76), (.79, .70), (1, .66),
    )),
    (1.95, 1.80, 5.70, (-0.49, -.26), (
        (0, 1), (.21, .96), (.25, .91), (.45, .91), (.50, .94),
        (.72, .82), (.77, .84), (.92, .75), (1, .54),
    )),
    (2.60, 2.30, 2.95, (0.54, -.12), (
        (0, .80), (.26, .76), (.40, .73), (.48, 1), (.56, .99),
        (.72, .94), (.77, .83), (1, .71),
    )),
    (2.55, 1.95, 4.25, (1.12, .70), (
        (0, 1), (.21, .89), (.26, .86), (.46, .76), (.51, .79),
        (.73, .57), (.78, .54), (1, .31),
    )),
    (3.45, 2.85, 4.60, (-.38, -.36), (
        (0, 1), (.19, .99), (.23, .88), (.43, .87), (.47, .91),
        (.65, .86), (.70, .73), (.88, .72), (1, .61),
    )),
)


def mix(a, b, t):
    return a + (b - a) * t


def clamp(value):
    return max(0.0, min(1.0, value))


def fracture(point):
    # F2-F1 approaches zero at each cellular bisector. Shearing the domain
    # creates oblique cleavage, and the thin recessed seams retain crisp lips.
    x, y, z = point
    domain = Vector((x * .78 + z * .29, y * .84 - z * .20, z * .46))
    distances, _ = noise.voronoi(domain)
    seam = 1.0 - clamp((distances[1] - distances[0]) / .18)
    planes = min(distances[0], .80) * .17 - seam * .15
    grains = noise.noise(Vector(point) * 2.8) * .058
    grains += noise.noise(Vector(point) * 6.3) * .025
    return planes + grains, seam


def sculpt(variant):
    rng = Random(4900 + variant)
    half_x, half_y, height, drift, beds = PROFILES[variant]
    phase = rng.uniform(0, tau)
    offset = Vector(tuple(rng.uniform(-40, 40) for _ in range(3)))
    dip_x, dip_y = rng.uniform(-.09, .09), rng.uniform(-.09, .09)

    # Interpolate along straight faces of a hand-cut perimeter. Uneven sample
    # spacing breaks repeated diagonal triangulation patterns along the beds.
    corners = []
    for side in range(9):
        angle = phase + tau * side / 9 + rng.uniform(-.13, .13)
        reach = rng.uniform(.84, 1.12)
        corners.append(Vector((cos(angle) * reach, sin(angle) * reach)))
    perimeter = []
    for side, corner in enumerate(corners):
        for segment in range(6):
            fraction = (segment + rng.uniform(-.23, .23)) / 6 if segment else 0
            perimeter.append(corner.lerp(corners[(side + 1) % 9], fraction))

    vertices, seams, triangles = [], [], []

    def add(x, y, z, seam=0.0):
        vertices.append((x, y, z))
        seams.append(seam)

    def stitch(lower, upper):
        for index in range(SEGMENTS):
            next_index = (index + 1) % SEGMENTS
            a, b = lower + index, lower + next_index
            c, d = upper + index, upper + next_index
            if (lower // SEGMENTS + index) % 2:
                triangles.extend(((a, b, c), (b, d, c)))
            else:
                triangles.extend(((a, b, d), (a, d, c)))

    levels = [(0, beds[0][1] * 1.025, -.25), (0, beds[0][1], 0)]
    for (start, inner), (end, outer) in zip(beds, beds[1:]):
        steps = 3 if end - start > .14 else 1
        for step in range(1, steps + 1):
            t = mix(start, end, step / steps)
            levels.append((t, mix(inner, outer, step / steps), t * height))

    for row, (t, radius, z) in enumerate(levels):
        for px, py in perimeter:
            # Vary the depth of each slab along strike, preserving the steep
            # walls and the designated crest drift of each variant.
            reach = radius * (1 + t * (.15 * px - .10 * py))
            x = px * half_x * reach + drift[0] * t
            y = py * half_y * reach + drift[1] * t
            relief, seam = fracture(Vector((x, y, z)) + offset)
            burial_blend = clamp(z / .35)
            add(x + px * relief * burial_blend, y + py * relief * burial_blend,
                z + (dip_x * x + dip_y * y) * burial_blend, seam * burial_blend)
        if row:
            stitch((row - 1) * SEGMENTS, row * SEGMENTS)

    # Fracture the cap on the same cellular field as the side walls. A shallow
    # crown bevel leaves broad shelves between the recessed joints.
    rim = vertices[-SEGMENTS:]
    for fraction in (.79, .56, .34, .15):
        lower = len(vertices) - SEGMENTS
        for rx, ry, rz in rim:
            x, y = mix(drift[0], rx, fraction), mix(drift[1], ry, fraction)
            relief, seam = fracture(Vector((x, y, height)) + offset)
            z = height + (rz - height) * fraction
            z += clamp((1 - fraction) * 5) * (.12 + relief)
            add(x, y, z, seam)
        stitch(lower, lower + SEGMENTS)
    top = len(vertices)
    add(*drift, height + .12)
    bottom = len(vertices)
    add(0, 0, -.25)
    for index in range(SEGMENTS):
        next_index = (index + 1) % SEGMENTS
        triangles.append((top - SEGMENTS + index, top - SEGMENTS + next_index, top))
        triangles.append((next_index, index, bottom))

    # Keep the authored runtime footprint and datum even after relief and dip.
    x_min, y_min, _ = map(min, zip(*vertices))
    x_max, y_max, z_max = map(max, zip(*vertices))
    vertices = [
        (half_x * (2 * (x - x_min) / (x_max - x_min) - 1),
         half_y * (2 * (y - y_min) / (y_max - y_min) - 1),
         z * height / z_max if z > 0 else z)
        for x, y, z in vertices
    ]
    return vertices, seams, triangles


def bake_ao(mesh, vertices, seams, triangles, height):
    tree = BVHTree.FromPolygons(vertices, triangles, all_triangles=True)
    color = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
    golden_angle = pi * (3 - sqrt(5))
    samples = 24
    values = []

    for vertex, seam in zip(mesh.vertices, seams):
        normal = vertex.normal
        tangent = normal.orthogonal().normalized()
        bitangent = normal.cross(tangent)
        origin = vertex.co + normal * .009
        occlusion = 0.0
        for sample in range(samples):
            radius = sqrt((sample + .5) / samples)
            angle = sample * golden_angle
            direction = (tangent * (radius * cos(angle)) + bitangent * (radius * sin(angle))
                         + normal * sqrt(1 - radius * radius))
            _, _, _, distance = tree.ray_cast(origin, direction, 1.3)
            if distance is not None:
                occlusion += 1.0 - distance / 1.3

        height_shade = .17 * (1 - clamp(vertex.co.z / height))
        underside = .24 * max(0.0, -normal.z)
        ao = max(.48, 1 - height_shade - underside - seam * .13 - occlusion / samples * .66)
        values.append((ao, ao, ao, 1.0))

    for loop in mesh.loops:
        color.data[loop.index].color = values[loop.vertex_index]
    mesh.color_attributes.active_color = color


def main():
    with (ROOT / "tools/versions.toml").open("rb") as source:
        expected = tomllib.load(source)["blender"]["version"]
    if ".".join(map(str, bpy.app.version)) != expected:
        raise RuntimeError(f"Keepwright pins Blender {expected}; found {bpy.app.version_string}")

    bpy.ops.wm.read_factory_settings(use_empty=True)
    OUTPUT.mkdir(parents=True, exist_ok=True)
    material = bpy.data.materials.new("CliffRock")

    for variant, profile in enumerate(PROFILES):
        name = f"cliff_{variant}"
        vertices, seams, triangles = sculpt(variant)
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(vertices, [], triangles, shade_flat=False)
        mesh.update()
        mesh.set_sharp_from_angle(angle=pi / 4)
        bake_ao(mesh, vertices, seams, triangles, profile[2])
        mesh.materials.append(material)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj

        path = OUTPUT / f"{name}.glb"
        result = bpy.ops.export_scene.gltf(
            filepath=str(path), export_format="GLB", use_selection=True,
            export_yup=True, export_normals=True, export_attributes=True,
            export_vertex_color="ACTIVE", export_materials="EXPORT",
        )
        if result != {"FINISHED"}:
            raise RuntimeError(f"Could not export {path}")
        print(f"{name}: {len(triangles)} triangles, {path.stat().st_size} bytes")
        bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.meshes.remove(mesh)


if __name__ == "__main__":
    main()
