"""Rebuild the Sunlance Sentinel source and glTF with Blender's bundled Python.
blender -b --python scripts/tools/build_sunlance_sentinel.py
Coordinates: Z up, -Y forward; glTF exports Y up, +Z forward.
The model origin is the hovering body's centre, not the ground.
"""
import bpy
import math
import random
from pathlib import Path
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'resources/models/sunlance_sentinel'
OUT.mkdir(parents=True, exist_ok=True)
random.seed(113)
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)


def mat(name, color, rough=.5, emission=0.0, alpha=1.0):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*color, alpha)
    m.use_nodes = True
    p = m.node_tree.nodes.get('Principled BSDF')
    p.inputs['Base Color'].default_value = (*color, 1)
    p.inputs['Roughness'].default_value = rough
    p.inputs['Alpha'].default_value = alpha
    if emission:
        p.inputs['Emission Color'].default_value = (*color, 1)
        p.inputs['Emission Strength'].default_value = emission
    if alpha < 1.0:
        m.surface_render_method = 'BLENDED'
        m.use_backface_culling = False
    return m


# Five-material palette: ivory shell, warm gold trim, dark bronze joints,
# white-hot sunfire and a softer amber glow. Keeps spawned sentinels cheap.
ivory = mat('Sun-bleached ivory armour', (.83, .78, .64), .34)
ivory_light = mat('Polished ivory highlights', (.95, .91, .80), .26)
gold = mat('Warm auric trim', (.72, .50, .16), .24, .18)
bronze = mat('Dark bronze underplate', (.12, .095, .065), .48)
sunfire = mat('White-hot sunfire', (1.0, .68, .18), .12, 7.0)
amber = mat('Molten amber', (1.0, .38, .045), .18, 3.2)
parts = []


def finish(o, name, material, joint='torso'):
    o.name = name
    o.data.materials.append(material)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if joint:
        g = o.vertex_groups.new(name=joint)
        g.add(list(range(len(o.data.vertices))), 1.0, 'REPLACE')
    parts.append(o)
    return o


def ell(name, loc, scale, material, joint='torso', smooth=True, sub=2,
        rotation=(0, 0, 0)):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=sub, radius=1, location=loc)
    o = bpy.context.object
    o.scale = scale
    o.rotation_euler = rotation
    finish(o, name, material, joint)
    if smooth:
        for p in o.data.polygons:
            p.use_smooth = True
    return o


