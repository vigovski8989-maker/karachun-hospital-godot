"""Local multiview proxy for checking the reference before rigging or game export."""
import json
import math
import struct

import cv2
import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter, map_coordinates
from skimage.measure import marching_cubes

from prepare_views import VIEWS, WORK

PIXELS_PER_METRE = 493.0
GROUND_ROW = 974.0
STEPS = (2.5, 2.25, 2.4)

def smoothstep(low, high, value):
    t = np.clip((value - low) / (high - low), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def load_views():
    records = {}
    for name, (low, _, center) in VIEWS.items():
        source = np.asarray(Image.open(WORK / f"{name}.png").convert("RGBA"))
        mask = source[..., 3] > 0
        if name == "right":
            lower = np.arange(mask.shape[0])[:, None] >= 947
            offset = np.arange(mask.shape[1])[None, :] + low - center
            mask = mask & ~(lower & ((offset < -54) | (offset > 115)))
        else:
            lower = np.arange(mask.shape[0])[:, None] >= 942
            offset = np.arange(mask.shape[1])[None, :] + low - center
            mask = mask & ~(lower & ((offset < -128) | (offset > 130) | ((offset > -40) & (offset < 37))))
        nearest = distance_transform_edt(~mask, return_distances=False, return_indices=True)
        colors = source[nearest[0], nearest[1], :3].astype(np.float32) / 255.0
        records[name] = (center - low, mask, colors)
    return records


def bounds(view, row, limits=None):
    center, mask, _ = view
    rr = min(max(0, int(round(row))), len(mask) - 1)
    # A small median line filter removes the source's isolated stitching pixels.
    idx = np.flatnonzero(mask[max(0, rr - 1):rr + 2].sum(axis=0) >= 2)
    idx = idx - center
    if limits is not None:
        idx = idx[(idx >= limits[0]) & (idx <= limits[1])]
    if len(idx) < 2:
        return None
    return float(idx[0]), float(idx[-1])


def averaged_ends(front, back, row, limits=None):
    a = bounds(front, row, limits)
    mirrored = (-limits[1], -limits[0]) if limits else None
    b = bounds(back, row, mirrored)
    if b is not None:
        b = (-b[1], -b[0])
    if a is None:
        return b
    if b is None:
        return a
    return (.84 * a[0] + .16 * b[0], .84 * a[1] + .16 * b[1])


def turntable_volume(views, detailed_head=None):
    x0, y0, z0 = -243.0, 12.0, -129.0
    xx = np.arange(x0, 244, STEPS[0], dtype=np.float32)
    yy = np.arange(y0, 987, STEPS[1], dtype=np.float32)
    zz = np.arange(z0, 145, STEPS[2], dtype=np.float32)
    x = xx[:, None]
    z = zz[None, :]
    field = np.full((len(xx), len(yy), len(zz)), -4.0, np.float32)

    def section(x_ends, z_ends, power=2.0, facial_relief=0.0):
        mid_x = .5 * (x_ends[0] + x_ends[1])
        mid_z = .5 * (z_ends[0] + z_ends[1])
        r_x = max(.7, (x_ends[1] - x_ends[0]) * .5)
        r_z = max(.7, (z_ends[1] - z_ends[0]) * .5)
        # The side silhouette defines the central profile. The cheek surface recedes
        # laterally at the nose and upper lip instead of inheriting their full depth.
        nose = facial_relief * smoothstep(7.0, 37.0, np.abs(x - mid_x))
        thickness = np.where(z >= mid_z, np.maximum(r_z * .6, r_z - nose), r_z)
        return 1.0 - (np.abs((x - mid_x) / r_x) ** power + np.abs((z - mid_z) / thickness) ** power)

    front, rear, profile = (views[name] for name in ("front", "back", "right"))
    for j, row in enumerate(yy):
        if not 25.0 <= row <= GROUND_ROW:
            continue
        front_ends = averaged_ends(front, rear, row)
        depth_ends = bounds(profile, row)
        if front_ends is None or depth_ends is None:
            continue
        row_field = np.full((len(xx), len(zz)), -4.0, np.float32)
        if row < 214:
            if detailed_head is not None:
                head_ends = averaged_ends(detailed_head["front"], detailed_head["back"], row)
                head_depth = bounds(detailed_head["right"], row)
                if head_ends and head_depth:
                    alpha = 1 - smoothstep(171, 205, row)
                    front_ends = np.array(front_ends) * (1 - alpha) + np.array(head_ends) * alpha
                    depth_ends = np.array(depth_ends) * (1 - alpha) + np.array(head_depth) * alpha
            power = 2.47 if 53 < row < 165 else 2.15
            relief = 13.0 * math.exp(-((row - 128.0) / 19.0) ** 2)
            row_field = section(front_ends, depth_ends, power, relief)
        elif row <= 690:
            width = float(np.interp(row, [214, 229, 255, 284, 317, 353, 388, 443, 504, 566, 631, 684],
                                    [114, 111, 102, 98, 96, 94, 92, 100, 111, 119, 125, 122]))
            ends = averaged_ends(front, rear, row, (-width, width))
            if ends:
                # Less rounded across the front, with room for the lapels and the loose coat.
                row_field = section(ends, depth_ends, 2.72)
            if row < 600:
                for side in [-1, 1]:
                    overlap = 15.0 - 17.0 * smoothstep(316.0, 364.0, row)
                    limits = sorted((side * (width - overlap), side * 232.0))
                    arm = averaged_ends(front, rear, row, limits)
                    if arm is None:
                        continue
                    width_here = max(1.5, arm[1] - arm[0])
                    midpoint = float(np.interp(row, [220, 285, 380, 460, 536, 593],
                                                    [-1.0, -4.0, 3.0, 12.0, 15.0, 19.0]))
                    radius = width_here * (.59 - .12 * smoothstep(440.0, 515.0, row))
                    arm_depth = (midpoint - radius, midpoint + radius)
                    row_field = np.maximum(row_field, section(arm, arm_depth, 2.14))
            # The open part of the coat is recessed toward the trousers.
            if 420 < row < 690 and ends:
                notch_width = float(np.interp(row, [420, 492, 602, 690], [9, 17, 21, 24]))
                notch_depth = float(np.interp(row, [420, 500, 580, 690], [4, 20, 43, 75]))
                slot = 1.0 - (np.abs(x) / notch_width) ** 2 - (
                    (z - depth_ends[1] - 4) / notch_depth) ** 2
                row_field = np.minimum(row_field, -slot)
        else:
            for side in [-1, 1]:
                limits = (-149.0, -5.0) if side < 0 else (5.0, 148.0)
                leg = averaged_ends(front, rear, row, limits)
                if leg is not None:
                    row_field = np.maximum(row_field, section(leg, depth_ends, 2.42 if row < 925 else 2.75))
        field[:, j, :] = np.maximum(-3.5, np.minimum(row_field, 1.0))

    field = gaussian_filter(field, (1.0, 1.13, 1.0))
    verts, faces, _, _ = marching_cubes(field, 0.0, spacing=STEPS, gradient_direction="ascent")
    pixels = verts + (x0, y0, z0)
    # World Y is up. The input photographs count their rows down.
    positions = ((pixels * (1, -1, 1)) + (0, GROUND_ROW, 0)) / PIXELS_PER_METRE
    faces = faces.astype(np.int64)
    triangle = positions[faces]
    volume = np.einsum("ij,ij->i", triangle[:, 0], np.cross(triangle[:, 1], triangle[:, 2])).sum()
    if volume < 0.0:
        faces = faces[:, [0, 2, 1]]
    return positions, faces, pixels


def vertex_normals(positions, faces):
    triangle = positions[faces]
    face_normals = np.cross(triangle[:, 1] - triangle[:, 0], triangle[:, 2] - triangle[:, 0])
    normal = np.zeros_like(positions)
    for corner in range(3):
        np.add.at(normal, faces[:, corner], face_normals)
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-9)
    return normal


