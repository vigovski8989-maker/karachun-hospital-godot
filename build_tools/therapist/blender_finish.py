"""Create the editable therapist master and export it with the game rig."""
import argparse
from collections import defaultdict
import math
from pathlib import Path
import sys

import bpy
from mathutils import Quaternion, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from blender_stethoscope import add_stethoscope


ROOT = Path(__file__).resolve().parents[2]


def fade(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def smooth_jaw(mesh):
    # UV boundaries may have duplicated vertices. Smooth their common point
    # once so the corresponding loops stay coincident on both charts.
    positions = {}
    indices = []
    neighbours = defaultdict(set)
    for vertex in mesh.vertices:
        key = tuple(round(x, 6) for x in vertex.co)
        positions.setdefault(key, vertex.co.copy())
        indices.append(key)
    for face in mesh.polygons:
        if mesh.materials[face.material_index].name.startswith("Eyeglass"):
            continue
        loop = list(face.vertices)
        for a, b in zip(loop, loop[1:] + loop[:1]):
            ka, kb = indices[a], indices[b]
            neighbours[ka].add(kb)
            neighbours[kb].add(ka)
    brush = {}
    for key in neighbours:
        x, y, z = key
        jaw = fade(1.565, 1.619, z) * (1 - fade(1.685, 1.722, z))
        jaw *= fade(-.018, .069, -y) * (1 - fade(.053, .111, abs(x)))
        if jaw > .01:
            brush[key] = .72 * jaw
    for _ in range(10):
        relaxed = {}
        for key, influence in brush.items():
            around = neighbours[key]
            mean = sum((positions[k] for k in around), Vector()) / len(around)
            relaxed[key] = positions[key].lerp(mean, influence)
        positions.update(relaxed)
    for vertex, key in zip(mesh.vertices, indices):
        if key in brush:
            vertex.co = positions[key]


def refine_coat(model):
    hips = model.vertex_groups.get("pelvis")
    legs = [(model.vertex_groups[f"thigh_{side}"], model.vertex_groups[f"calf_{side}"])
            for side in ("l", "r")]
    for vertex in model.data.vertices:
        x, y, z = vertex.co
        hem = fade(.55, .597, z) * (1 - fade(.73, .82, z))
        if hem <= .0 or abs(x) > .25:
            continue
        current = {g.group: g.weight for g in vertex.groups}
        # Along the coat's outer hem, keep the calf from pulling a sharp fold
        # into the kneecap. The rear vent takes some motion from the pelvis.
        outer_panel = fade(.043, .13, abs(x))
        rear_vent = fade(.038, .115, y) * (1 - fade(.055, .139, abs(x)))
        for thigh, calf in legs:
            amount = current.get(calf.index, 0.0) * hem * (.64 * outer_panel + .20 * rear_vent)
            if amount <= 1e-5:
                continue
            current[calf.index] -= amount
            current[thigh.index] = current.get(thigh.index, 0.0) + amount * (1 - rear_vent)
            current[hips.index] = current.get(hips.index, 0.0) + amount * rear_vent
        keep = sorted(current.items(), key=lambda group: group[1], reverse=True)[:4]
        total = sum(weight for _, weight in keep)
        for group in list(vertex.groups):
            model.vertex_groups[group.group].remove([vertex.index])
        for group, weight in keep:
            if weight > 0:
                model.vertex_groups[group].add([vertex.index], weight / total, "REPLACE")


def round_shoe_toes(mesh):
    for vertex in mesh.vertices:
        x, y, z = vertex.co
        vamp = fade(.045, .173, -y) * (1 - fade(.066, .119, z))
        if vamp <= 0:
            continue
        center = math.copysign(.165 + .019 * fade(.06, .19, -y), x)
        vertex.co.x = x + (center - x) * .17 * vamp
        vertex.co.z = z + .026 * vamp


def reference_image(scene):
    reference = bpy.data.collections.new("Эталон терапевта")
    scene.collection.children.link(reference)
    art = bpy.data.images.load(str(ROOT / "docs" / "therapist-reference.png"), check_existing=True)
    art.pack()
    display = bpy.data.objects.new("Утверждённый рисунок", None)
    reference.objects.link(display)
    display.empty_display_type = "IMAGE"
    display.data = art
    display.empty_display_size = 2.02
    display.rotation_euler.x = math.pi / 2
    display.location = (1.39, 0, .97)
    display.empty_image_depth = "BACK"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("blend", type=Path)
    parser.add_argument("glb", type=Path)
    parser.add_argument("--modeled-details", action="store_true")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(args.source.resolve()), import_pack_images=True,
                              disable_bone_shape=True, merge_vertices=args.modeled_details)
    model = bpy.data.objects["TherapistReferenceSurface"]
    rig = model.parent
    if len(rig.data.bones) != 65 or len(model.data.materials) != 3:
        raise ValueError("Expected a three-surface character on the existing 65-bone rig")
    smooth_jaw(model.data)
    refine_coat(model)
    parts = [model, rig]
    if args.modeled_details:
        round_shoe_toes(model.data)
        parts.append(add_stethoscope(model, rig))
    model.data.update()
    bpy.ops.object.select_all(action="DESELECT")
    for obj in parts:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = model
    # Keep the imported local bone axes and all named animation targets.
    bpy.ops.export_scene.gltf(filepath=str(args.glb.resolve()), export_format="GLB",
                              use_selection=True, export_animations=False, export_leaf_bone=False,
                              export_def_bones=False, export_tangents=True, export_image_format="AUTO")
    reference_image(bpy.context.scene)
    rig.data.pose_position = "REST"
    rig.hide_set(True)
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type == "VIEW_3D":
                area.spaces.active.region_3d.view_rotation = Quaternion((1, 0, 0), math.pi / 2)
                area.spaces.active.region_3d.view_perspective = "ORTHO"
                area.spaces.active.region_3d.view_location = Vector((.60, 0, .99))
                area.spaces.active.region_3d.view_distance = 3.55
                area.spaces.active.shading.color_type = "TEXTURE"
    bpy.ops.wm.save_as_mainfile(filepath=str(args.blend.resolve()), compress=True)
    print("BLENDER_OK", len(rig.data.bones), len(model.data.vertices), len(model.data.polygons))


if __name__ == "__main__":
    main()
