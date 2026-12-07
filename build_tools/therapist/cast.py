"""Reconstruct other clinic characters from their own aligned turnarounds."""
import argparse
from pathlib import Path

import cv2
import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter
from skimage.measure import marching_cubes

from finish import bake_texels, face_depth, unwrap_mesh, world_space
from prepare_views import ROOT, isolate
from reconstruct import averaged_ends, bounds, smoothstep, vertex_normals, write_glb
from rig import bind_weights, decimate, fit_reference_pose, load_skeleton, main_shell


# Coordinates correspond to the separate front and profile drawings. Limb
# guides in Blender's A-pose can be edited independently of the animation rig.
CAST = {
    "nurse": {
        "name": "NurseReferenceSurface",
        "views": ((41, 551, 298), (620, 900, 749), (977, 1499, 1240)),
        "head_end": 204, "hem": 513, "tail": 569,
        "width": ((202, 102), (232, 93), (292, 81), (330, 75), (369, 74),
                  (401, 84), (444, 99), (508, 112), (543, 113)),
        "limbs": {
            "shoulder": (.183, 1.515, -.043), "elbow": (.289, 1.251, -.030),
            "wrist": (.398, 1.009, .016), "fingertips": (.414, .835, .027),
            "hip": (.108, .961, -.057), "knee": (.126, .520, -.043),
            "ankle": (.155, .086, -.065), "toe": (.159, .020, .126),
        },
        "sole": (.55, .48, .38),
    },
    "nurse_v1": {
        "name": "NurseReferenceSurface",
        "views": ((40, 550, 294), (630, 900, 758), (980, 1500, 1241)),
        "head_end": 200, "hem": 518, "tail": 570,
        "width": ((198, 102), (232, 94), (292, 80), (330, 74), (372, 73),
                  (404, 83), (448, 98), (508, 110), (545, 111)),
        "limbs": {
            "shoulder": (.180, 1.515, -.038), "elbow": (.274, 1.254, -.026),
            "wrist": (.398, 1.012, .016), "fingertips": (.412, .836, .025),
            "hip": (.108, .961, -.038), "knee": (.125, .519, -.024),
            "ankle": (.149, .087, -.038), "toe": (.152, .020, .145),
        },
        "sole": (.62, .57, .50),
    },
    "receptionist_v1": {
        "name": "ReceptionistReferenceSurface",
        "views": ((40, 550, 292), (620, 910, 758), (980, 1500, 1244)),
        "head_end": 198, "hem": 502, "tail": 570,
        "width": ((198, 95), (232, 92), (292, 84), (330, 85), (372, 88),
                  (404, 96), (444, 108), (476, 115), (512, 120), (568, 122)),
        "limbs": {
            "shoulder": (.180, 1.515, -.035), "elbow": (.266, 1.254, -.024),
            "wrist": (.398, 1.010, .016), "fingertips": (.412, .832, .025),
            "hip": (.108, .961, -.038), "knee": (.128, .519, -.020),
            "ankle": (.150, .089, -.035), "toe": (.152, .020, .140),
        },
        "sole": (.21, .16, .13),
    },
    "orderly_v1": {
        "name": "OrderlyReferenceSurface",
        "views": ((40, 555, 294), (625, 910, 768), (980, 1505, 1246)),
        "head_end": 192, "hem": 538, "tail": 572,
        "width": ((192, 108), (232, 104), (292, 98), (342, 97), (372, 98),
                  (404, 104), (444, 112), (476, 116), (512, 118), (572, 118)),
        "limbs": {
            "shoulder": (.202, 1.515, -.038), "elbow": (.292, 1.254, -.026),
            "wrist": (.395, 1.010, .016), "fingertips": (.418, .832, .025),
            "hip": (.112, .961, -.038), "knee": (.126, .519, -.024),
            "ankle": (.152, .089, -.038), "toe": (.156, .020, .145),
        },
        "sole": (.46, .48, .47),
    },
    "handyman_v1": {
        "name": "HandymanReferenceSurface",
        "views": ((40, 550, 292), (625, 910, 767), (980, 1505, 1244)),
        "head_end": 196, "hem": 514, "tail": 572,
        "width": ((196, 104), (232, 101), (292, 98), (356, 99), (372, 103),
                  (404, 109), (444, 114), (476, 116), (512, 115), (572, 115)),
        "limbs": {
            "shoulder": (.192, 1.515, -.038), "elbow": (.278, 1.254, -.026),
            "wrist": (.396, 1.010, .016), "fingertips": (.412, .832, .025),
            "hip": (.110, .961, -.038), "knee": (.124, .519, -.024),
            "ankle": (.148, .089, -.038), "toe": (.152, .020, .145),
        },
        "sole": (.24, .18, .14),
    },
    "pocketwinter": {
        "name": "PocketWinterReferenceSurface",
        "views": ((25, 553, 291), (617, 898, 744), (981, 1510, 1244)),
        "head_end": 205, "hem": 499, "tail": 563,
        "width": ((198, 103), (240, 96), (294, 90), (332, 91), (381, 94),
                  (451, 98), (498, 99), (551, 100)),
        "limbs": {
            "shoulder": (.184, 1.518, -.046), "elbow": (.308, 1.247, -.036),
            "wrist": (.429, 1.014, .009), "fingertips": (.444, .845, .016),
            "hip": (.107, .968, -.057), "knee": (.131, .523, -.049),
            "ankle": (.151, .087, -.079), "toe": (.159, .019, .113),
        },
        "sole": (.49, .38, .27),
    },
    "receiptfall_v1": {       'name': 'ReceiptfallReferenceSurface',
        'views': ((42, 541, 292), (629, 887, 760), (999, 1491, 1244)),
        'head_end': 222,
        'hem': 508,
        'tail': 580,
        'width': (       (222, 114),
                         (232, 110),
                         (292, 106),
                         (336, 104),
                         (372, 108),
                         (408, 110),
                         (448, 120),
                         (484, 128),
                         (518, 128),
                         (572, 128)),
        'limbs': {       'shoulder': (0.195, 1.465, -0.039),
                         'elbow': (0.29, 1.233, -0.026),
                         'wrist': (0.402, 1.01, 0.016),
                         'fingertips': (0.428, 0.84, 0.026),
                         'hip': (0.116, 1.051, -0.041),
                         'knee': (0.12, 0.576, -0.026),
                         'ankle': (0.134, 0.118, -0.041),
                         'toe': (0.14, 0.043, 0.15)},
        'sole': (0.36, 0.29, 0.25)},
    "moonboots_v1": {       'name': 'MoonbootsReferenceSurface',
        'views': ((42, 544, 292), (644, 888, 760), (997, 1491, 1244)),
        'head_end': 206,
        'hem': 508,
        'tail': 593,
        'width': (       (206, 118),
                         (232, 114),
                         (292, 110),
                         (336, 109),
                         (372, 112),
                         (408, 122),
                         (448, 127),
                         (484, 128),
                         (518, 128),
                         (572, 128)),
        'limbs': {       'shoulder': (0.211, 1.465, -0.039),
                         'elbow': (0.308, 1.221, -0.026),
                         'wrist': (0.412, 0.984, 0.016),
                         'fingertips': (0.436, 0.84, 0.026),
                         'hip': (0.122, 1.051, -0.041),
                         'knee': (0.118, 0.576, -0.026),
                         'ankle': (0.142, 0.118, -0.041),
                         'toe': (0.148, 0.043, 0.15)},
        'sole': (0.34, 0.3, 0.26)},
    "diarrhea_v1": {       'name': 'DiarrheaReferenceSurface',
        'views': ((50, 533, 292), (653, 873, 760), (1004, 1485, 1244)),
        'head_end': 210,
        'hem': 548,
        'tail': 576,
        'width': (       (210, 98),
                         (232, 94),
                         (292, 90),
                         (336, 89),
                         (372, 92),
                         (408, 94),
                         (448, 102),
                         (484, 106),
                         (518, 106),
                         (572, 107)),
        'limbs': {       'shoulder': (0.195, 1.465, -0.039),
                         'elbow': (0.276, 1.237, -0.026),
                         'wrist': (0.398, 1.018, 0.016),
                         'fingertips': (0.422, 0.84, 0.026),
                         'hip': (0.116, 1.051, -0.041),
                         'knee': (0.118, 0.576, -0.026),
                         'ankle': (0.134, 0.118, -0.041),
                         'toe': (0.14, 0.043, 0.15)},
        'sole': (0.38, 0.32, 0.27)},
    "rubberjoint_v1": {       'name': 'RubberjointReferenceSurface',
        'views': ((50, 531, 292), (656, 867, 760), (1009, 1480, 1244)),
        'head_end': 200,
        'hem': 508,
        'tail': 580,
        'width': (       (200, 102),
                         (232, 98),
                         (292, 94),
                         (336, 93),
                         (372, 96),
                         (408, 98),
                         (448, 102),
                         (484, 108),
                         (518, 108),
                         (572, 108)),
        'limbs': {       'shoulder': (0.195, 1.465, -0.039),
                         'elbow': (0.276, 1.233, -0.026),
                         'wrist': (0.394, 1.01, 0.016),
                         'fingertips': (0.418, 0.84, 0.026),
                         'hip': (0.116, 1.051, -0.041),
                         'knee': (0.118, 0.576, -0.026),
                         'ankle': (0.132, 0.118, -0.041),
                         'toe': (0.138, 0.043, 0.15)},
        'sole': (0.73, 0.67, 0.6)},
    "echo_v1": {       'name': 'EchoReferenceSurface',
        'views': ((45, 541, 292), (667, 878, 760), (999, 1488, 1244)),
        'head_end': 202,
        'hem': 508,
        'tail': 576,
        'width': (       (202, 105),
                         (232, 101),
                         (292, 90),
                         (336, 88),
                         (372, 90),
                         (408, 96),
                         (448, 96),
                         (484, 100),
                         (518, 104),
                         (572, 104)),
        'limbs': {       'shoulder': (0.211, 1.465, -0.039),
                         'elbow': (0.298, 1.237, -0.026),
                         'wrist': (0.412, 1.018, 0.016),
                         'fingertips': (0.43, 0.84, 0.026),
                         'hip': (0.122, 1.051, -0.041),
                         'knee': (0.118, 0.576, -0.026),
                         'ankle': (0.14, 0.118, -0.041),
                         'toe': (0.146, 0.043, 0.15)},
        'sole': (0.32, 0.26, 0.23)},
    "sneezykidney_v1": {       'name': 'SneezykidneyReferenceSurface',
        'views': ((45, 538, 292), (656, 863, 760), (999, 1488, 1244)),
        'head_end': 200,
        'hem': 508,
        'tail': 573,
        'width': (       (200, 97),
                         (232, 93),
                         (292, 89),
                         (336, 88),
                         (372, 92),
                         (408, 94),
                         (448, 102),
                         (484, 107),
                         (518, 107),
                         (572, 110)),
        'limbs': {       'shoulder': (0.195, 1.465, -0.039),
                         'elbow': (0.288, 1.241, -0.026),
                         'wrist': (0.41, 1.024, 0.016),
                         'fingertips': (0.428, 0.846, 0.026),
                         'hip': (0.116, 1.051, -0.041),
                         'knee': (0.118, 0.576, -0.026),
                         'ankle': (0.134, 0.118, -0.041),
                         'toe': (0.14, 0.043, 0.15)},
        'sole': (0.36, 0.35, 0.34)},
    "lowbattery_v1": {       'name': 'LowbatteryReferenceSurface',
        'views': ((48, 536, 292), (673, 875, 760), (1003, 1483, 1244)),
        'head_end': 196,
        'hem': 548,
        'tail': 575,
        'width': (       (196, 105),
                         (232, 101),
                         (292, 90),
                         (336, 88),
                         (372, 92),
                         (408, 92),
                         (448, 96),
                         (484, 96),
                         (518, 96),
                         (572, 97)),
        'limbs': {       'shoulder': (0.211, 1.465, -0.039),
                         'elbow': (0.284, 1.239, -0.026),
                         'wrist': (0.402, 1.02, 0.016),
                         'fingertips': (0.426, 0.842, 0.026),
                         'hip': (0.122, 1.051, -0.041),
                         'knee': (0.118, 0.576, -0.026),
                         'ankle': (0.142, 0.118, -0.041),
                         'toe': (0.148, 0.043, 0.15)},
        'sole': (0.49, 0.37, 0.3)},
    "thoughtknot_v1": {       'name': 'ThoughtknotReferenceSurface',
        'views': ((42, 543, 292), (651, 877, 760), (994, 1495, 1244)),
        'head_end': 214,
        'hem': 548,
        'tail': 578,
        'width': (       (214, 102),
                         (232, 98),
                         (292, 94),
                         (336, 94),
                         (372, 96),
                         (408, 98),
                         (448, 106),
                         (484, 110),
                         (518, 110),
                         (572, 111)),
        'limbs': {       'shoulder': (0.195, 1.465, -0.039),
                         'elbow': (0.282, 1.237, -0.026),
                         'wrist': (0.412, 1.014, 0.016),
                         'fingertips': (0.438, 0.84, 0.026),
                         'hip': (0.116, 1.051, -0.041),
                         'knee': (0.122, 0.576, -0.026),
                         'ankle': (0.14, 0.118, -0.041),
                         'toe': (0.146, 0.043, 0.15)},
        'sole': (0.16, 0.16, 0.15)},
    "drumheart_v1": {       'name': 'DrumheartReferenceSurface',
        'views': ((41, 544, 292), (644, 888, 760), (998, 1491, 1244)),
        'head_end': 202,
        'hem': 508,
        'tail': 591,
        'width': (       (202, 118),
                         (232, 114),
                         (292, 110),
                         (336, 109),
                         (372, 112),
                         (408, 122),
                         (448, 126),
                         (484, 127),
                         (518, 127),
                         (572, 127)),
        'limbs': {       'shoulder': (0.211, 1.465, -0.039),
                         'elbow': (0.31, 1.223, -0.026),
                         'wrist': (0.414, 0.988, 0.016),
                         'fingertips': (0.438, 0.84, 0.026),
                         'hip': (0.122, 1.051, -0.041),
                         'knee': (0.118, 0.576, -0.026),
                         'ankle': (0.144, 0.118, -0.041),
                         'toe': (0.15, 0.043, 0.15)},
        'sole': (0.38, 0.29, 0.22)},
    "hiccupclock_v1": {       'name': 'HiccupclockReferenceSurface',
        'views': ((62, 520, 292), (659, 864, 760), (1020, 1469, 1244)),
        'head_end': 200,
        'hem': 508,
        'tail': 579,
        'width': (       (200, 97),
                         (232, 93),
                         (292, 89),
                         (336, 88),
                         (372, 90),
                         (408, 92),
                         (448, 97),
                         (484, 103),
                         (518, 104),
                         (572, 104)),
        'limbs': {       'shoulder': (0.195, 1.465, -0.039),
                         'elbow': (0.268, 1.235, -0.026),
                         'wrist': (0.373, 1.012, 0.016),
                         'fingertips': (0.396, 0.84, 0.026),
                         'hip': (0.116, 1.051, -0.041),
                         'knee': (0.118, 0.576, -0.026),
                         'ankle': (0.13, 0.118, -0.041),
                         'toe': (0.134, 0.043, 0.15)},
        'sole': (0.35, 0.25, 0.19)},
    "selfiesyndrome_v1": {       'name': 'SelfiesyndromeReferenceSurface',
        'views': ((55, 527, 292), (664, 865, 760), (1014, 1476, 1244)),
        'head_end': 198,
        'hem': 548,
        'tail': 577,
        'width': (       (198, 100),
                         (232, 96),
                         (292, 92),
                         (336, 91),
                         (372, 93),
                         (408, 96),
                         (448, 100),
                         (484, 106),
                         (518, 107),
                         (572, 107)),
        'limbs': {       'shoulder': (0.195, 1.465, -0.039),
                         'elbow': (0.272, 1.237, -0.026),
                         'wrist': (0.385, 1.016, 0.016),
                         'fingertips': (0.41, 0.84, 0.026),
                         'hip': (0.116, 1.051, -0.041),
                         'knee': (0.118, 0.576, -0.026),
                         'ankle': (0.13, 0.118, -0.041),
                         'toe': (0.136, 0.043, 0.15)},
        'sole': (0.73, 0.67, 0.59)},
    "surgeon_v1": {       'name': 'SurgeonReferenceSurface',
        'views': ((58, 525, 292), (661, 866, 760), (1011, 1478, 1244)),
        'head_end': 208,
        'hem': 508,
        'tail': 586,
        'width': (       (208, 105),
                         (232, 101),
                         (292, 90),
                         (336, 89),
                         (372, 92),
                         (408, 92),
                         (448, 95),
                         (484, 100),
                         (518, 105),
                         (572, 106)),
        'limbs': {       'shoulder': (0.211, 1.465, -0.039),
                         'elbow': (0.294, 1.229, -0.026),
                         'wrist': (0.387, 0.998, 0.016),
                         'fingertips': (0.404, 0.84, 0.026),
                         'hip': (0.122, 1.051, -0.041),
                         'knee': (0.122, 0.576, -0.026),
                         'ankle': (0.148, 0.118, -0.041),
                         'toe': (0.154, 0.043, 0.15)},
        'sole': (0.81, 0.83, 0.83)},
    "chief_v1": {       'name': 'ChiefReferenceSurface',
        'views': ((61, 525, 292), (648, 881, 760), (1014, 1475, 1244)),
        'head_end': 205,
        'hem': 508,
        'tail': 592,
        'width': (       (205, 116),
                         (232, 112),
                         (292, 108),
                         (336, 107),
                         (372, 110),
                         (408, 112),
                         (448, 117),
                         (484, 117),
                         (518, 117),
                         (572, 117)),
        'limbs': {       'shoulder': (0.211, 1.465, -0.039),
                         'elbow': (0.29, 1.221, -0.026),
                         'wrist': (0.385, 0.986, 0.016),
                         'fingertips': (0.4, 0.84, 0.026),
                         'hip': (0.122, 1.051, -0.041),
                         'knee': (0.118, 0.576, -0.026),
                         'ankle': (0.132, 0.118, -0.041),
                         'toe': (0.138, 0.043, 0.15)},
        'sole': (0.25, 0.17, 0.14)},
}


