"""Model a skinned stethoscope over the therapist's reference-pose coat."""
import math

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree


def _sample(curve):
    points = [curve[0], *curve, curve[-1]]
    for a, b, c, d in zip(points, points[1:], points[2:], points[3:]):
        for step in range(5):
            t = step / 5
            yield .5 * (2 * b + (c - a) * t
                         + (2 * a - 5 * b + 4 * c - d) * t ** 2
                         + (3 * b - a - 3 * c + d) * t ** 3)
    yield curve[-1]


def add_stethoscope(coat, armature):
    garment = coat.data
    points = [v.co.copy() for v in garment.vertices]
    body_faces = [list(p.vertices) for p in garment.polygons if p.material_index == 1]
    skin = BVHTree.FromPolygons(points, body_faces, all_triangles=True)

    def contact(x, height, dx=0., dy=-1., clearance=.0078):
        away = Vector((dx, dy, 0)).normalized()
        # The outline can be inset from the orthographic trace at the lapel.
        for fraction in (1., .94, .86, .74, .58):
            outside = Vector((x * fraction + dx * .41, dy * .41, height))
            point, _, _, _ = skin.ray_cast(outside, -away)
            if point is not None:
                return point + away * clearance
        raise ValueError(f"Stethoscope contact missed coat at {x:.3f}, {height:.3f}")

    def fit(source, gap=.0078):
        return [contact((u - 322.) / 493, (974. - v) / 493, clearance=gap) for u, v in source]

    vertices, faces, materials, anchors = [], [], [], []

    def tube(path, radius, material, smooth=True, resolution=12):
        curve = list(_sample(path)) if smooth else path
        start = len(vertices)
        for i, p in enumerate(curve):
            tangent = (curve[min(i + 1, len(curve) - 1)] - curve[max(0, i - 1)]).normalized()
            if abs(tangent.z) < .83:
                radial = tangent.cross(Vector((0, 0, 1))).normalized()
            else:
                radial = tangent.cross(Vector((1, 0, 0))).normalized()
            bitangent = tangent.cross(radial).normalized()
            for j in range(resolution):
                theta = 2 * math.pi * j / resolution
                vertices.append(p + radius * (math.cos(theta) * radial + math.sin(theta) * bitangent))
                anchors.append(p)
        for i in range(0, len(curve) - 1):
            first = start + i * resolution
            for j in range(resolution):
                a, b = first + j, first + (j + 1) % resolution
                faces.append((a, b, b + resolution, a + resolution))
                materials.append(material)
        last = start + (len(curve) - 1) * resolution
        faces.extend((tuple(range(start + resolution - 1, start - 1, -1)),
                      tuple(range(last, last + resolution))))
        materials.extend((material, material))

    left = fit(((253, 247), (255, 222), (261, 199), (272, 182), (284, 171)))
    right = fit(((360, 171), (378, 187), (392, 215), (399, 243), (401, 271)))
    arc = []
    start = math.atan2(left[-1].x, -left[-1].y)
    end = math.atan2(right[0].x, -right[0].y) - 2 * math.pi
    for i in range(1, 20):
        t = i / 20
        theta = start * (1 - t) + end * t
        height = left[-1].z * (1 - t) + right[0].z * t - .027 * math.sin(math.pi * t)
        arc.append(contact(0, height, math.sin(theta), -math.cos(theta)))
    tube([*left, *arc, *right], .0063, 0)
    fork = fit(((242, 279), (240, 265), (243, 254), (251, 248), (262, 252), (269, 261), (272, 275)), .014)
    tube(fork, .0068, 0)
    for path in (((242, 277), (247, 299), (255, 317), (265, 326), (278, 324)),
                 ((272, 274), (272, 295), (269, 314), (260, 325), (245, 326))):
        branch = fit(path, .014)
        tube(branch, .00245, 1)
        tip = branch[-1]
        direction = (tip - branch[-2]).normalized()
        tube([tip - direction * .003, tip + direction * .010], .0065, 0, False)

    chest = fit(((400, 284),), .008)[0]
    away = Vector((.14, -.98, .12)).normalized()
    tube([chest, chest + away * .012], .028, 2, False, 32)
    tube([chest + away * .011, chest + away * .016], .0235, 1, False, 32)
    tube([chest + away * .015, chest + away * .023], .0215, 2, False, 32)
    tube([chest + away * .022, chest + away * .0237], .0158, 3, False, 32)

    mesh = bpy.data.meshes.new("Stethoscope mesh")
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    for name, color, metal, roughness in (
        ("Stethoscope Rubber", (.022, .017, .015), .03, .43),
        ("Stethoscope Steel", (.43, .40, .36), .48, .26),
        ("Stethoscope Burgundy", (.26, .038, .034), .35, .33),
        ("Stethoscope Diaphragm", (.32, .052, .049), .26, .38),
    ):
        material = bpy.data.materials.new(name)
        material.use_nodes = True
        shader = material.node_tree.nodes.get("Principled BSDF")
        shader.inputs["Base Color"].default_value = (*color, 1.)
        shader.inputs["Metallic"].default_value = metal
        shader.inputs["Roughness"].default_value = roughness
        material.diffuse_color = (*color, 1.)
        mesh.materials.append(material)
    for polygon, index in zip(mesh.polygons, materials):
        polygon.material_index = index
        polygon.use_smooth = len(polygon.vertices) == 4
    device = bpy.data.objects.new("TherapistStethoscope", mesh)
    bpy.context.collection.objects.link(device)
    device.parent = armature
    modifier = device.modifiers.new("Character rig", "ARMATURE")
    modifier.object = armature
    # The tubing follows the material it touches, including the collar pivot.
    nearest = KDTree(len(points))
    for index, point in enumerate(points):
        nearest.insert(point, index)
    nearest.balance()
    groups = {}
    for index, point in enumerate(anchors):
        _, source, _ = nearest.find(point)
        for ref in garment.vertices[source].groups:
            if ref.weight <= .0:
                continue
            if ref.group not in groups:
                groups[ref.group] = device.vertex_groups.new(name=coat.vertex_groups[ref.group].name)
            groups[ref.group].add([index], ref.weight, "REPLACE")
    return device
