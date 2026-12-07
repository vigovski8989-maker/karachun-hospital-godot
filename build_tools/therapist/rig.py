"""Fit the reconstructed A-pose to the game's existing animation skeleton."""
import copy
import json
import struct
from prepare_views import ROOT

import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial.transform import Rotation

from reconstruct import (
    WORK, GROUND_ROW, PIXELS_PER_METRE, load_views, photo_colors, smoothstep,
    vertex_normals, write_glb,
)



def load_skeleton():
    data = (ROOT / "assets" / "chars" / "doctor.glb").read_bytes()
    n = struct.unpack_from("<I", data, 12)[0]
    source = json.loads(data[20:20 + n])
    binary = data[28 + n:]
    skin = copy.deepcopy(source["skins"][0])
    ids = skin["joints"]
    access = source["accessors"][skin["inverseBindMatrices"]]
    view = source["bufferViews"][access["bufferView"]]
    offset = view.get("byteOffset", 0) + access.get("byteOffset", 0)
    inverse = np.frombuffer(binary, dtype="<f4", count=len(ids) * 16, offset=offset).reshape(-1, 4, 4)
    rest = np.linalg.inv(inverse.transpose(0, 2, 1))
    names = {source["nodes"][node]["name"]: index for index, node in enumerate(ids)}
    nodes = copy.deepcopy(source["nodes"][:max(ids) + 1])
    armature = copy.deepcopy(source["nodes"][source["scenes"][0]["nodes"][0]])
    armature["children"] = [len(nodes) + 1] + [i for i in armature["children"] if i in ids]
    nodes.extend([armature, {"name": "TherapistReferenceSurface", "mesh": 0, "skin": 0}])
    return nodes, skin, names, rest


def align_segment(old_start, old_tip, new_start, new_tip):
    a = old_tip[:3, 3] - old_start[:3, 3]
    b = new_tip - new_start
    ar = a / np.linalg.norm(a)
    br = b / np.linalg.norm(b)
    axis = np.cross(ar, br)
    rad = np.arctan2(np.linalg.norm(axis), np.dot(ar, br))
    rotation = Rotation.from_rotvec(axis * rad / max(np.linalg.norm(axis), 1e-9)).as_matrix()
    result = old_start.copy()
    result[:3, :3] = rotation @ old_start[:3, :3]
    result[:3, 3] = new_start
    return result


REFERENCE_LIMBS = {
    "shoulder": (.226, 1.477, -.020), "elbow": (.301, 1.190, -.004),
    "wrist": (.384, .945, .025), "fingertips": (.418, .795, .036),
    "hip": (.112, .984, -.051), "knee": (.128, .547, -.045),
    "ankle": (.154, .087, -.083), "toe": (.173, .017, .096),
}


def fit_reference_pose(names, rest, limbs=REFERENCE_LIMBS):
    ref = rest.copy()
    for sign, side in [(1.0, "l"), (-1.0, "r")]:
        upper, lower, hand = [names[name + "_" + side] for name in ("upperarm", "lowerarm", "hand")]
        shoulder, elbow, wrist, fingertips = (
            np.array(limbs[part]) * (sign, 1, 1) for part in ("shoulder", "elbow", "wrist", "fingertips")
        )
        ref[upper] = align_segment(rest[upper], rest[lower], shoulder, elbow)
        ref[lower] = align_segment(rest[lower], rest[hand], elbow, wrist)
        ref[hand] = align_segment(rest[hand], rest[names["middle_03_" + side]], wrist, fingertips)
        for name, i in names.items():
            if name.endswith("_" + side) and name.startswith(("thumb_", "index_", "middle_", "ring_", "pinky_")):
                ref[i] = ref[hand] @ np.linalg.inv(rest[hand]) @ rest[i]
        thigh, calf, foot, ball = [names[name + "_" + side] for name in ("thigh", "calf", "foot", "ball")]
        hip, knee, ankle, toe = (
            np.array(limbs[part]) * (sign, 1, 1) for part in ("hip", "knee", "ankle", "toe")
        )
        ref[thigh] = align_segment(rest[thigh], rest[calf], hip, knee)
        ref[calf] = align_segment(rest[calf], rest[foot], knee, ankle)
        ref[foot] = align_segment(rest[foot], rest[ball], ankle, toe)
        ref[ball] = ref[foot] @ np.linalg.inv(rest[foot]) @ rest[ball]
    return ref


