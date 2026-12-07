"""Rebuild the therapist's trousers and Derby shoes on the approved Blender master."""
import argparse
import math
from pathlib import Path
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def smooth(lo, hi, value):
    t = max(0., min(1., (value - lo) / (hi - lo)))
    return t * t * (3. - 2. * t)


def clear_old_legs(model):
    mesh = bmesh.new()
    mesh.from_mesh(model.data)
    # Cut at the waist on a true edge loop. The wrists lie outside this
    # envelope and keep their original topology, weights and skin texture.
    core = [face for face in mesh.faces if abs(face.calc_center_median().x) < .278
            and face.calc_center_median().z < 1.08]
    geometry = set(core)
    for face in core:
        geometry.update(face.edges)
        geometry.update(face.verts)
    bmesh.ops.bisect_plane(mesh, geom=list(geometry), plane_co=(0, 0, 1.008),
                           plane_no=(0, 0, 1), clear_inner=False)
    discard = [face for face in mesh.faces if abs(face.calc_center_median().x) < .278
               and face.calc_center_median().z < 1.008]
    bmesh.ops.delete(mesh, geom=discard, context="FACES")
    mesh.to_mesh(model.data)
    mesh.free()
    model.data.materials.pop(index=0)
    # The upper and lower pattern pieces must use the same seam weights.
    # Otherwise the forearm draws a gap in the waist as the hand swings.
    hip = model.vertex_groups["pelvis"]
    for vertex in model.data.vertices:
        x, y, z = vertex.co
        if abs(x) >= .278 or z >= 1.135: continue
        blend = smooth(1.018, 1.135, z)
        weights = {g.group: g.weight * blend for g in vertex.groups}
        weights[hip.index] = weights.get(hip.index, 0.) + 1. - blend
        for group, weight in weights.items():
            model.vertex_groups[group].add([vertex.index], weight, "REPLACE")


