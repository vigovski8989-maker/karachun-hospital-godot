"""Fit the therapist's facial depth, bake a UV atlas and attach modeled frames."""
import argparse
import io
from pathlib import Path
import subprocess

import cv2
import numpy as np
from PIL import Image
from scipy.interpolate import PchipInterpolator, RBFInterpolator
from scipy.ndimage import distance_transform_edt, gaussian_filter
from scipy.spatial import cKDTree

from head_sheet import HeadSheet
from reconstruct import (
    GROUND_ROW, PIXELS_PER_METRE, WORK, load_views, photo_colors, smoothstep, turntable_volume,
    vertex_normals, write_glb,
)
from rig import bind_weights, decimate, fit_reference_pose, load_skeleton, main_shell

SIZE = 2048
FRONT_ORIGIN = 322.0
RIMS = ((306.25, 108.5, 14.4, 12.4), (347.75, 108.5, 14.75, 12.4))
BRIDGE = ((320.0, 105.0), (322.7, 102.5), (326.8, 101.7), (330.7, 102.5), (333.6, 105.0))


def image_space(positions):
    return positions * (PIXELS_PER_METRE, -PIXELS_PER_METRE, PIXELS_PER_METRE) + (0, GROUND_ROW, 0)


def world_space(points):
    return (points - (0, GROUND_ROW, 0)) / (PIXELS_PER_METRE, -PIXELS_PER_METRE, PIXELS_PER_METRE)


def face_depth(positions, guide, center=FRONT_ORIGIN, nose_depth=88.4):
    pixels = image_space(positions)
    x, row, depth = pixels.T
    chin_y = max(172.0, float(guide[152, 1])) if len(guide) > 152 else 172.0
    mask = (row > 58) & (row < chin_y + 20.0) & (depth > 12) & (np.abs(x - 5.0) < 59)
    front = pixels[mask]
    guide = guide[:468].copy()
    guide[:, 0] -= center
    calibrated_nose = nose_depth + .91 * guide[4, 2]
    # A frontal photograph supplies relative depth, while the nose tip anchors
    # it to the dedicated profile. Reject points beyond the front half of the head.
    use = (guide[:, 1] > 72) & (guide[:, 1] < chin_y + 6.0) & (np.abs(guide[:, 0] - 5.0) < 52)
    guide = guide[use]
    tree = cKDTree(front[:, :2])
    distances, indices = tree.query(guide[:, :2], k=5)
    closest = 1.0 / np.maximum(distances, .35) ** 2
    original = np.sum(front[indices, 2] * closest, axis=1) / closest.sum(axis=1)
    target = calibrated_nose - guide[:, 2] * .91
    delta = np.clip(target - original, -18, 18)
    interpolate = RBFInterpolator(guide[:, :2], delta, smoothing=13.0, neighbors=30)
    influence = smoothstep(57, 79, row[mask]) * (1 - smoothstep(chin_y + 4.0, chin_y + 19.0, row[mask]))
    influence *= 1 - smoothstep(38, 59, np.abs(x[mask] - 5.0))
    influence *= smoothstep(12, 38, depth[mask])
    depth[mask] += influence * .9 * interpolate(front[:, :2])
    return world_space(pixels)


def clean_frames(views):
    for name in ("front", "right"):
        center, mask, colors = views[name]
        source = np.rint(colors * 255).astype(np.uint8)
        rings = np.zeros(mask.shape, np.uint8)
        if name == "front":
            def local(point):
                return (round(point[0] - FRONT_ORIGIN + center), round(point[1]))

            for x, y, rx, ry in RIMS:
                cv2.ellipse(rings, local((x, y)), (round(rx), round(ry)), 0, 0, 360, 255, 4)
            for path in (BRIDGE, ((278, 102), (288, 104), (293, 103.5)),
                         ((361, 103), (366, 104), (373, 101.5))):
                cv2.polylines(rings, [np.array([local(p) for p in path])], False, 255, 4)
        else:
            for path in (((750, 100), (808, 105), (821, 105)), ((815, 94), (818, 100), (817, 109),
                         (815, 117), (812, 121), (810, 114), (810, 105), (815, 94))):
                cv2.polylines(rings, [np.array([(x - 617, y) for x, y in path])], False, 255, 4)
        # Preserve eyelashes and skin highlights outside the thin dark frame.
        dark = cv2.cvtColor(source, cv2.COLOR_RGB2GRAY) < 122
        remove = cv2.dilate((dark & (rings != 0)).astype(np.uint8), np.ones((3, 3), np.uint8))
        restored = cv2.inpaint(source, remove, 3, cv2.INPAINT_TELEA)
        views[name] = center, mask, restored.astype(np.float32) / 255.0


