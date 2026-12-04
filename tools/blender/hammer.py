"""Builds the Norse hammer of the Hammer Cricket logo (issue #8) and exports
it as glTF binary.

A Thor-like war hammer, original design: a steel head flaring out towards
its two striking faces, each end ringed with a raised gold band, with a
glowing thurisaz rune (the rune of Thor) on its front; a steel collar, a
short handle wrapped in a leather strap, and a steel pommel with a ring and
a leather wrist loop.

Run (from the repo root):
    blender -b --factory-startup --python tools/blender/hammer.py -- games/hammer_cricket/hammer.glb

Units are metres. The head lies along X, the handle points down (-Z), the
front of the head looks towards Blender -Y, which is +Z (towards the logo
camera) in Godot. Origin at the middle of the whole hammer, so that it
sways around its centre when it floats in the logo.
"""
import math
import sys

import bmesh
import bpy

# Head: lofted rounded rectangles along X.
HEAD_HALF_LENGTH = 0.078
HEAD_HALF_DEPTH = 0.029     # Y, at the middle
HEAD_HALF_HEIGHT = 0.034    # Z, at the middle
HEAD_FLARE = 0.24           # extra size at the faces
HEAD_CHAMFER = 0.0045       # chamfer of the striking faces
HEAD_SUPERELLIPSE = 5.0     # cross-section roundness (2 = ellipse)
BAND_CENTRE = 0.060         # |x| of the middle of each gold band
BAND_HALF_WIDTH = 0.0055
BAND_RAISE = 0.0035

COLLAR_RADIUS = 0.0165
COLLAR_HEIGHT = 0.013
HANDLE_RADIUS = 0.0118
HANDLE_LENGTH = 0.105
WRAP_PITCH = 0.0115         # leather strap: one turn every WRAP_PITCH
WRAP_DEPTH = 0.0016
POMMEL_RADIUS = 0.0155

# Thurisaz rune on the front of the head: strokes (x0, z0, x1, z1).
RUNE_STROKES = [
    (-0.009, -0.022, -0.009, 0.022),
    (-0.009, 0.011, 0.009, 0.0),
    (0.009, 0.0, -0.009, -0.011),
]
RUNE_WIDTH = 0.0042
RUNE_RAISE = 0.0022

STEEL = (0.60, 0.62, 0.66, 1.0)
STEEL_EMISSION = (0.035, 0.038, 0.045, 1.0)
GOLD = (1.0, 0.74, 0.18, 1.0)
GOLD_EMISSION = (0.13, 0.08, 0.012, 1.0)
LEATHER = (0.30, 0.15, 0.065, 1.0)
RUNE = (0.55, 0.85, 1.0, 1.0)
RUNE_EMISSION = (0.35, 0.75, 1.0, 1.0)