def box(name, loc, scale, material, joint='torso', rotation=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    o = bpy.context.object
    o.scale = scale
    o.rotation_euler = rotation
    return finish(o, name, material, joint)


def tube(name, points, radii, material, joint='torso', sides=8):
    verts, faces = [], []
    for i, pt in enumerate(points):
        tangent = Vector(points[min(i + 1, len(points) - 1)]) - Vector(points[max(0, i - 1)])
        q = tangent.to_track_quat('Z', 'Y')
        for j in range(sides):
            a = j * math.tau / sides
            v = q @ Vector((math.cos(a) * radii[i], math.sin(a) * radii[i], 0)) + Vector(pt)
            verts.append(v)
    for i in range(len(points) - 1):
        for j in range(sides):
            a = i * sides + j
            b = i * sides + (j + 1) % sides
            faces.append((a, b, b + sides, a + sides))
    faces.extend([tuple(reversed(range(sides))),
                  tuple((len(points) - 1) * sides + j for j in range(sides))])
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    o = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(o)
    return finish(o, name, material, joint)


def ring(name, loc, major, minor, material, joint='halo', rotation=(0, 0, 0),
         segments=48):
    bpy.ops.mesh.primitive_torus_add(
        major_radius=major, minor_radius=minor,
        major_segments=segments, minor_segments=7,
        location=loc, rotation=rotation)
    o = bpy.context.object
    finish(o, name, material, joint)
    for p in o.data.polygons:
        p.use_smooth = True
    return o


def shard(name, root, tip, width, thickness, material, joint,
          normal=(0, 1, 0), taper=(0.0, .55, .95, 1.0, .82, .42, 0.0)):
    """A leaf-shaped armour blade with real thickness."""
    root = Vector(root)
    tip = Vector(tip)
    direction = tip - root
    length = direction.length
    if length < 0.001:
        return None
    direction = direction / length
    plane = Vector(normal)
    plane = plane - direction * plane.dot(direction)
    if plane.length_squared < 0.0001:
        plane = Vector((0, 0, 1)) - direction * direction.z
    plane.normalize()
    side = direction.cross(plane).normalized()
    steps = len(taper)
    verts = []
    for i, factor in enumerate(taper):
        t = i / float(steps - 1)
        centre = root + direction * (length * t)
        w = width * factor
        for depth in (1.0, -1.0):
            for lateral in (1.0, -1.0):
                verts.append(centre + side * (w * lateral) + plane * (thickness * depth))
    faces = []
    for i in range(steps - 1):
        a = i * 4
        b = (i + 1) * 4
        faces.append((a, b, b + 2, a + 2))
        faces.append((a + 1, a + 3, b + 3, b + 1))
        faces.append((a, a + 1, b + 1, b))
        faces.append((a + 2, b + 2, b + 3, a + 3))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    o = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(o)
    return finish(o, name, material, joint)


def plate(name, loc, scale, material, joint='torso', rotation=(0, 0, 0)):
    """Layered hexagonal shoulder armour with a raised ridge."""
    n = 7
    verts = []
    for z, r in ((0, .84), (.17, 1.0)):
        for i in range(n):
            a = math.tau * i / n
            rr = r * random.uniform(.92, 1.06)
            verts.append((math.cos(a) * rr, math.sin(a) * rr, z + random.uniform(-.035, .035)))
    verts.extend([(-.12, -.20, .48), (.12, .28, .40)])
    faces = [tuple(reversed(range(n)))]
    for i in range(n):
        j = (i + 1) % n
        faces.append((i, j, j + n, i + n))
        faces.append((i + n, j + n, 2 * n if i < 4 else 2 * n + 1))
    faces.extend([(n + 4, 2 * n + 1, 2 * n), (n, 2 * n, 2 * n + 1)])
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    o = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(o)
    o.location = loc
    o.scale = scale
    o.rotation_euler = rotation
    return finish(o, name, material, joint)


# ---------------------------------------------------------------------------
# Torso, chest reactor and the solar beam trailing beneath the floating body.
# ---------------------------------------------------------------------------
ell('Torso core', (0, .03, .62), (.46, .32, .55), ivory, sub=3)
ell('Chest breastplate', (0, -.16, .70), (.38, .21, .36), ivory_light, sub=3)
ell('Chest underplate', (0, -.22, .48), (.32, .17, .24), bronze, sub=2)
ell('Waist', (0, .02, .17), (.29, .23, .20), bronze)
for i in range(3):
    z = .28 + i * .115
    ring('Waist lamella', (0, 0, z), .30 - i * .018, .028, gold, 'torso',
         rotation=(math.pi / 2, 0, 0), segments=32)
# Sun reactor sunk into the chest.
ring('Reactor bezel', (0, -.37, .72), .205, .042, gold, 'torso',
     rotation=(math.pi / 2, 0, 0), segments=32)
ell('Reactor core', (0, -.40, .72), (.155, .075, .155), sunfire, sub=3)
ell('Reactor corona', (0, -.43, .72), (.095, .045, .095), amber, sub=2)
for k in range(4):
    a = k * math.tau / 4 + math.pi / 4
    tube('Reactor spoke', [(math.cos(a) * .20, -.36, .72 + math.sin(a) * .20),
                           (math.cos(a) * .34, -.20, .72 + math.sin(a) * .34)],
         [.030, .012], gold, 'torso')
# A slim glowing spine that continues into the shaft of light below.
ell('Spine glow', (0, .07, .02), (.075, .075, .19), amber, 'torso', sub=1)
tube('Solar shaft', [(0, .02, -.05), (0, .0, -.42), (0, 0, -.98), (0, 0, -1.52)],
     [.085, .125, .14, .055], sunfire, 'beam', 10)
tube('Solar sheath', [(0, .02, -.02), (0, 0, -.48), (0, 0, -1.05)],
     [.19, .21, .10], amber, 'beam', 12)
ring('Shaft collar', (0, 0, -.02), .25, .032, gold, 'beam', segments=32)
ring('Shaft base ring', (0, 0, -1.50), .38, .030, gold, 'beam', segments=40)
for k in range(6):
    a = k * math.tau / 6
    tube('Base ray', [(math.cos(a) * .36, math.sin(a) * .36, -1.50),
                      (math.cos(a) * .62, math.sin(a) * .62, -1.66)],
         [.022, .002], sunfire, 'beam', 5)
# Floating stabiliser fins around the waist.
for s in (-1, 1):
    for k in range(2):
        z = .30 - k * .20
        shard('Hip fin', (s * .26, .05, z), (s * (.72 + k * .12), .30, z - .18 - k * .10),
              .13, .024, ivory, 'torso', normal=(0, 0, 1))
        shard('Hip fin inlay', (s * .32, .02, z), (s * (.66 + k * .12), .26, z - .16 - k * .10),
              .055, .028, gold, 'torso', normal=(0, 0, 1))

# ---------------------------------------------------------------------------
# Helmet, crown and the radiating halo.
# ---------------------------------------------------------------------------
ell('Neck', (0, .03, 1.06), (.14, .14, .13), bronze, 'head')
ell('Helmet', (0, .0, 1.29), (.27, .25, .30), ivory, 'head', sub=3)
ell('Helmet crown plate', (0, .03, 1.47), (.20, .19, .15), ivory_light, 'head', sub=2)
ell('Face mask', (0, -.22, 1.25), (.20, .10, .22), bronze, 'head', sub=2)
box('Visor', (0, -.285, 1.30), (.26, .035, .045), sunfire, 'head')
box('Visor brow', (0, -.27, 1.375), (.30, .055, .035), gold, 'head')
for s in (-1, 1):
    ell('Cheek guard', (s * .205, -.10, 1.22), (.075, .12, .16), ivory_light, 'head')
    shard('Crown blade', (s * .10, -.01, 1.48), (s * .34, .06, 1.86),
          .075, .020, gold, 'head', normal=(0, 1, 0))
    eh = ell('Helmet ear', (s * .265, .02, 1.30), (.055, .08, .10), gold, 'head', sub=1)
# Halo rings and radial sun rays.
ring('Halo outer', (0, .04, 2.02), .66, .030, gold, 'halo', segments=64)
ring('Halo inner', (0, .04, 2.02), .50, .016, sunfire, 'halo', segments=48)
ring('Halo tilt', (0, .05, 2.02), .60, .013, amber, 'halo',
     rotation=(.16, .07, 0), segments=56)
for k in range(12):
    a = k * math.tau / 12
    inner = .70
    outer = .88 if k % 3 == 0 else .80
    tube('Halo ray', [(math.cos(a) * inner, .04 + math.sin(a) * inner, 2.02),
                      (math.cos(a) * outer, .04 + math.sin(a) * outer,
                       2.02 + (.05 if k % 3 == 0 else 0.0))],
         [.020, .002], sunfire, 'halo', 5)
tube('Halo spire', [(0, .04, 2.05), (0, .04, 2.30), (0, .04, 2.48)],
     [.045, .026, .002], sunfire, 'halo', 6)
ell('Halo sun', (0, .04, 2.04), (.075, .075, .075), sunfire, 'halo', sub=2)

# ---------------------------------------------------------------------------
# Shoulder armour and arms.
# ---------------------------------------------------------------------------
for s in (-1, 1):
    suffix = 'L' if s < 0 else 'R'
    arm = 'arm_' + suffix
    plate('Shoulder pauldron', (s * .45, .02, .88), (.34, .36, .25), ivory, arm,
          rotation=(.10, s * .42, 0))
    plate('Shoulder layered plate', (s * .52, -.06, .79), (.29, .30, .20), ivory_light, arm,
          rotation=(.20, s * .62, s * .12))
    shard('Shoulder winglet', (s * .56, .10, .93), (s * 1.02, .34, 1.24),
          .13, .024, gold, arm, normal=(0, 0, 1))
    ell('Upper arm', (s * .62, -.01, .55), (.115, .115, .22), bronze, arm, sub=2)
    ell('Elbow', (s * .66, -.05, .34), (.105, .105, .10), gold, arm, sub=2)
    ell('Forearm bracer', (s * .68, -.13, .18), (.13, .16, .15), ivory, arm, sub=2)
    ell('Gauntlet', (s * .66, -.26, .02), (.115, .14, .10), bronze, arm, sub=2)
    for f in range(3):
        tube('Finger', [(s * (.60 + f * .055), -.36, .02),
                        (s * (.58 + f * .055), -.45, -.03)],
             [.026, .012], gold, arm, 5)
    shard('Arm blade', (s * .70, -.38, .10), (s * .78, -.90, -.24),
          .075, .022, ivory_light, arm, normal=(0, 0, 1))
    # Gold seams break up the large ivory panels.
    tube('Torso gold seam', [(s * .29, -.16, .94), (s * .33, -.19, .66), (s * .27, -.17, .38)],
         [.020, .018, .012], gold, 'torso')

# ---------------------------------------------------------------------------
# Swept blade wings: three broad primaries and two lower secondaries per side.
# ---------------------------------------------------------------------------
upper_specs = [
    ((.48, .08, .90), (2.06, .36, 1.98), .30),
    ((.48, .10, .82), (2.24, .42, 1.48), .28),
    ((.46, .12, .73), (2.15, .48, .94), .25),
]
lower_specs = [
    ((.42, .12, .58), (1.72, .52, .34), .22),
    ((.40, .15, .46), (1.48, .62, -.02), .18),
]
for s in (-1, 1):
    suffix = 'L' if s < 0 else 'R'
    for idx, (root, tip, width) in enumerate(upper_specs):
        joint = 'wing_upper_' + suffix
        r = (s * root[0], root[1], root[2])
        t = (s * tip[0], tip[1], tip[2])
        shard('Primary blade', r, t, width, .028, ivory, joint, normal=(0, 1, 0))
        shard('Primary gold edge', r, t, width * .46, .034, gold, joint, normal=(0, 1, 0))
        shard('Primary inlay', (r[0] * .98, r[1] + .01, r[2] + .01),
              (t[0] * .95, t[1] + .02, t[2] + .02), width * .12, .040, ivory_light,
              joint, normal=(0, 1, 0))
        # Thin feather divisions fan between the big blades.
        for f in range(2):
            w = .50 + f * .28
            rr = (s * (.48 + (tip[0] - .48) * .05), .08, .86 - idx * .08)
            tt = (s * (tip[0] * w + .25), .38 + idx * .03, tip[2] * .82 - f * .18)
            shard('Feather spar', rr, tt, .035, .020, amber, joint, normal=(0, 1, 0))
    for idx, (root, tip, width) in enumerate(lower_specs):
        joint = 'wing_lower_' + suffix
        r = (s * root[0], root[1], root[2])
        t = (s * tip[0], tip[1], tip[2])
        shard('Secondary blade', r, t, width, .025, ivory_light, joint, normal=(0, 1, 0))
        shard('Secondary gold edge', r, t, width * .44, .031, gold, joint, normal=(0, 1, 0))
        shard('Secondary spark', (r[0], r[1] + .01, r[2]),
              (t[0] * .92, t[1] + .02, t[2]), width * .10, .036, amber, joint,
              normal=(0, 1, 0))
    # Wing shoulder bracket connects the fan to the torso.
    plate('Wing bracket', (s * .30, .10, .82), (.24, .26, .18), gold, 'torso',
          rotation=(0, s * .3, 0))

# ---------------------------------------------------------------------------
# One weighted mesh and one skeleton.
# ---------------------------------------------------------------------------
bpy.ops.object.select_all(action='DESELECT')
for p in parts:
    p.select_set(True)
bpy.context.view_layer.objects.active = parts[0]
bpy.ops.object.join()
mesh = bpy.context.object
mesh.name = 'SunlanceSentinelMesh'
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

armdata = bpy.data.armatures.new('SunlanceSentinelSkeleton')
rig = bpy.data.objects.new('SunlanceSentinelRig', armdata)
bpy.context.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
mesh.select_set(False)
rig.select_set(True)
bpy.ops.object.mode_set(mode='EDIT')
bones = {
    'root': ((0, 0, 0), (0, 0, .28), None),
    'torso': ((0, 0, .18), (0, 0, 1.05), 'root'),
    'head': ((0, 0, 1.08), (0, -.08, 1.48), 'torso'),
    'halo': ((0, .04, 1.72), (0, .04, 2.25), 'head'),
    'beam': ((0, 0, .02), (0, 0, -1.62), 'root'),
}
for s, side in ((-1, 'L'), (1, 'R')):
    bones['wing_upper_' + side] = ((s * .45, .08, .86), (s * 2.12, .40, 1.55), 'torso')
    bones['wing_lower_' + side] = ((s * .40, .12, .52), (s * 1.60, .56, .15), 'torso')
    bones['arm_' + side] = ((s * .58, 0, .78), (s * .68, -.28, .02), 'torso')
for name, (head, tail, parent) in bones.items():
    b = armdata.edit_bones.new(name)
    b.head = head
    b.tail = tail
    if parent:
        b.parent = armdata.edit_bones[parent]
bpy.ops.object.mode_set(mode='OBJECT')
mod = mesh.modifiers.new('Rigid solar armour skin', 'ARMATURE')
mod.object = rig
mesh.parent = rig
for b in rig.pose.bones:
    b.rotation_mode = 'XYZ'

scene = bpy.context.scene
scene.render.fps = 24


def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3.0 - 2.0 * t)