def clean_stethoscope(views):
    traces = {
        "front": (
            ((286, 170), (275, 182), (261, 205), (255, 242), (255, 246)),
            ((263, 278), (267, 261), (259, 247), (249, 247), (240, 253), (240, 278),
             (247, 303), (259, 319), (281, 321)),
            ((263, 272), (274, 289), (271, 315), (265, 327), (244, 327)),
            ((360, 169), (376, 181), (392, 212), (400, 249), (403, 274)),
        ),
        "right": (
            ((710, 173), (740, 181), (767, 203), (793, 227), (804, 249), (814, 280),
             (822, 313), (820, 329), (810, 328)),
            ((790, 238), (795, 257), (808, 281), (816, 307), (823, 326)),
        ),
        "back": (((1150, 193), (1173, 179), (1197, 171), (1221, 169),
                  (1247, 172), (1270, 179), (1290, 192)),),
    }
    for (name, paths), left in zip(traces.items(), (75, 617, 979)):
        center, mask, colors = views[name]
        source = np.rint(colors * 255).astype(np.uint8)
        patch = np.zeros(mask.shape, np.uint8)
        for path in paths:
            points = np.asarray(path, np.int32) - (left, 0)
            cv2.polylines(patch, [points.astype(np.int32)], False, 255, 12)
        if name == "front":
            cv2.ellipse(patch, (400 - left, 283), (18, 18), 0, 0, 360, 255, -1)
        elif name == "right":
            cv2.ellipse(patch, (827 - left, 281), (10, 15), 0, 0, 360, 255, -1)
        restored = cv2.inpaint(source, patch, 6, cv2.INPAINT_TELEA)
        views[name] = center, mask, restored.astype(np.float32) / 255.0


def frame_mesh(positions):
    pixels = image_space(positions)
    x, row, z = pixels.T
    front = pixels[(row > 88) & (row < 128) & (z > 26)]
    tree = cKDTree(front[:, :2])

    def on_face(xy, gap):
        points = np.asarray(xy, dtype=float) - (FRONT_ORIGIN, 0)
        distance, indices = tree.query(points, k=6)
        weight = 1.0 / np.maximum(.8, distance) ** 2
        depth = np.sum(front[indices, 2] * weight, axis=1) / weight.sum(axis=1)
        return world_space(np.column_stack((points, depth + gap)))

    parts = []

    def tube(curve, radius, closed=False):
        steps = 8
        if closed:
            tangent = np.roll(curve, -1, axis=0) - np.roll(curve, 1, axis=0)
        else:
            tangent = np.gradient(curve, axis=0)
        tangent /= np.linalg.norm(tangent, axis=1, keepdims=True)
        radial = np.cross(tangent, (0, 1, .9))
        radial /= np.linalg.norm(radial, axis=1, keepdims=True)
        other = np.cross(tangent, radial)
        theta = np.arange(steps) * (2 * np.pi / steps)
        vertices = curve[:, None, :] + radius * (
            np.cos(theta)[None, :, None] * radial[:, None, :]
            + np.sin(theta)[None, :, None] * other[:, None, :]
        )
        triangles = []
        for i in range(len(curve) if closed else len(curve) - 1):
            next_row = (i + 1) % len(curve)
            for j in range(steps):
                next_col = (j + 1) % steps
                a, b = i * steps + j, i * steps + next_col
                c, d = next_row * steps + j, next_row * steps + next_col
                triangles.extend(((a, b, c), (b, d, c)))
        parts.append((vertices.reshape(-1, 3), np.asarray(triangles)))

    t = np.arange(72) * 2 * np.pi / 72
    endpoints = []
    for cx, cy, rx, ry in RIMS:
        uv = np.column_stack((cx + rx * np.cos(t), cy + ry * np.sin(t)))
        # Each lens sits in a lightly curved rim. Keep all sampled skin behind it.
        surface = on_face(uv, 0)
        rim = surface.copy()
        rim[:, 2] = surface[:, 2].max() + .004 - .007 * (np.cos(t) * np.sign(cx - FRONT_ORIGIN))
        tube(rim, .0012, True)
        inner = 39 if cx > FRONT_ORIGIN else len(t) - 3
        endpoints.append(rim[inner])
        out = 0 if cx > FRONT_ORIGIN else len(t) // 2
        tip = rim[out]
        sign = np.sign(cx - FRONT_ORIGIN)
        route = np.vstack((tip, tip + (sign * .007, .001, -.012),
                           (sign * .093 + .008, tip[1] + .002, .066),
                           (sign * .108 + .008, tip[1] + .002, .020),
                           (sign * .104 + .008, tip[1] - .007, -.014)))
        curve = PchipInterpolator(np.arange(len(route)), route)(np.linspace(0, len(route) - 1, 25))
        tube(curve, .00135)
    bridge = on_face(BRIDGE, 3.2)
    bridge[0], bridge[-1] = endpoints
    bridge[1, 2] = .7 * bridge[0, 2] + .3 * bridge[2, 2]
    bridge[-2, 2] = .7 * bridge[-1, 2] + .3 * bridge[2, 2]
    tube(bridge, .0012)
    offset = len(positions)
    vertices, triangles = [], []
    for part, faces in parts:
        vertices.append(part)
        triangles.append(faces + offset)
        offset += len(part)
    return np.concatenate(vertices), np.concatenate(triangles)