def main_shell(positions, faces):
    arcs = faces[:, (0, 1, 2)].ravel()
    ends = faces[:, (1, 2, 0)].ravel()
    graph = coo_matrix((np.ones(len(arcs), np.uint8), (arcs, ends)), shape=(len(positions), len(positions)))
    _, labels = connected_components(graph, directed=False)
    masses = np.bincount(labels)
    # Large connected pieces are retained. Tiny isolated pixels near the contour are not part of the model.
    keep = masses[labels] >= 400
    remap = keep.cumsum() - 1
    trimmed = remap[faces[keep[faces].all(axis=1)]]
    return positions[keep], trimmed


def decimate(positions, faces, *, body_grid=.0114, keep_head=False, preserve_grid=.0051):
    y = positions[:, 1]
    hands = (y > .74) & (y < .96) & (np.abs(positions[:, 0]) > .33)
    preserve = (y >= 1.545) | hands
    width = np.where(preserve, preserve_grid, body_grid)
    idx = np.floor(positions / width[:, None]).astype(np.int32)
    group = preserve.astype(np.int32)
    if keep_head:
        # Voxel clustering can collapse narrow triangles around lips and the
        # underside of the jaw. Keep the continuous source topology there.
        head = y >= 1.529
        group[head] = np.flatnonzero(head) + 2
    keys = np.column_stack((idx, group))
    _, inverse, masses = np.unique(keys, return_inverse=True, return_counts=True, axis=0)
    averaged = np.zeros((len(masses), 3), np.float64)
    np.add.at(averaged, inverse, positions)
    averaged /= masses[:, None]
    triangles = inverse[faces]
    valid = (triangles[:, 0] != triangles[:, 1]) & (triangles[:, 0] != triangles[:, 2]) & (triangles[:, 1] != triangles[:, 2])
    triangles = triangles[valid]
    _, unique = np.unique(np.sort(triangles, axis=1), return_index=True, axis=0)
    triangles = triangles[np.sort(unique)]
    # A projection lookup uses the original camera calibration after decimation.
    photo = averaged * (PIXELS_PER_METRE, -PIXELS_PER_METRE, PIXELS_PER_METRE) + (0, GROUND_ROW, 0)
    return averaged, triangles, photo