def mix(a, b, t):
    return a + (b - a) * t


def attack_pose(p):
    # Gather the halo and wings, then thrust the reactor forward at the shared
    # impact point (38% of the clip) before settling back to a hover.
    if p < .28:
        k = smooth(p / .28)
        return {
            'torso': (-.16 * k, 0.0, 0.0),
            'head': (-.14 * k, 0.0, 0.0),
            'halo': (-.18 * k, 0.0, .55 * k),
            'root_z': .10 * k,
            'wing': mix(.22, .62, k),
            'wing_sweep': mix(.06, -.12, k),
            'arm_x': mix(0.0, -.34, k),
        }
    if p < .38:
        k = smooth((p - .28) / .10)
        return {
            'torso': (mix(-.16, .30, k), 0.0, 0.0),
            'head': (mix(-.14, .18, k), 0.0, 0.0),
            'halo': (mix(-.18, .10, k), 0.0, mix(.55, -.18, k)),
            'root_z': mix(.10, -.06, k),
            'wing': mix(.62, .30, k),
            'wing_sweep': mix(-.12, .10, k),
            'arm_x': mix(-.34, .22, k),
        }
    k = smooth((p - .38) / .62)
    return {
        'torso': (mix(.30, 0.0, k), 0.0, 0.0),
        'head': (mix(.18, 0.0, k), 0.0, 0.0),
        'halo': (mix(.10, 0.0, k), 0.0, mix(-.18, 0.0, k)),
        'root_z': mix(-.06, 0.0, k),
        'wing': mix(.30, .22, k),
        'wing_sweep': mix(.10, .06, k),
        'arm_x': mix(.22, 0.0, k),
    }