def bake_texels(positions, triangles, uv, normals, views, hem=690.0, detailed_head=None, atlas_size=SIZE):
    surface = np.zeros((atlas_size, atlas_size, 6), dtype=np.float32)
    covered = np.zeros((atlas_size, atlas_size), dtype=bool)
    attrs = np.column_stack((image_space(positions), normals)).astype(np.float32)
    coords = uv * atlas_size - .5
    for face in triangles:
        (ax, ay), (bx, by), (cx, cy) = coords[face]
        abx, aby, acx, acy = bx - ax, by - ay, cx - ax, cy - ay
        det = abx * acy - aby * acx
        if abs(det) < 1e-6:
            continue
        x0, x1 = max(0, int(np.ceil(min(ax, bx, cx)))), min(atlas_size, int(max(ax, bx, cx)) + 1)
        y0, y1 = max(0, int(np.ceil(min(ay, by, cy)))), min(atlas_size, int(max(ay, by, cy)) + 1)
        if x0 >= x1 or y0 >= y1:
            continue
        yy, xx = np.ogrid[y0:y1, x0:x1]
        u = ((xx - ax) * acy - (yy - ay) * acx) / det
        v = (abx * (yy - ay) - aby * (xx - ax)) / det
        inside = (u >= -1e-5) & (v >= -1e-5) & (u + v <= 1.00001)
        a, b, c = attrs[face]
        surface[y0:y1, x0:x1][inside] = a + (b - a) * u[inside, None] + (c - a) * v[inside, None]
        covered[y0:y1, x0:x1] |= inside
    xyz, normal = np.hsplit(surface[covered], 2)
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-6)
    albedo = np.concatenate([photo_colors(p, n, views, front_face=True, hem=hem)
                             for p, n in zip(np.array_split(xyz, 12), np.array_split(normal, 12))])
    if detailed_head is not None:
        albedo = detailed_head.tint(albedo, xyz)
    albedo = np.where(albedo < .0031308, albedo * 12.92, 1.055 * albedo**(1 / 2.4) - .055)
    row = xyz[:, 1]
    warm = albedo[:, 0] > albedo[:, 2] + .15
    skin = warm & ((row < 200) | ((row > 490) & (row < 600) & (np.abs(xyz[:, 0]) > 160)))
    leather = row > 914
    roughness = np.where(skin, .62, np.where(leather, .57, .86))
    rng = np.random.default_rng(14)
    # Subtle microstructure in the normal texture avoids a glossy vinyl coat.
    thread = gaussian_filter(rng.normal(0, 1, (atlas_size, atlas_size)).astype(np.float32), .55)
    slope_y, slope_x = np.gradient(thread)
    strength = np.where(skin, .08, np.where(leather, .06, .17))
    encoded = np.column_stack((.5 + slope_x[covered] * strength,
                               .5 + slope_y[covered] * strength, np.ones(len(strength))))
    mr = np.column_stack((np.ones(len(roughness)), roughness, np.zeros(len(roughness))))
    nearest = distance_transform_edt(~covered, return_distances=False, return_indices=True)
    maps = []
    jpeg_q = 90 if atlas_size < SIZE else 93
    for values, fmt in ((albedo, "JPEG"), (encoded, "PNG"), (mr, "PNG")):
        atlas = np.zeros((atlas_size, atlas_size, 3), np.uint8)
        atlas[covered] = np.rint(np.clip(values, 0, 1) * 255).astype(np.uint8)
        atlas = atlas[nearest[0], nearest[1]]
        data = io.BytesIO()
        image = Image.fromarray(atlas)
        if fmt == "PNG":
            image = image.resize((atlas_size // 2, atlas_size // 2), Image.Resampling.LANCZOS)
        image.save(data, fmt, quality=jpeg_q, subsampling=0)
        maps.append((data.getvalue(), "image/jpeg" if fmt == "JPEG" else "image/png"))
    print("TEXTURES_OK", int(covered.sum()), [len(data) for data, _ in maps], flush=True)
    return maps


def unwrap_mesh(positions, faces, interpreter, workspace):
    request = workspace / "unwrap-input.npz"
    response = workspace / "unwrap-result.npz"
    np.savez(request, positions=positions.astype(np.float32), triangles=faces.astype(np.uint32))
    subprocess.run([str(interpreter.resolve()), str(Path(__file__).with_name("unwrap.py")),
                    str(request), str(response)], check=True)
    with np.load(response) as result:
        return tuple(result[k] for k in ("mapping", "indices", "uv"))


def unwrap_therapist(positions, faces, interpreter, workspace):
    # A continuous chart keeps the face together. Very small disconnected UV
    # charts can otherwise lack a single texel and pick up the adjacent coat.
    head_faces = (positions[faces, 1] >= 1.529).all(axis=1)
    mapping, body, uv = unwrap_mesh(positions, faces[~head_faces], interpreter, workspace)
    uv[:, 1] *= .72
    head = faces[head_faces]
    vertices = np.unique(head)
    x, height, depth = positions[vertices].T
    level = np.floor(height * 330).astype(int)
    levels, bands = np.unique(level, return_inverse=True)
    center = []
    for coordinate in (x, depth):
        low, high = np.full(len(levels), np.inf), np.full(len(levels), -np.inf)
        np.minimum.at(low, bands, coordinate)
        np.maximum.at(high, bands, coordinate)
        center.append(np.interp(height, levels / 330, (low + high) * .5))
    u = .5 + np.arctan2(x - center[0], depth - center[1]) / (2 * np.pi)
    xy = np.zeros((len(positions), 2))
    xy[vertices] = np.column_stack((u, (height.max() - height) / np.ptp(height)))
    chart = xy[head, 0]
    seam = (np.ptp(chart, axis=1) > .5)[:, None] & (chart < .5)
    labels = np.column_stack((head.ravel(), seam.ravel()))
    vertex_keys, indices = np.unique(labels, axis=0, return_inverse=True)
    chart_uv = xy[vertex_keys[:, 0]].copy()
    unwrapped = chart_uv[:, 0] + vertex_keys[:, 1]
    chart_uv[:, 0] = .035 + .935 * unwrapped / max(1.15, unwrapped.max())
    chart_uv[:, 1] = .749 + .238 * chart_uv[:, 1]
    return (np.concatenate((mapping, vertex_keys[:, 0])),
            np.concatenate((body, indices.reshape(-1, 3) + len(mapping))),
            np.concatenate((uv, chart_uv)))


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--unwrap-python", required=True, type=Path)
    args.add_argument("--landmarks", required=True, type=Path)
    args.add_argument("--head-landmarks", type=Path)
    args.add_argument("--output", required=True, type=Path)
    options = args.parse_args()
    views = load_views()
    head = HeadSheet() if options.head_landmarks else None
    if head is not None:
        shell, triangles, _ = turntable_volume(views, head.body_masks(views))
        positions, faces = main_shell(shell, triangles)
        with np.load(options.head_landmarks) as measured:
            guide = head.body_landmarks(measured["front"])
        positions = face_depth(positions, guide)
        positions = world_space(head.ear_relief(image_space(positions)))
    else:
        with np.load(WORK / "multiview-probe.npz") as raw, np.load(options.landmarks) as landmarks:
            positions, faces = main_shell(raw["verts"], raw["faces"])
            positions = face_depth(positions, landmarks["front"])
    positions, faces, _ = decimate(positions, faces, keep_head=head is not None)
    normal = vertex_normals(positions, faces)
    unwrap = unwrap_therapist if head is not None else unwrap_mesh
    mapping, triangles, uv = unwrap(positions, faces, options.unwrap_python, options.output.parent)
    clean_frames(views)
    if head is not None:
        clean_stethoscope(views)
    maps = bake_texels(positions[mapping], triangles, uv, normal[mapping], views, detailed_head=head)
    nodes, skin, names, rest = load_skeleton()
    binding = fit_reference_pose(names, rest)
    inverse_bind = np.linalg.inv(binding).transpose(0, 2, 1).reshape(len(binding), 16)
    joints, weights = bind_weights(positions[mapping], names)
    glasses, frame_faces = frame_mesh(positions[mapping])
    head_joint = np.full((len(glasses), 4), names["Head"], np.uint16)
    head_weight = np.tile([1., 0., 0., 0.], (len(glasses), 1))
    write_glb(options.output, np.concatenate((positions[mapping], glasses)), triangles,
              np.concatenate((normal[mapping], vertex_normals(glasses, frame_faces - len(mapping)))), None,
              (nodes, skin, inverse_bind, np.concatenate((joints, head_joint)), np.concatenate((weights, head_weight))),
              uv=uv, maps=maps, frames=frame_faces)
    print("THERAPIST_OK", options.output, len(triangles), len(frame_faces), flush=True)


if __name__ == "__main__":
    cv2.setNumThreads(3)
    main()