def photo_colors(pixels, normals, views, *, front_face=False, hem=690.0):
    weights = np.column_stack((np.maximum(0.0, normals[:, 2]),
                               np.abs(normals[:, 0]),
                               np.maximum(0.0, -normals[:, 2]))) ** 3.4
    x, row, z = pixels.T
    # Blend by position around the brow, eyes and jaw, where rapidly changing normals
    # would otherwise repeat facial features from the second photograph.
    face = smoothstep(56.0, 76.0, row) * (1.0 - smoothstep(157.0, 170.0, row))
    face *= smoothstep(-5.0, 32.0, z) * (1.0 - smoothstep(46.0, 60.0, np.abs(x)))
    if front_face:
        # Keep both pupils and the mouth in the frontal projection. Blend into
        # the profile across the temple and ear, where no feature repeats.
        face = smoothstep(50.0, 74.0, row) * (1.0 - smoothstep(174.0, 190.0, row))
        face *= smoothstep(10.0, 36.0, z) * (1.0 - smoothstep(40.0, 59.0, np.abs(x - 5.0)))
    weights[:, 0] += face * 2.9
    weights[:, 1:] *= 1.0 - face[:, None] * .93
    # In the side photograph the nearer arm and hand cover the coat.
    # Keep the shirt, cuffs and pockets on their original front and back surfaces.
    torso = (row > 226) & (row < 680) & (np.abs(x) < 124.0)
    if front_face:
        torso_blend = smoothstep(178, 241, row) * (1 - smoothstep(hem - 18, hem + 7, row))
        torso_blend *= 1 - smoothstep(110, 136, np.abs(x))
        weights[:, 1] *= 1.0 - torso_blend * .97
        if hem < 600:
            # The near forearm hides the side of the scrubs and jeans. In that
            # band let front and back meet on the side without repeating a hand.
            occluded = smoothstep(265, 325, row) * (1 - smoothstep(559, 613, row))
            frontal = smoothstep(-31, 37, z)
            weights[:, 1] *= 1 - occluded
            weights[:, 0] += .94 * occluded * frontal
            weights[:, 2] += .94 * occluded * (1 - frontal)
    else:
        weights[torso, 1] = 0.0
    points = []
    for i, (name, coordinate) in enumerate((("front", pixels[:, 0]), ("right", pixels[:, 2]), ("back", -pixels[:, 0]))):
        center, mask, surface = views[name]
        if front_face and hem < 600 and i != 1:
            # Keep the side of the shirt inside the cloth rather than fetching
            # the bright one-pixel silhouette along the arm opening.
            side = smoothstep(65, 89, np.abs(x)) * (1 - smoothstep(117, 136, np.abs(x)))
            side *= smoothstep(299, 354, row) * (1 - smoothstep(509, 548, row))
            coordinate = coordinate - np.sign(coordinate) * 13.0 * side
            inside_leg = smoothstep(533, 560, row) * (1 - smoothstep(609, 641, row))
            coordinate += np.sign(coordinate) * inside_leg * np.maximum(28 - np.abs(coordinate), 0)
        coords = np.vstack((pixels[:, 1], center + coordinate))
        sample = np.column_stack([map_coordinates(surface[:, :, c], coords, order=1, mode="nearest", prefilter=False)
                                  for c in range(3)])
        if i == 1:
            hand_color = (sample[:, 0] - sample[:, 2] > .13) & (row > 482) & (row < 614)
            weights[torso & hand_color, i] = 0.0
            if front_face:
                hand = smoothstep(489, 506, row) * (1 - smoothstep(598, 615, row))
                hand *= smoothstep(-31, -21, z) * (1 - smoothstep(39, 57, z))
                weights[:, i] *= 1 - .99 * hand * (1 - smoothstep(107, 138, np.abs(x)))
        points.append(np.where(sample <= .04045, sample / 12.92, ((sample + .055) / 1.055) ** 2.4))
    neck = (row > 144.0) & (row < 190.0) & (z > -1.0)
    frontal_skin = points[0][:, 0] - points[0][:, 2] > .12
    side_skin = points[1][:, 0] - points[1][:, 2] > .11
    jaw = None
    if front_face and hem >= 680:
        # The coat appears earlier in the frontal silhouette than in profile.
        # On the side of the jaw sample within the exposed skin of the profile.
        jaw = smoothstep(137, 151, row) * (1 - smoothstep(176, 190, row))
        jaw *= smoothstep(29, 51, np.abs(x - 5)) * smoothstep(0, 29, z)
        side_points = jaw > 1e-4
        center, _, source = views["right"]
        limit = np.interp(row[side_points], [137, 166, 174, 180, 188], [63, 60, 47, 36, 31])
        coords = np.vstack((row[side_points], center + np.clip(z[side_points], 16, limit)))
        sample = np.column_stack([map_coordinates(source[:, :, c], coords, order=1, mode="nearest",
                                                   prefilter=False) for c in range(3)])
        skin = np.where(sample <= .04045, sample / 12.92, ((sample + .055) / 1.055) ** 2.4)
        points[1][side_points] = skin
    weights[neck & frontal_skin & ~side_skin, 1] *= .28 if front_face else 0.0
    # An exactly lateral vertex can lack front/back weights. Pick both adjacent views in that case.
    empty = weights.sum(axis=1) < 1e-6
    weights[empty, 0] = weights[empty, 2] = .5
    weights /= weights.sum(axis=1, keepdims=True)
    color = np.sum(np.stack(points, axis=1) * weights[:, :, None], axis=1)
    if jaw is not None:
        color += .94 * jaw[:, None] * (points[1] - color)
    return color