def bind_weights(positions, names, limbs=REFERENCE_LIMBS, torso_profile=None):
    x, y, z = positions.T
    row = GROUND_ROW - y * PIXELS_PER_METRE
    absolute = np.abs(x)
    weights = np.zeros((len(x), len(names)), np.float32)
    # Each layer transfers weight from the lower body toward the matching bone.
    backbone = [
        (.94, 1.11, "pelvis"), (1.015, 1.21, "spine_01"), (1.105, 1.34, "spine_02"),
        (1.24, 1.56, "spine_03"), (1.49, 1.64, "neck_01"),
    ]
    for start, end, name in backbone:
        middle = (start + end) * .5
        weights[:, names[name]] = smoothstep(start, middle, y) * (1.0 - smoothstep(middle, end, y))
    weights[:, names["pelvis"]] += 1.0 - smoothstep(.935, 1.02, y)
    weights[:, names["Head"]] = smoothstep(1.535, 1.644, y)
    weights /= np.maximum(weights.sum(axis=1, keepdims=True), 1e-9)

    hip_y, knee_y, ankle_y = (limbs[part][1] for part in ("hip", "knee", "ankle"))
    hips = 1.0 - smoothstep(hip_y - .149, hip_y + .071, y)
    # Move the outside of each coat panel with the corresponding hip while the rear centre drapes.
    if torso_profile is None:
        hips *= .40 + .60 * smoothstep(.026, .143, absolute)
        hips = np.maximum(hips, 1.0 - smoothstep(.529, .73, y))
    weights *= (1.0 - hips[:, None])
    side_mix = smoothstep(-.068, .068, x)
    knees = 1.0 - smoothstep(knee_y - .089, knee_y + .089, y)
    ankles = 1.0 - smoothstep(ankle_y + .014, ankle_y + .103, y)
    soles = .79 * smoothstep(.031, .119, z)
    for side, portion in (("l", side_mix), ("r", 1.0 - side_mix)):
        amount = hips * portion
        weights[:, names["thigh_" + side]] += amount * (1.0 - knees)
        weights[:, names["calf_" + side]] += amount * knees * (1.0 - ankles)
        weights[:, names["foot_" + side]] += amount * ankles * (1.0 - soles)
        weights[:, names["ball_" + side]] += amount * ankles * soles

    width = np.interp(row, [214, 229, 255, 284, 317, 353, 388, 443, 504, 566, 631],
                      [114, 111, 102, 98, 96, 94, 92, 100, 111, 119, 125]) / PIXELS_PER_METRE
    if torso_profile is not None:
        width = np.interp(row, torso_profile[:, 0], torso_profile[:, 1]) / PIXELS_PER_METRE
    sleeves = smoothstep(-.044, .023, absolute - width)
    tip_y, shoulder_y, elbow_y, wrist_y = (
        limbs[part][1] for part in ("fingertips", "shoulder", "elbow", "wrist"))
    sleeves *= smoothstep(tip_y - .056, tip_y - .018, y)
    sleeves *= 1.0 - smoothstep(shoulder_y + .008, shoulder_y + .071, y)
    chest = smoothstep(.027, .079, z) * (1.0 - smoothstep(.167, .242, absolute))
    chest *= smoothstep(1.135, 1.249, y)
    sleeves *= 1.0 - chest
    # Below the shoulder the sleeve and the coat are separated by an actual opening.
    sleeves = np.maximum(sleeves, ((y < elbow_y + .039) & (y > tip_y - .035)
                                  & (absolute > width + .036)).astype(float))
    weights *= (1.0 - sleeves[:, None])
    elbows = 1.0 - smoothstep(elbow_y - .054, elbow_y + .070, y)
    hands = 1.0 - smoothstep(wrist_y - .026, wrist_y + .035, y)
    for side, side_mask in (("l", x >= 0.0), ("r", x < 0.0)):
        amount = sleeves * side_mask
        weights[:, names["upperarm_" + side]] += amount * (1.0 - elbows)
        weights[:, names["lowerarm_" + side]] += amount * elbows * (1.0 - hands)
        weights[:, names["hand_" + side]] += amount * hands

    joints = np.argsort(weights, axis=1)[:, -4:][:, ::-1]
    selected = np.take_along_axis(weights, joints, axis=1)
    selected /= np.maximum(selected.sum(axis=1, keepdims=True), 1e-9)
    assert np.allclose(selected.sum(axis=1), 1.0)
    return joints, selected


def main():
    with np.load(WORK / "multiview-probe.npz") as source:
        positions, triangles = main_shell(source["verts"], source["faces"])
    positions, triangles, pixels = decimate(positions, triangles)
    normal = vertex_normals(positions, triangles)
    colors = photo_colors(pixels, normal, load_views())
    nodes, skin, names, rest = load_skeleton()
    bind = fit_reference_pose(names, rest)
    inverse_bind = np.linalg.inv(bind).transpose(0, 2, 1).reshape(len(bind), 16)
    joints, weights = bind_weights(positions, names)
    write_glb(ROOT / "assets" / "chars" / "clinic" / "therapist_reference.glb", positions, triangles, normal, colors,
              (nodes, skin, inverse_bind, joints, weights))
    print("RIG_OK", len(positions), len(triangles), len(skin["joints"]))


if __name__ == "__main__":
    main()