def subject_views(name, spec):
    art = np.asarray(Image.open(ROOT / "docs" / f"{name}-turnaround.png").convert("RGB"))
    views = {}
    for label, (start, end, center) in zip(("front", "right", "back"), spec["views"]):
        rgb, mask, *_ = isolate(art, start, end)
        if name in ("nurse_v1", "rubberjoint_v1", "selfiesyndrome_v1", "surgeon_v1"):
            bg_luma = np.median(np.concatenate((rgb[:, :12], rgb[:, -12:]), axis=1), axis=1).mean(axis=1)[:, None]
            bright_shoe = (rgb.mean(axis=2) > bg_luma + 6.0) & (np.arange(len(rgb))[:, None] >= 930) & (np.arange(len(rgb))[:, None] <= 975)
            near_shoe = cv2.dilate(mask.astype(np.uint8), np.ones((15, 15), np.uint8)) > 0
            mask = mask | (bright_shoe & near_shoe)
        if name.endswith("_v1") and label in ("front", "back"):
            lc = center - start
            mask[942:, max(0, lc - 28):min(mask.shape[1], lc + 28)] = False
        nearest = distance_transform_edt(~mask, return_distances=False, return_indices=True)
        views[label] = center - start, mask, rgb[nearest[0], nearest[1]].astype(np.float32) / 255
    return views