def write_glb(path, positions, faces, normals, colors, rig=None, *, uv=None, maps=None,
              frames=None, sole_color=(.075, .046, .031)):
    document = {"asset": {"version": "2.0", "generator": "Karachun multiview reconstruction"},
                "buffers": [], "bufferViews": [], "accessors": [], "meshes": [],
                "nodes": [{"name": "TherapistReferenceSurface", "mesh": 0}],
                "scenes": [{"nodes": [0]}], "scene": 0,
                "materials": [{"name": "ReferenceColors", "pbrMetallicRoughness": {
                    "metallicFactor": 0.0, "roughnessFactor": .88}}]}
    packed = bytearray()

    def buffer_view(buf, target=None):
        packed.extend(bytes((-len(packed)) % 4))
        view = {"buffer": 0, "byteOffset": len(packed), "byteLength": len(buf)}
        if target is not None:
            view["target"] = target
        packed.extend(buf)
        document["bufferViews"].append(view)
        return len(document["bufferViews"]) - 1

    def channel(value, shape, target, dtype, boundaries=False):
        accessor = {"bufferView": buffer_view(np.ascontiguousarray(value).tobytes(), target),
                    "componentType": dtype, "count": len(value), "type": shape}
        if boundaries:
            accessor["min"] = value.min(axis=0).tolist()
            accessor["max"] = value.max(axis=0).tolist()
        document["accessors"].append(accessor)
        return len(document["accessors"]) - 1

    def primitive(surface, material, textured):
        vertices, indices = np.unique(surface.ravel(), return_inverse=True)
        attrs = {
            "POSITION": channel(positions[vertices].astype("<f4"), "VEC3", 34962, 5126, True),
            "NORMAL": channel(normals[vertices].astype("<f4"), "VEC3", 34962, 5126),
        }
        if textured and uv is not None:
            attrs["TEXCOORD_0"] = channel(uv[vertices].astype("<f4"), "VEC2", 34962, 5126)
        elif textured:
            attrs["COLOR_0"] = channel(colors[vertices].astype("<f4"), "VEC3", 34962, 5126)
        if rig is not None:
            attrs["JOINTS_0"] = channel(joints[vertices].astype("<u2"), "VEC4", 34962, 5123)
            attrs["WEIGHTS_0"] = channel(weights[vertices].astype("<f4"), "VEC4", 34962, 5126)
        index_type = ("<u2", 5123) if len(vertices) <= 65536 else ("<u4", 5125)
        return {"attributes": attrs, "indices": channel(indices.astype(index_type[0]), "SCALAR", 34963, index_type[1]),
                "material": material}

    if rig is not None:
        nodes, skin, binding, joints, weights = rig
        skin["inverseBindMatrices"] = channel(binding.astype("<f4"), "MAT4", None, 5126)
        document["nodes"] = nodes
        document["skins"] = [skin]
        document["scenes"] = [{"nodes": [len(nodes) - 2]}]
        soles = (positions[faces, 1] < .029).all(axis=1)
        if not soles.any():
            soles = (positions[faces, 1] < float(positions[:, 1].min()) + .035).all(axis=1)
        if not soles.any():
            soles[int(np.argmin(positions[faces, 1].mean(axis=1)))] = True
        document["materials"].insert(0, {"name": "Boot Soles", "pbrMetallicRoughness": {
            "baseColorFactor": [*sole_color, 1], "metallicFactor": 0.0, "roughnessFactor": .96}})
        primitives = [primitive(faces[soles], 0, False), primitive(faces[~soles], 1, True)]
    else:
        primitives = [primitive(faces, 0, True)]
    if maps is not None:
        assert uv is not None
        document["images"] = [{"bufferView": buffer_view(data), "mimeType": mime} for data, mime in maps]
        document["textures"] = [{"source": i} for i in range(len(maps))]
        main = document["materials"][-1]
        main["name"] = "Fabric and Skin"
        main["pbrMetallicRoughness"].update({
            "baseColorTexture": {"index": 0},
            "metallicRoughnessTexture": {"index": 2},
            "roughnessFactor": 1.0,
        })
        main["normalTexture"] = {"index": 1, "scale": .28}
    if frames is not None:
        document["materials"].append({"name": "Eyeglass Frames", "pbrMetallicRoughness": {
            "baseColorFactor": [.044, .025, .017, 1], "metallicFactor": .48, "roughnessFactor": .37}})
        primitives.append(primitive(frames, len(document["materials"]) - 1, False))
    document["meshes"] = [{"primitives": primitives}]
    packed.extend(bytes((-len(packed)) % 4))
    document["buffers"] = [{"byteLength": len(packed)}]
    header = json.dumps(document, separators=(",", ":")).encode()
    header += b" " * ((-len(header)) % 4)
    path.write_bytes(struct.pack("<4sII", b"glTF", 2, 28 + len(header) + len(packed))
                     + struct.pack("<I4s", len(header), b"JSON") + header
                     + struct.pack("<I4s", len(packed), b"BIN\x00") + packed)


def main():
    reads = load_views()
    verts, faces, pixels = turntable_volume(reads)
    normals = vertex_normals(verts, faces)
    colors = photo_colors(pixels, normals, reads)
    write_glb(WORK / "multiview-probe.glb", verts, faces, normals, colors)
    np.savez_compressed(WORK / "multiview-probe.npz", verts=verts, faces=faces, pixels=pixels, normals=normals, colors=colors)
    print("Multiview probe", len(verts), "vertices", len(faces), "triangles",
          np.round(verts.min(0), 3).tolist(), np.round(verts.max(0), 3).tolist())


if __name__ == "__main__":
    cv2.setNumThreads(2)
    main()