def death_pose(p):
    # Stagger, then let the light gutter out as the sentinel tumbles and drops
    # out of its hover. The shared unit animation removes it at the clip end.
    if p < .12:
        k = smooth(p / .12)
        return {
            'root_rot': (-.12 * k, .04 * k, .10 * k),
            'root_z': .10 * k,
            'torso': (-.24 * k, 0.0, .08 * k),
            'head': (-.24 * k, 0.0, .06 * k),
            'halo': (-.20 * k, 0.0, .35 * k),
            'wing': mix(.22, .56, k),
            'beam_scale': 1.0 - .15 * k,
        }
    if p < .58:
        k = smooth((p - .12) / .46)
        return {
            'root_rot': (mix(-.12, 1.35, k), mix(.04, .62, k), mix(.10, .30, k)),
            'root_z': mix(.10, -1.55, k),
            'torso': (mix(-.24, .28, k), 0.0, mix(.08, 0.0, k)),
            'head': (mix(-.24, .22, k), 0.0, mix(.06, 0.0, k)),
            'halo': (mix(-.20, .18, k), 0.0, mix(.35, .12, k)),
            'wing': mix(.56, .18, k),
            'beam_scale': mix(.85, 0.0, k),
        }
    k = smooth((p - .58) / .42)
    bounce = math.sin(k * math.pi) * .04
    return {
        'root_rot': (mix(1.35, 1.52, k), mix(.62, .70, k), mix(.30, .38, k)),
        'root_z': mix(-1.55, -1.72, k) + bounce,
        'torso': (mix(.28, .18, k), 0.0, 0.0),
        'head': (mix(.22, .16, k), 0.0, 0.0),
        'halo': (mix(.18, .08, k), 0.0, .08),
        'wing': mix(.18, .06, k),
        'beam_scale': 0.0,
    }