def shell(views, spec):
    step = (2.45, 2.35, 2.3)
    lower = np.array([-250., 10., -113.])
    x, row, z = (np.arange(a, b, d) for a, b, d in zip(lower, (250, 979, 131), step))
    x, z = x[:, None], z[None, :]
    field = np.full((len(x), len(row), z.shape[1]), -3.5, np.float32)
    front, side, back = (views[k] for k in ("front", "right", "back"))
    band = np.asarray(spec["width"])

    def section(xx, zz, power):
        axis = lambda a, span: np.abs((a - np.mean(span)) / max(.6, np.ptp(span) / 2))
        return 1 - axis(x, xx) ** power - axis(z, zz) ** power

    leg_start = max(spec["hem"] + 14, 528)
    for index, height in enumerate(row):
        silhouette = averaged_ends(front, back, height)
        depth = bounds(side, height)
        if not silhouette or not depth:
            continue
        width = np.interp(height, band[:, 0], band[:, 1])
        result = np.full((len(x), z.shape[1]), -3.5, np.float32)
        if height < spec["head_end"]:
            result = section(silhouette, depth, 2.32)
        elif height < leg_start:
            core = averaged_ends(front, back, height, (-width, width))
            if core:
                result = section(core, depth, 2.66)
        else:
            for half in ((-125., -1.), (1., 125.)):
                leg = averaged_ends(front, back, height, half)
                if leg:
                    result = np.maximum(result, section(leg, depth, 2.53))
        if spec["head_end"] <= height < spec["tail"]:
            for direction in (-1, 1):
                limit = width - 19 * (1 - smoothstep(248., 327., height))
                arm = averaged_ends(front, back, height, sorted((direction * limit, direction * 247.)))
                if arm:
                    radius = min(32., .56 * np.ptp(arm))
                    center = np.interp(height, (215, 328, 455, 569), (-13, -10, 4, 10))
                    result = np.maximum(result, section(arm, (center - radius, center + radius), 2.23))
        field[:, index, :] = np.clip(result, -3.5, 1)
    field = gaussian_filter(field, (1.04, 1.12, 1.05))
    points, faces, _, _ = marching_cubes(field, level=0., spacing=step, gradient_direction="ascent")
    positions = world_space(points + lower)
    triangle = positions[faces]
    if np.einsum("ij,ij->", triangle[:, 0], np.cross(triangle[:, 1], triangle[:, 2])) < 0:
        faces = faces[:, [0, 2, 1]]
    return main_shell(positions, faces)