class Garment:
    def __init__(self):
        self.vertices = []
        self.faces = []
        self.indices = []
        self.weights = []

    def rings(self, rows, weights, material, cap=True):
        start = len(self.vertices)
        count = len(rows[0])
        for row, blend in zip(rows, weights):
            self.vertices.extend(row)
            self.weights.extend([blend] * len(row))
        for k in range(len(rows) - 1):
            a = start + k * count
            for j in range(count):
                b = (j + 1) % count
                self.faces.append((a + j, a + b, a + count + b, a + count + j))
                self.indices.append(material[k] if isinstance(material, list) else material)
        if cap:
            last = start + (len(rows) - 1) * count
            self.faces.extend([tuple(range(start + count - 1, start - 1, -1)), tuple(range(last, last + count))])
            self.indices.extend([material[0], material[-1]] if isinstance(material, list) else [material] * 2)

    def cord(self, points, radius, weight, material):
        points = list(map(Vector, points))
        rows = []
        for i, p in enumerate(points):
            tangent = (points[min(i + 1, len(points) - 1)] - points[max(0, i - 1)]).normalized()
            a = tangent.cross(Vector((0, 0, 1))).normalized()
            b = tangent.cross(a)
            rows.append([p + radius * (math.cos(j * math.tau / 8) * a + math.sin(j * math.tau / 8) * b)
                         for j in range(8)])
        self.rings(rows, [weight] * len(rows), material)

    def finish(self, name, rig, palette, closed=True):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.vertices, [], self.faces)
        mesh.update()
        for label, color, roughness in palette:
            material = bpy.data.materials.new(label)
            material.use_nodes = True
            material.diffuse_color = (*color, 1.)
            bsdf = next(node for node in material.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
            bsdf.inputs["Base Color"].default_value = (*color, 1.)
            bsdf.inputs["Roughness"].default_value = roughness
            mesh.materials.append(material)
        for face, mi in zip(mesh.polygons, self.indices):
            face.material_index = mi
            face.use_smooth = len(face.vertices) == 4
        if closed:
            bm = bmesh.new()
            bm.from_mesh(mesh)
            bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
            bm.to_mesh(mesh)
            bm.free()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        obj.parent = rig
        obj.modifiers.new("Character rig", "ARMATURE").object = rig
        groups = {}
        for index, blend in enumerate(self.weights):
            for bone, weight in blend.items():
                if weight <= 0.:
                    continue
                if bone not in groups:
                    groups[bone] = obj.vertex_groups.new(name=bone)
                groups[bone].add([index], weight, "REPLACE")
        return obj


def lower_coat(model, rig):
    source = model.data
    torso = [list(p.vertices) for p in source.polygons if abs(p.center.x) < .278 and .54 < p.center.z < 1.05]
    hull = BVHTree.FromPolygons([v.co for v in source.vertices], torso)
    garment = Garment()
    uvs = []
    steps, rows = 56, 42
    for side in (-1, 1):
        start = len(garment.vertices)
        for i in range(rows + 1):
            v = i / rows
            for j in range(steps + 1):
                u = j / steps
                # Two independent fronts and a rear walking vent. Each panel
                # spans the outside of one thigh even at a full stride.
                front_angle = .205 + .075 * (1. - v)
                rear_angle = math.pi - .052 * (1. - smooth(.0, .61, v))
                a = front_angle + u * (rear_angle - front_angle)
                z0 = .554 + .014 * math.cos(a) ** 2 + .009 * math.cos(2*a + side * .31)
                z = z0 + (1.032 - z0) * v
                direction = Vector((side * math.sin(a), -math.cos(a), 0.))
                axis = Vector((0., -.012, max(.623, z)))
                pt = hull.ray_cast(axis + .47 * direction, -direction, .55)[0]
                if pt is None:
                    raise ValueError(f"No garment pattern at {z:.3f}, {a:.3f}")
                radius = max(.07, (pt - axis).dot(direction))
                if z < .623:
                    radius += .0025 * (1. - smooth(.55, .623, z))
                radius += .003 * math.cos(9*a + side*.61) * (1. - smooth(.64, .96, z))
                radius -= .007 * smooth(1.003, 1.031, z)
                x, y, _ = axis + radius * direction
                garment.vertices.append((x, y, z))
                pelvis = smooth(.79, 1.008, z)
                # The rear hem rests across the upper legs in the seated pose.
                garment.weights.append({"pelvis": pelvis, "thigh_" + ("l" if side == 1 else "r"): 1. - pelvis})
                uvs.append((u * .499 + (.501 if side == 1 else 0.), v))
        for i in range(rows):
            for j in range(steps):
                k = start + i * (steps + 1) + j
                face = (k, k+1, k+steps+2, k+steps+1)
                garment.faces.append(face if side == 1 else face[::-1])
                garment.indices.append(0)
    coat = garment.finish("TherapistCoatPanels", rig, [("Coat cotton", (.86, .81, .74), .88)], closed=False)
    mesh = coat.data
    layer = mesh.uv_layers.new(name="Coat pattern")
    for loop in mesh.loops:
        layer.data[loop.index].uv = uvs[loop.vertex_index]
    for poly in mesh.polygons: poly.use_smooth = True
    # Project the pockets, buttonholes and hem stitching from the approved
    # front/back pattern into a small continuous atlas for these new pieces.
    sheet = bpy.data.images.load(str(Path(__file__).resolve().parents[2] / "docs/therapist-turnaround.png"))
    sw, sh = sheet.size
    pixels = np.empty(sw * sh * 4, dtype=np.float32)
    sheet.pixels.foreach_get(pixels)
    pixels = pixels.reshape(sh, sw, 4)[::-1]
    w, h = 768, 384
    s, v = np.meshgrid((np.arange(w) + .5)/w, (np.arange(h) + .5)/h)
    side = np.where(s < .5, -1, 1)
    u = np.clip(np.where(s < .5, s/.499, (s-.501)/.499), 0., 1.)
    a = (.28 - .075*v) * (1.-u) + math.pi*u
    front = a <= math.pi/2
    t = np.where(front, np.clip((a-(.28-.075*v))/(math.pi/2-(.28-.075*v)), 0., 1.),
                 (math.pi-a)/(math.pi/2))
    width = np.interp(v, [0., .34, .72, 1.], [121., 115., 103., 97.])
    edge = np.where(front, np.interp(v, [0., .46, 1.],[24., 23., 21.]), 1.)
    mesh_x = np.array(garment.vertices)[:,0].reshape(2, rows+1, steps+1)
    iy = np.minimum((v*rows).astype(int), rows-1)
    ix = np.minimum((u*steps).astype(int), steps-1)
    sx = (side == 1).astype(int)
    tx, ty = u*steps-ix, v*rows-iy
    mapped = ((1-ty)*((1-tx)*mesh_x[sx,iy,ix]+tx*mesh_x[sx,iy,ix+1])
              + ty*((1-tx)*mesh_x[sx,iy+1,ix]+tx*mesh_x[sx,iy+1,ix+1]))
    col = np.where(front, 322., 1223.) + np.where(front, side, -side) * np.clip(abs(mapped)*493., edge, width)
    # The bottom six pixels contain the embroidered horizontal seam. Stay
    # just inside it as the sheet has different hem lengths at front and back.
    y = np.where(front, 685.+6.*(1-t), 678.+2.*(1-t)) * (1-v) + 465.*v
    colors = pixels[y.astype(int), col.astype(int)].copy()
    # Exclude the occasional dark trouser pixel just inside the photographed opening.
    dark = np.max(colors[:,:,:3], axis=2) < .24
    alt = (col + np.where(front, side, -side) * 8.).astype(int)
    colors[dark] = pixels[y.astype(int), alt][dark]
    colors[:,:,3] = 1.
    image = bpy.data.images.new("Doctor coat panels", width=w, height=h, alpha=False)
    image.pixels.foreach_set(colors.ravel())
    image.pack()
    material = mesh.materials[0]
    bsdf = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    tex = material.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = image
    material.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    material.use_backface_culling = False
    bpy.data.images.remove(sheet)
    return coat


def trousers():
    garment = Garment()
    # Height, lateral centre, fore/aft centre, leg width and depth radii.
    pattern = np.array([
        (.113, .151, .035, .063, .072), (.120, .151, .035, .070, .079),
        (.137, .150, .036, .070, .078), (.159, .150, .033, .066, .076),
        (.192, .148, .037, .071, .078), (.229, .146, .040, .066, .073),
        (.315, .142, .043, .069, .073), (.407, .137, .043, .074, .079),
        (.483, .131, .040, .078, .083), (.527, .128, .038, .079, .081),
        (.563, .127, .036, .081, .085), (.610, .126, .038, .082, .085),
        (.706, .121, .038, .090, .097), (.812, .109, .039, .101, .108),
        (.90, .096, .038, .111, .123), (.977, .092, .030, .112, .128),
        (1.011, .090, .025, .111, .129),
    ])
    heights = np.unique(np.r_[pattern[:,0], np.arange(.119, 1.011, .015)])
    pattern = np.column_stack([heights] + [np.interp(heights, pattern[:,0], pattern[:,i]) for i in range(1,5)])
    colors = []
    for s, side in [(1, "l"), (-1, "r")]:
        rows, weights = [], []
        for z, cx, cy, rx, ry in pattern:
            ring = []
            for j in range(40):
                a = math.tau * j / 40.
                # A shallow pressed crease and asymmetric ankle breaks.
                crease = .005 * abs(math.sin(a)) ** 16
                fold = .011 * (1. - smooth(.15, .32, z)) + .006 * math.exp(-((z - .55) / .06) ** 2)
                ankle = math.exp(-((z-.165)/.064)**2)
                knee = math.exp(-((z-.54)/.079)**2)
                break_line = math.sin(89.*z + 2.4*math.cos(a)*s)
                ripples = .007*ankle*break_line + .0045*knee*math.sin(78*z + 2*math.cos(a))
                ring.append((s * (cx + (rx + ripples) * math.cos(a)), cy + (ry + crease + ripples) * math.sin(a),
                             z + fold * math.cos(a + z * 49. + s * .5)))
                light = 1. + .15 * abs(math.sin(a))**14 + .12*ankle*break_line + .095*knee*math.sin(78*z+2*math.cos(a))
                colors.append((.107*light, .101*light, .119*light, 1.))
            rows.append(ring)
            thigh = smooth(.465, .624, z)
            hip = smooth(.834, 1.003, z)
            weights.append({"pelvis": hip, "thigh_" + side: thigh * (1 - hip), "calf_" + side: 1 - thigh})
        garment.rings(rows, weights, 0)
    return garment, colors


def shoes():
    pair = Garment()
    # Sections from the heel to the rounded toe, in metres around the ankle.
    sections = np.array([
        (-.072, .006, .054), (-.068, .027, .089), (-.056, .042, .113),
        (-.030, .051, .143), (0., .055, .150), (.035, .056, .146),
        (.065, .054, .129), (.088, .054, .113), (.112, .056, .096),
        (.145, .061, .075), (.164, .062, .067), (.190, .059, .061),
        (.213, .049, .056), (.227, .031, .049), (.234, .012, .041),
        (.235, .003, .034),
    ])
    for s, side in [(1, "l"), (-1, "r")]:
        weight = {"foot_" + side: 1.}

        def point(across, forward, h):
            return (s * (.153 + across + .075 * forward), .077 - forward, h)

        silhouette = [(w, f) for f, w, _ in sections] + [(-w, f) for f, w, _ in sections[::-1]]
        # The bevel leaves the lowest outline flat for contact with the floor.
        sole_rows = [[point(a * factor, f, z) for a, f in silhouette] for factor, z in
                     ((.96, .001), (1.04, .004), (1.046, .018), (1.035, .023), (1.0, .027))]
        pair.rings(sole_rows, [weight] * len(sole_rows), [0, 0, 1, 1])
        rows = []
        for f, w, height in sections:
            arch = [point(w * math.cos(a), f, .024 + (height - .024) * math.sin(a) ** .78)
                    for a in np.linspace(0, math.pi, 19)]
            rows.append(arch + [point(-w * .8, f, .022), point(w * .8, f, .022)])
        pair.rings(rows, [weight] * len(rows), [2 if i < 10 else 3 for i in range(len(rows) - 1)])

        def upper(x, f):
            width = np.interp(f, sections[:, 0], sections[:, 1])
            top = np.interp(f, sections[:, 0], sections[:, 2])
            return .025 + (top - .024) * max(.01, 1 - (x / width) ** 2) ** .39

        # Four pairs of eyelets, leather quarters and a stitched toe cap.
        for sign in [-1, 1]:
            path = [(sign * x, f) for x, f in [( .042, -.035), (.041, .018), (.030, .049),
                                                (.020, .073), (.021, .107), (.043, .123)]]
            pair.cord([point(x, f, upper(x, f) + .001) for x, f in path], .0016, weight, 4)
            for i in range(4):
                f = .054 + i * .013
                x = sign * .022
                pair.cord([point(x, f, upper(x, f) + .003),
                           point(0, f + .005, upper(0, f + .005) + .0033),
                           point(-x, f + .012, upper(-x, f + .012) + .003)], .002, weight, 4)
        cap = [(x, .161 - .009 * (x / .056) ** 2) for x in np.linspace(-.056, .056, 15)]
        pair.cord([point(x, f, upper(x, f) + .0008) for x, f in cap], .00115, weight, 4)
    return pair


def clipboard(rig):
    board = Garment()
    width = Vector((.80, .60, 0.))
    up = Vector((-.081, .108, .991)).normalized()
    normal = width.cross(up).normalized()
    grip = Vector((.372, -.038, .980))
    weight = {"hand_l": 1.}

    def plate(cx, cz, w, h, r, depth, thickness, material):
        ring = []
        for sx, sy, start in [(1,1,0),(-1,1,90),(-1,-1,180),(1,-1,270)]:
            for step in range(5):
                a = math.radians(start + step * 22.5)
                x = cx + sx * (w/2-r) + r*math.cos(a)
                z = cz + sy * (h/2-r) + r*math.sin(a)
                ring.append(grip + width*x + up*z)
        board.rings([[p + normal*d for p in ring] for d in (depth, depth+thickness)], [weight]*2, material)

    plate(0., 0., .219, .32, .013, -.010, .012, 0)
    plate(0., 0., .200, .299, .005, -.013, .003, 1)
    plate(0., .146, .093, .029, .006, .002, .005, 2)
    plate(0., .156, .051, .013, .004, .006, .005, 2)
    return board.finish("TherapistChart", rig, [
        ("Teal chart", (.035,.236,.227), .58), ("Medical charts", (.72,.70,.61), .85),
        ("Clip steel", (.42,.42,.39), .32)])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("blend", type=Path)
    parser.add_argument("glb", type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    model = bpy.data.objects["TherapistReferenceSurface"]
    rig = model.parent
    coat = lower_coat(model, rig)
    clear_old_legs(model)
    pattern, shades = trousers()
    pants = pattern.finish("TherapistTrousers", rig, [("Charcoal twill", (.10, .096, .108), .89)])
    fabric = pants.data.color_attributes.new(name="Twill", type="FLOAT_COLOR", domain="POINT")
    fabric.data.foreach_set("color", np.array(shades, dtype=np.float32).ravel())
    tree = pants.data.materials[0].node_tree
    yarn = tree.nodes.new("ShaderNodeVertexColor")
    yarn.layer_name = "Twill"
    bsdf = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    tree.links.new(yarn.outputs["Color"], bsdf.inputs["Base Color"])
    boots = shoes().finish("TherapistShoes", rig, [
        ("Outsole", (.039, .024, .017), .79), ("Leather welt", (.114, .056, .029), .65),
        ("Cognac leather", (.245, .115, .055), .48), ("Polished toe", (.216, .093, .045), .43),
        ("Waxed cord", (.078, .038, .018), .60)])
    chart = clipboard(rig)
    rig.hide_set(False)
    rig.data.pose_position = "POSE"
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="DESELECT")
    for part in [rig, model, bpy.data.objects["TherapistStethoscope"], pants, boots, coat, chart]:
        part.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(args.glb.resolve()), export_format="GLB", use_selection=True,
                              export_animations=False, export_leaf_bone=False, export_tangents=True)
    rig.data.pose_position = "REST"
    rig.hide_set(True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(args.blend.resolve()), compress=True)
    print("TAILORING_OK", len(rig.data.bones), len(boots.data.polygons), len(pants.data.polygons))


if __name__ == "__main__":
    main()