for clip, duration in [('Idle', 96), ('Flight', 32), ('Attack', 36), ('Death', 64)]:
    rig.animation_data_create()
    rig.animation_data.action = None
    action = bpy.data.actions.new(clip)
    rig.animation_data.action = action
    step = 4 if clip in ('Idle', 'Flight') else 2
    for f in range(1, duration + 2, step):
        t = (f - 1) / duration * math.tau
        p = (f - 1) / duration
        pose = None
        if clip == 'Attack':
            pose = attack_pose(p)
        elif clip == 'Death':
            pose = death_pose(p)
        for name in bones:
            pb = rig.pose.bones[name]
            pb.rotation_euler = (0, 0, 0)
            pb.location = (0, 0, 0)
            pb.scale = (1, 1, 1)
            side = 1 if name.endswith('R') else -1
            if clip == 'Idle':
                if name == 'root':
                    pb.location.z = .035 * math.sin(t)
                if name == 'torso':
                    pb.rotation_euler.x = .025 * math.sin(t + .3)
                    pb.rotation_euler.z = .02 * math.sin(t * .5)
                if name == 'head':
                    pb.rotation_euler.x = .045 * math.sin(t + .6)
                    pb.rotation_euler.z = .035 * math.sin(t * .5 + .4)
                if name == 'halo':
                    pb.rotation_euler.z = t
                    pb.rotation_euler.x = .035 * math.sin(t + .8)
                if name.startswith('wing_'):
                    upper = name.startswith('wing_upper')
                    pb.rotation_euler.x = (.10 if upper else .07) * math.sin(t + (.0 if upper else .5))
                    pb.rotation_euler.z = side * .045 * math.sin(t * 2.0 + .4)
                if name.startswith('arm_'):
                    pb.rotation_euler.x = .035 * math.sin(t + .4)
                if name == 'beam':
                    pb.scale = (1.0, 1.0, 1.0 + .035 * math.sin(t * 2.0))
            elif clip == 'Flight':
                if name == 'root':
                    pb.location.z = .07 * math.sin(t * 2.0)
                if name == 'torso':
                    pb.rotation_euler.x = .12 + .035 * math.sin(t * 2.0)
                    pb.rotation_euler.z = .03 * math.sin(t)
                if name == 'head':
                    pb.rotation_euler.x = -.07 + .03 * math.sin(t * 2.0)
                if name == 'halo':
                    pb.rotation_euler.z = t * 2.0
                    pb.rotation_euler.x = .05 * math.sin(t)
                if name.startswith('wing_'):
                    upper = name.startswith('wing_upper')
                    amp = .52 if upper else .36
                    pb.rotation_euler.x = amp * math.sin(t * 2.0 + (.0 if upper else .55))
                    pb.rotation_euler.z = side * .10 * math.sin(t * 2.0 + .2)
                if name.startswith('arm_'):
                    pb.rotation_euler.x = -.08 + .04 * math.sin(t * 2.0)
                if name == 'beam':
                    pb.scale = (1.0, 1.0, 1.04 + .06 * math.sin(t * 2.0))
            elif clip == 'Attack':
                if name == 'root':
                    pb.location.z = pose['root_z']
                if name == 'torso':
                    pb.rotation_euler = pose['torso']
                if name == 'head':
                    pb.rotation_euler = pose['head']
                if name == 'halo':
                    pb.rotation_euler = pose['halo']
                if name.startswith('wing_'):
                    pb.rotation_euler.x = pose['wing'] * (1.0 if name.startswith('wing_upper') else .72)
                    pb.rotation_euler.z = side * pose['wing_sweep']
                if name.startswith('arm_'):
                    pb.rotation_euler.x = pose['arm_x']
                if name == 'beam':
                    pb.scale = (1.0 + .05 * math.sin(t * 3.0), 1.0 + .05 * math.sin(t * 3.0), 1.0)
            else:
                if name == 'root':
                    pb.rotation_euler = pose['root_rot']
                    pb.location.z = pose['root_z']
                if name == 'torso':
                    pb.rotation_euler = pose['torso']
                if name == 'head':
                    pb.rotation_euler = pose['head']
                if name == 'halo':
                    pb.rotation_euler = pose['halo']
                if name.startswith('wing_'):
                    pb.rotation_euler.x = pose['wing']
                    pb.rotation_euler.z = side * .05
                if name.startswith('arm_'):
                    pb.rotation_euler.x = .15
                    pb.rotation_euler.z = side * .05
                if name == 'beam':
                    pb.scale = (pose['beam_scale'], pose['beam_scale'],
                                max(.001, pose['beam_scale']))
            pb.keyframe_insert('rotation_euler', frame=f, group=name)
            pb.keyframe_insert('location', frame=f, group=name)
            pb.keyframe_insert('scale', frame=f, group=name)
    track = rig.animation_data.nla_tracks.new()
    track.name = clip
    track.strips.new(clip, 1, action)
    rig.animation_data.action = None
    track.mute = True

for pb in rig.pose.bones:
    pb.rotation_euler = (0, 0, 0)
    pb.location = (0, 0, 0)
    pb.scale = (1, 1, 1)
for track in rig.animation_data.nla_tracks:
    track.mute = False
scene.frame_set(1)
scene.frame_end = 96

source = OUT / 'source'
source.mkdir(exist_ok=True)
(source / '.gdignore').touch()
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(source / 'sunlance_sentinel.blend'))
bpy.ops.export_scene.gltf(
    filepath=str(OUT / 'sunlance_sentinel.glb'),
    export_format='GLB',
    export_animations=True,
    export_animation_mode='NLA_TRACKS',
    export_force_sampling=True,
    export_anim_slide_to_zero=True,
)
print('SUNLANCE_SENTINEL_BUILT', len(mesh.data.vertices), 'vertices', len(mesh.data.polygons), 'faces')