def build(name, output, interpreter, landmarks):
    spec = CAST[name]
    views = subject_views(name, spec)
    positions, faces = shell(views, spec)
    guide = np.load(landmarks)["front"]
    tip = bounds(views["right"], guide[4, 1])[1]
    positions = face_depth(positions, guide, spec["views"][0][2], tip)
    positions, faces, _ = decimate(positions, faces, body_grid=.020, preserve_grid=.0090)
    normal = vertex_normals(positions, faces)
    mapping, triangles, uv = unwrap_mesh(positions, faces, interpreter, output.parent)
    positions, normal = positions[mapping], normal[mapping]
    maps = bake_texels(positions, triangles, uv, normal, views, spec["hem"], atlas_size=1024)
    nodes, skin, names, rest = load_skeleton()
    nodes[-1]["name"] = spec["name"]
    bind = fit_reference_pose(names, rest, spec["limbs"])
    inverse = np.linalg.inv(bind).transpose(0, 2, 1).reshape(len(bind), 16)
    joints, weights = bind_weights(positions, names, spec["limbs"], np.asarray(spec["width"]))
    write_glb(output, positions, triangles, normal, None, (nodes, skin, inverse, joints, weights),
              uv=uv, maps=maps, sole_color=spec["sole"])
    print("CAST_OK", name, len(positions), len(triangles))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("name", choices=CAST.keys())
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--unwrap-python", required=True, type=Path)
    parser.add_argument("--landmarks", required=True, type=Path)
    args = parser.parse_args()
    cv2.setNumThreads(2)
    build(args.name, args.output, args.unwrap_python, args.landmarks)