def material(name, color, metallic, roughness, emission=None, strength=1.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission:
        # The logo scene is dark: a faint glow keeps the metal readable
        # (exported as the glTF emissive factor).
        bsdf.inputs["Emission Color"].default_value = emission
        bsdf.inputs["Emission Strength"].default_value = strength
    return mat


def link(name, bm, mats):
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for mat in mats:
        obj.data.materials.append(mat)
    for p in obj.data.polygons:
        p.use_smooth = True
    return obj


def superellipse(t, a, b, n=HEAD_SUPERELLIPSE):
    """Point of a superellipse of half axes a (Y) and b (Z) at angle t."""
    c, s = math.cos(t), math.sin(t)
    return (a * math.copysign(abs(c) ** (2.0 / n), c),
            b * math.copysign(abs(s) ** (2.0 / n), s))


def head_scale(x):
    """Section scale at x: flares towards the faces, with the raised bands."""
    u = abs(x) / HEAD_HALF_LENGTH
    scale = 1.0 + HEAD_FLARE * u ** 2.2
    d = abs(abs(x) - BAND_CENTRE)
    if d < BAND_HALF_WIDTH:
        # Rounded band profile.
        scale += BAND_RAISE / HEAD_HALF_DEPTH * math.cos(d / BAND_HALF_WIDTH * math.pi / 2) ** 0.35
    return scale


def build_head(steel, gold):
    """Head along X, centred on the origin. Material 0 steel, 1 gold."""
    seg = 64
    xs = []
    n = 60
    for i in range(n + 1):
        xs.append(-HEAD_HALF_LENGTH + 2 * HEAD_HALF_LENGTH * i / n)
    # Extra columns at the band edges keep them crisp.
    for c in (-BAND_CENTRE, BAND_CENTRE):
        for e in (-BAND_HALF_WIDTH, BAND_HALF_WIDTH):
            xs.append(c + e)
    xs = sorted(set(round(x, 6) for x in xs))
    bm = bmesh.new()
    rings = []
    for x in xs:
        k = head_scale(x)
        ring = []
        for j in range(seg):
            t = math.tau * j / seg
            y, z = superellipse(t, HEAD_HALF_DEPTH * k, HEAD_HALF_HEIGHT * k)
            ring.append(bm.verts.new((x, y, z)))
        rings.append(ring)
    faces = []
    for i in range(len(xs) - 1):
        r0, r1 = rings[i], rings[i + 1]
        mid = (xs[i] + xs[i + 1]) / 2
        in_band = abs(abs(mid) - BAND_CENTRE) < BAND_HALF_WIDTH
        for j in range(seg):
            j1 = (j + 1) % seg
            f = bm.faces.new((r0[j], r0[j1], r1[j1], r1[j]))
            f.material_index = 1 if in_band else 0
            faces.append(f)
    # Chamfered striking faces: an inset ring, then a flat cap.
    for side, ring in ((-1, rings[0]), (1, rings[-1])):
        x = xs[0] if side < 0 else xs[-1]
        k = head_scale(x)
        inset = []
        for j in range(seg):
            t = math.tau * j / seg
            y, z = superellipse(t, HEAD_HALF_DEPTH * k - HEAD_CHAMFER, HEAD_HALF_HEIGHT * k - HEAD_CHAMFER)
            inset.append(bm.verts.new((x + side * HEAD_CHAMFER, y, z)))
        for j in range(seg):
            j1 = (j + 1) % seg
            quad = (ring[j], ring[j1], inset[j1], inset[j]) if side > 0 else (ring[j1], ring[j], inset[j], inset[j1])
            bm.faces.new(quad)
        cap = bm.faces.new(inset if side > 0 else list(reversed(inset)))
        cap.smooth = False
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    obj = link("HammerHead", bm, [steel, gold])
    return obj


def lathe(name, profile, mats, segments=48, radius_fn=None):
    """Solid of revolution around Z from a (radius, z) profile, bottom to top.
    radius_fn(r, z, angle) can displace the radius (leather wrap)."""
    bm = bmesh.new()
    rings = []
    for r, z in profile:
        ring = []
        for j in range(segments):
            a = math.tau * j / segments
            rr = radius_fn(r, z, a) if radius_fn else r
            ring.append(bm.verts.new((rr * math.cos(a), rr * math.sin(a), z)))
        rings.append(ring)
    for i in range(len(rings) - 1):
        for j in range(segments):
            j1 = (j + 1) % segments
            bm.faces.new((rings[i][j], rings[i][j1], rings[i + 1][j1], rings[i + 1][j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return link(name, bm, mats)


def build_collar(steel, top):
    """Steel collar under the head, from z = top downwards."""
    h = COLLAR_HEIGHT
    r = COLLAR_RADIUS
    profile = [
        (HANDLE_RADIUS * 0.9, top - h - 0.001),
        (r * 0.92, top - h),
        (r, top - h + 0.002),
        (r, top - h * 0.62),
        (r * 0.9, top - h * 0.5),
        (r, top - h * 0.38),
        (r, top - 0.002),
        (r * 0.85, top + 0.002),
    ]
    return lathe("HammerCollar", profile, [steel])


def build_handle(leather, top):
    """Leather wrapped handle, from z = top down HANDLE_LENGTH."""
    bottom = top - HANDLE_LENGTH
    rows = 120
    profile = [(HANDLE_RADIUS, bottom + HANDLE_LENGTH * i / rows) for i in range(rows + 1)]

    def wrap(r, z, a):
        # Overlapping strap: the radius grows along each turn of the helix
        # and drops at the strap edge.
        f = ((z - bottom) / WRAP_PITCH - a / math.tau) % 1.0
        edge = min(f / 0.12, 1.0)
        return r + WRAP_DEPTH * (f * 0.75 + 0.25) * edge

    return lathe("HammerHandle", profile, [leather], segments=40, radius_fn=wrap), bottom


def build_pommel(steel, top):
    """Steel pommel under the handle, from z = top downwards; returns the
    object and the z of its bottom."""
    r = POMMEL_RADIUS
    profile = []
    profile.append((HANDLE_RADIUS * 0.95, top + 0.002))
    profile.append((r * 0.95, top - 0.001))
    profile.append((r, top - 0.004))
    profile.append((r, top - 0.008))
    # Rounded bottom.
    steps = 10
    for k in range(1, steps + 1):
        t = k / steps * math.pi / 2
        profile.append((r * math.cos(t), top - 0.008 - r * 0.7 * math.sin(t)))
    obj = lathe("HammerPommel", list(reversed(profile)), [steel])
    return obj, top - 0.008 - r * 0.7


def torus(name, major, minor, centre, plane, mats, scale_z=1.0):
    bm = bmesh.new()
    seg_u, seg_v = 48, 16
    grid = []
    for i in range(seg_u):
        u = math.tau * i / seg_u
        row = []
        for j in range(seg_v):
            v = math.tau * j / seg_v
            rr = major + minor * math.cos(v)
            a, b, c = rr * math.cos(u), rr * math.sin(u) * scale_z, minor * math.sin(v)
            if plane == "XZ":
                p = (a, c, b)
            else:  # "YZ"
                p = (c, a, b)
            row.append(bm.verts.new((centre[0] + p[0], centre[1] + p[1], centre[2] + p[2])))
        grid.append(row)
    for i in range(seg_u):
        for j in range(seg_v):
            i1, j1 = (i + 1) % seg_u, (j + 1) % seg_v
            bm.faces.new((grid[i][j], grid[i1][j], grid[i1][j1], grid[i][j1]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return link(name, bm, mats)


def build_rune(rune_mat):
    """Thurisaz rune raised on the front (-Y) face of the head."""
    bm = bmesh.new()
    front = -HEAD_HALF_DEPTH * head_scale(0.0)
    for x0, z0, x1, z1 in RUNE_STROKES:
        dx, dz = x1 - x0, z1 - z0
        length = math.hypot(dx, dz)
        ux, uz = dx / length, dz / length
        # Strokes overlap a little at their ends so that they join cleanly.
        ext = RUNE_WIDTH * 0.5
        ax, az = x0 - ux * ext, z0 - uz * ext
        bx, bz = x1 + ux * ext, z1 + uz * ext
        nx, nz = -uz * RUNE_WIDTH / 2, ux * RUNE_WIDTH / 2
        corners = [(ax + nx, az + nz), (bx + nx, bz + nz), (bx - nx, bz - nz), (ax - nx, az - nz)]
        back = [bm.verts.new((x, front + 0.002, z)) for x, z in corners]
        face = [bm.verts.new((x, front - RUNE_RAISE, z)) for x, z in corners]
        bm.faces.new(face)
        bm.faces.new(list(reversed(back)))
        for k in range(4):
            k1 = (k + 1) % 4
            bm.faces.new((back[k], back[k1], face[k1], face[k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    obj = link("HammerRune", bm, [rune_mat])
    for p in obj.data.polygons:
        p.use_smooth = False
    return obj


def main():
    out = sys.argv[sys.argv.index("--") + 1]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    steel = material("HammerSteel", STEEL, 1.0, 0.3, STEEL_EMISSION)
    gold = material("HammerGold", GOLD, 1.0, 0.26, GOLD_EMISSION)
    leather = material("HammerLeather", LEATHER, 0.0, 0.62)
    rune = material("HammerRune", RUNE, 0.0, 0.4, RUNE_EMISSION, 2.5)

    head_bottom = -HEAD_HALF_HEIGHT
    objs = [build_head(steel, gold), build_rune(rune)]
    objs.append(build_collar(steel, head_bottom + 0.001))
    handle, handle_bottom = build_handle(leather, head_bottom - COLLAR_HEIGHT + 0.002)
    objs.append(handle)
    pommel, pommel_bottom = build_pommel(steel, handle_bottom + 0.001)
    objs.append(pommel)
    ring_major, ring_minor = 0.0062, 0.0019
    ring_centre = (0.0, 0.0, pommel_bottom - ring_major + 0.0012)
    objs.append(torus("HammerRing", ring_major, ring_minor, ring_centre, "YZ", [steel]))
    loop_major, loop_minor = 0.0125, 0.0026
    loop_centre = (0.0, 0.0, ring_centre[2] - ring_major - loop_major * 1.35 + loop_minor)
    objs.append(torus("HammerLoop", loop_major, loop_minor, loop_centre, "XZ", [leather], scale_z=1.45))

    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    hammer = bpy.context.view_layer.objects.active
    hammer.name = "Hammer"
    hammer.data.name = "Hammer"
    # Origin at the middle of the bounding box.
    zs = [v.co.z for v in hammer.data.vertices]
    xs = [v.co.x for v in hammer.data.vertices]
    centre_z = (max(zs) + min(zs)) / 2
    for v in hammer.data.vertices:
        v.co.z -= centre_z
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True,
                              export_apply=True, export_yup=True)
    tris = sum(len(p.vertices) - 2 for p in hammer.data.polygons)
    print("HAMMER_OK triangles=%d size=%.3f x %.3f" % (tris, max(xs) - min(xs), max(zs) - min(zs)))


if __name__ == "__main__":
    main()
