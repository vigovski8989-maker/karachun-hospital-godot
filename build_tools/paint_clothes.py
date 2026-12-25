"""Paint the clothes of the clinic's people (requires Pillow and NumPy).

Staff: one colour per role from top to trousers, so that the role is read from the camera's height.
Pale patients: a bright top over dark trousers. The floors are mid to light: pale clothes sink into them.
Guests of honour: dark suits, so that nobody takes them for the staff whose models they wear.

The source is always the untouched atlas inside the .glb, never the painted file next to it: the tool can be run
again and paint does not add up. Faces, hair, hands and shoes keep their pixels (up to JPEG rounding).

    python build_tools/paint_clothes.py [--out DIR] [--marks] [name ...]

--marks paints the garments in flat signal colours instead, to look at the masks.
After a run: import the project, then bake_staff_faces.gd and render_staff_portraits.gd.
"""

import argparse
import io
import json
import struct
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
CLINIC = ROOT / "assets/chars/clinic"
STAFF = ROOT / "assets/chars/staff_faces"
HEAD, HAND, FOOT, UPPER_ARM, FOREARM, LEG, TRUNK = 1, 2, 3, 4, 5, 6, 7
CREAM = "#f3e8d6"  # the bake multiplies every staff atlas by it (base_cream), except the doctor's
MARKS = ("#ff00c8", "#00e63c", "#2060ff")

# role -> top, trousers. Chosen by contrast with the orange, grey-blue and cream floors by day and at night,
# and by distance from each other. Blue is left to the patients.
DOCTOR = ("#f4f7fb", "#12b3a3")  # coat, shirt; the trousers are StaffFaces.DOCTOR_TROUSERS
NURSE = ("#e8839a", "#c0667f")
ORDERLY = ("#4a8a5a", "#33684a")
HANDYMAN = ("#f0b429", "#a8741a")
RECEPTIONIST = ("#8f5cc4", "#6a3f9c")
DISPATCHER = ("#d23c3a", "#9c2a2b")
SHIRT = "#f1ead9"  # under the vest of a receptionist or a dispatcher who has the handyman's body

INSPECTOR = ("#2c3040", "#e6e2da")
MAYOR = ("#2b2f3f", "#23252f")
STAR = ("#b81f6e", "#24232c")


def rgb(color):
    return np.array([int(color[i:i + 2], 16) for i in (1, 3, 5)], np.float32)


def bone_part(name):
    name = name.lower()
    for words, part in (
        (("head", "neck"), HEAD), (("hand", "thumb", "index", "middle", "ring", "pinky"), HAND),
        (("foot", "ball", "toe"), FOOT), (("lowerarm",), FOREARM), (("upperarm", "clavicle"), UPPER_ARM),
        (("thigh", "calf"), LEG),
    ):
        if any(word in name for word in words):
            return part
    return TRUNK


class Atlas:
    """The colour atlas of a model with, for every texel, the part of the body it covers and its place at rest."""

    def __init__(self, model, mesh_node):
        source = (CLINIC / f"{model}.glb").read_bytes()
        length = struct.unpack_from("<I", source, 12)[0]
        self.doc = json.loads(source[20:20 + length])
        self.bin = memoryview(source)[28 + length:]
        node = next(n for n in self.doc["nodes"] if n.get("name") == mesh_node)
        textured = [p for p in self.doc["meshes"][node["mesh"]]["primitives"] if "TEXCOORD_0" in p["attributes"]]
        part = max(textured, key=lambda p: self.doc["accessors"][p["attributes"]["POSITION"]]["count"])
        material = self.doc["materials"][part["material"]]
        texture = self.doc["textures"][material["pbrMetallicRoughness"]["baseColorTexture"]["index"]]
        view = self.doc["bufferViews"][self.doc["images"][texture["source"]]["bufferView"]]
        start = view.get("byteOffset", 0)
        self.rgb = np.asarray(Image.open(io.BytesIO(self.bin[start:start + view["byteLength"]])).convert("RGB")).astype(np.float32)
        self.size = self.rgb.shape[0]
        joints = self.doc["skins"][node["skin"]]["joints"]
        parts = np.array([bone_part(self.doc["nodes"][j].get("name", "")) for j in joints])
        self._raster(part, parts)
        self._colours()

    def _read(self, index):
        accessor = self.doc["accessors"][index]
        view = self.doc["bufferViews"][accessor["bufferView"]]
        kind = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}[accessor["componentType"]]
        width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[accessor["type"]]
        step = np.dtype(kind).itemsize * width
        stride = view.get("byteStride", step)
        start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        raw = np.frombuffer(self.bin, np.uint8, stride * (accessor["count"] - 1) + step, start)
        rows = np.lib.stride_tricks.as_strided(raw, (accessor["count"], step), (stride, 1))
        return np.ascontiguousarray(rows).view(kind).reshape(accessor["count"], width)

    def _raster(self, primitive, parts):
        attributes = primitive["attributes"]
        place = self._read(attributes["POSITION"])
        uv = self._read(attributes["TEXCOORD_0"])
        weight = np.zeros((len(place), 8), np.float32)
        for k in range(4):
            for name in [n for n in attributes if n.startswith("JOINTS_")]:
                bone = self._read(attributes[name])[:, k]
                np.add.at(weight, (np.arange(len(place)), parts[bone]), self._read(attributes[name.replace("JOINTS", "WEIGHTS")])[:, k])
        corners = self._read(primitive["indices"]).reshape(-1, 3).astype(int)
        kind = weight[corners].sum(1).argmax(1)
        middle = place[corners].mean(1)
        points = (uv[corners] % 1.0001) * self.size
        layers = [Image.new("L", (self.size,) * 2, 0)] + [Image.new("F", (self.size,) * 2, -9) for _ in range(3)]
        pens = [ImageDraw.Draw(layer) for layer in layers]
        for t, triangle in enumerate(points):
            if np.ptp(triangle[:, 0]) > self.size * .5 or np.ptp(triangle[:, 1]) > self.size * .5:
                continue
            shape = [tuple(p) for p in triangle]
            pens[0].polygon(shape, fill=int(kind[t]), outline=int(kind[t]))
            for axis in range(3):
                pens[axis + 1].polygon(shape, fill=float(middle[t, axis]), outline=float(middle[t, axis]))
        self.part, self.x, self.y, self.z = (np.asarray(layer).copy() for layer in layers)
        # the padding round the islands belongs to the island next to it: mipmaps mix it in
        for _ in range(self.size // 64):
            for axis, step in ((0, 1), (0, -1), (1, 1), (1, -1)):
                near = np.roll(self.part, step, axis)
                empty = (self.part == 0) & (near > 0)
                for layer in (self.part, self.x, self.y, self.z):
                    layer[empty] = np.roll(layer, step, axis)[empty]

    def _colours(self):
        a = self.rgb / 255
        high, low = a.max(2), a.min(2)
        d = np.maximum(high - low, 1e-5)
        r, g, b = a[..., 0], a[..., 1], a[..., 2]
        self.h = np.where(high == r, ((g - b) / d) % 6, np.where(high == g, (b - r) / d + 2, (r - g) / d + 4)) * 60
        self.s = (high - low) / np.maximum(high, 1e-4)
        self.v = high

    def on(self, *parts):
        return np.isin(self.part, parts)

    def hue(self, low, high):
        return (self.h > low) & (self.h < high) if low < high else (self.h > low) | (self.h < high)

    def between(self, low, high):
        return (self.y > low) & (self.y < high)


def soft(mask, radius=1.2):
    image = Image.fromarray((mask * 255).astype("uint8")).filter(ImageFilter.MedianFilter(5))
    return np.asarray(image.filter(ImageFilter.GaussianBlur(radius))).astype(np.float32) / 255


def light(a):
    return (a / 255) @ np.array([.2126, .7152, .0722], np.float32)


def paint(a, mask, color, depth=.85, low=.55, high=1.3):
    """Cloth in the new colour with the folds it had: brightness relative to the middle one."""
    tone = light(a)
    middle = float(np.median(tone[mask > .9]))
    folds = np.clip((tone / middle) ** depth, low, high)[..., None]
    return a * (1 - mask[..., None]) + np.clip(rgb(color) * folds, 0, 255) * mask[..., None]


# ---- where the cloth is: garments of every model, top first ----

def shoulder_seam(a, palest=.20):
    """The generated atlases fade to grey along the shoulders: cloth, though it has lost its colour."""
    return (a.s < palest) & (a.v < .72) & a.on(HEAD, UPPER_ARM, TRUNK) & a.between(1.36, 1.60) & (np.abs(a.x) > .065)


def nurse(a):
    teal = a.hue(150, 222) & (a.s > .10) & (a.v > .16) & a.on(HEAD, UPPER_ARM, FOREARM, LEG, TRUNK) & a.between(.62, 1.64)
    top = teal & ((a.s > .14) | (a.y > .95)) | shoulder_seam(a, .12)
    warm = a.hue(330, 50) & (a.s > .10)
    shoe = a.on(FOOT) & ~(a.hue(205, 300) & (a.s > .05) & (a.v < .45))
    return top, ~top & ~warm & ~shoe & (a.v < .62) & a.on(LEG, TRUNK, FOOT) & a.between(.10, 1.05)


def surgeon(a):
    blue = a.hue(180, 235) & (a.s > .30)
    navy = blue & (a.v < .36) & a.on(LEG, TRUNK, FOOT) & a.between(.08, .92)
    return blue & ~navy & ~a.on(FOOT) & a.between(.62, 1.66) | shoulder_seam(a), navy


def orderly(a):
    green = a.hue(125, 190) & (a.s > .16) & ~a.on(FOOT) & a.between(.62, 1.66) | shoulder_seam(a)
    skin = a.hue(340, 45) & (a.s > .22)
    boot = a.on(FOOT) & ~(a.hue(175, 260) & (a.s > .03))
    return green, ~green & ~skin & ~boot & a.on(LEG, TRUNK, FOOT) & a.between(.10, .92) & (a.v < .5)


def handyman(a):
    edge = (a.v < .42) & ((a.s < .20) | a.hue(150, 290)) & a.between(.90, 1.60)
    vest = (a.hue(195, 250) & (a.s > .10) | edge) & a.on(HEAD, UPPER_ARM, TRUNK, LEG) & a.between(.80, 1.64)
    olive = a.hue(26, 80) & (a.s < .48) & (a.v < .50)
    boot = a.on(FOOT) & ~(a.hue(31, 80) & (a.s < .32))
    trousers = ~vest & olive & ~boot & a.on(LEG, TRUNK, FOOT) & a.between(.10, 1.03)
    shirt = ~vest & ~trousers & a.hue(33, 62) & (a.s > .18) & (a.v > .22) & a.on(HEAD, UPPER_ARM, FOREARM, TRUNK) & a.between(.98, 1.62)
    return vest, trousers, shirt


def receptionist(a):
    throat = (a.y > 1.40) & (a.z > 0) & (np.abs(a.x) < .09)
    wool = a.hue(2, 30) & (a.s > np.where(throat, .49, .40)) & (a.v > .20) & ~(throat & (a.v > .74))
    wool |= a.hue(18, 36) & (a.s > .25) & (np.abs(a.x) > .10) & (np.abs(a.x) < .165) & (a.y > 1.47)  # it fades on the shoulder
    vest = wool & a.on(HEAD, UPPER_ARM, TRUNK, LEG) & a.between(.84, 1.57) & (np.abs(a.x) < .26)
    dark = (a.v < .34) & ~(a.hue(340, 40) & (a.s > .24))
    shoe = a.on(FOOT) & ~(a.hue(38, 90) & (a.s < .28))
    return vest, ~vest & dark & ~shoe & a.on(LEG, TRUNK, FOOT) & a.between(.10, 1.06)


def rubberjoint(a):
    denim = (a.hue(190, 290) | (a.s < .13)) & (a.v < .66)
    jacket = denim & a.on(HEAD, UPPER_ARM, FOREARM, TRUNK, LEG) & a.between(.70, 1.60)
    cloth = a.hue(24, 48) & (a.s < .46) & (a.v > .30)
    return jacket, ~jacket & cloth & a.on(LEG, TRUNK, FOOT) & a.between(.122, 1.02)


def selfiesyndrome(a):
    pale = a.hue(18, 70) & (a.s < .34) & (a.v > .34)
    seam = a.hue(200, 250) & a.on(UPPER_ARM, FOREARM)
    return ((pale | seam) & a.on(HEAD, UPPER_ARM, FOREARM, TRUNK, LEG) & a.between(.72, 1.60),)


def receiptfall(a):
    wool = (a.hue(36, 175) | (a.s < .10)) & (a.s < .36) & (a.v < .74) & a.on(HEAD, UPPER_ARM, FOREARM, TRUNK, LEG) & a.between(.66, 1.62)
    tweed = a.hue(335, 45) & (a.s < .40) & (a.v < .74)
    return wool, ~wool & tweed & a.on(LEG, TRUNK, FOOT) & a.between(.115, 1.0)


def lowbattery(a):
    cord = a.hue(36, 62) & (a.s > .34) & a.on(HEAD, UPPER_ARM, FOREARM, TRUNK, LEG) & a.between(.78, 1.62)
    skin = a.hue(340, 34) & (a.s > .30)
    return cord, ~cord & ~skin & a.on(LEG, TRUNK, FOOT) & a.between(.13, 1.02)


def diarrhea(a):
    linen = a.hue(8, 50) & (a.s < .34) & (a.v > .26)
    return (linen & a.on(HEAD, UPPER_ARM, FOREARM, TRUNK, LEG) & a.between(.72, 1.58),)


def doctor(a):
    gown = np.asarray(Image.open(CLINIC / "therapist_surgeon_upper.jpg").convert("RGB")).astype(np.float32)
    coat = np.abs(a.rgb - gown).max(2) > 24  # what the surgeon's gown changed is the coat
    return coat, a.hue(160, 200) & (a.s > .35) & ~coat


MODELS = {
    "nurse_v1": ("NurseReferenceSurface", nurse), "nurse_reference": ("NurseReferenceSurface", nurse),
    "surgeon_v1": ("SurgeonReferenceSurface", surgeon), "orderly_v1": ("OrderlyReferenceSurface", orderly),
    "handyman_v1": ("HandymanReferenceSurface", handyman), "receptionist_v1": ("ReceptionistReferenceSurface", receptionist),
    "therapist_reference": ("TherapistReferenceSurface", doctor),
    "rubberjoint_v1": ("RubberjointReferenceSurface", rubberjoint), "selfiesyndrome_v1": ("SelfiesyndromeReferenceSurface", selfiesyndrome),
    "receiptfall_v1": ("ReceiptfallReferenceSurface", receiptfall), "lowbattery_v1": ("LowbatteryReferenceSurface", lowbattery),
    "diarrhea_v1": ("DiarrheaReferenceSurface", diarrhea),
}

# file to write -> model, colours of its garments, size (None keeps the size of the atlas)
JOBS = {
    CLINIC / "nurse_v1_0.jpg": ("nurse_v1", NURSE, None),
    CLINIC / "nurse_reference_0.jpg": ("nurse_reference", NURSE, None),
    CLINIC / "surgeon_v1_0.jpg": ("surgeon_v1", NURSE, None),  # nurse 2 wears this model
    CLINIC / "orderly_v1_0.jpg": ("orderly_v1", ORDERLY, None),
    CLINIC / "handyman_v1_0.jpg": ("handyman_v1", HANDYMAN, None),
    CLINIC / "receptionist_v1_0.jpg": ("receptionist_v1", RECEPTIONIST, None),
    CLINIC / "therapist_reference_Image_0.jpg": ("therapist_reference", DOCTOR, None),
    STAFF / "receptionist_handyman.jpg": ("handyman_v1", RECEPTIONIST + (SHIRT,), 512),
    STAFF / "dispatcher_handyman.jpg": ("handyman_v1", DISPATCHER + (SHIRT,), 512),
    STAFF / "dispatcher_receptionist.jpg": ("receptionist_v1", DISPATCHER, 512),
    STAFF / "guest_doctor.jpg": ("therapist_reference", INSPECTOR, 1024),
    STAFF / "guest_dispatcher_handyman.jpg": ("handyman_v1", MAYOR + (SHIRT,), 512),
    STAFF / "guest_dispatcher_receptionist.jpg": ("receptionist_v1", MAYOR, 512),
    STAFF / "guest_receptionist_handyman.jpg": ("handyman_v1", STAR + (SHIRT,), 512),
    STAFF / "guest_receptionist_receptionist.jpg": ("receptionist_v1", STAR, 512),
    CLINIC / "rubberjoint_v1_0.jpg": ("rubberjoint_v1", ("#2c3f86", "#3b3d47"), None),
    CLINIC / "selfiesyndrome_v1_0.jpg": ("selfiesyndrome_v1", ("#5f74cf",), None),
    CLINIC / "receiptfall_v1_0.jpg": ("receiptfall_v1", ("#74304f", "#40383a"), None),
    CLINIC / "lowbattery_v1_0.jpg": ("lowbattery_v1", ("#2f62c9", "#35373f"), None),
    CLINIC / "diarrhea_v1_0.jpg": ("diarrhea_v1", ("#7d4a2c",), None),
}


def coat_panels(color):
    """The skirt of the coat is a cloth of its own with its own picture."""
    source = Atlas.__new__(Atlas)
    raw = (CLINIC / "therapist_reference.glb").read_bytes()
    length = struct.unpack_from("<I", raw, 12)[0]
    source.doc = json.loads(raw[20:20 + length])
    view = source.doc["bufferViews"][next(i for i in source.doc["images"] if i.get("name") == "Doctor coat panels")["bufferView"]]
    start = 28 + length + view.get("byteOffset", 0)
    a = np.asarray(Image.open(io.BytesIO(raw[start:start + view["byteLength"]])).convert("RGB")).astype(np.float32)
    return paint(a, np.ones(a.shape[:2], np.float32), color, depth=1.0, high=1.06)


def save(a, path, size=None):
    image = Image.fromarray(np.clip(a, 0, 255).astype("uint8"))
    if size:
        image = image.resize((size, size), Image.LANCZOS)
    if path.suffix == ".png":
        image.save(path)
    else:
        image.save(path, quality=94, subsampling=0)


def main():
    options = argparse.ArgumentParser()
    options.add_argument("--out", type=Path)
    options.add_argument("--marks", action="store_true")
    options.add_argument("names", nargs="*")
    options = options.parse_args()
    atlases = {}
    for path, (model, colors, size) in JOBS.items():
        if options.names and path.stem not in options.names and model not in options.names:
            continue
        if model not in atlases:
            node, garments = MODELS[model]
            atlas = Atlas(model, node)
            atlases[model] = (atlas.rgb, [soft(mask) for mask in garments(atlas)])
            print(model, atlas.size, "cloth", [f"{m.mean():.3f}" for m in atlases[model][1]])
        a, masks = atlases[model]
        if model == "therapist_reference":
            # a coat cannot be whiter than what the atlas is multiplied by: the doctor's is multiplied by white,
            # and everything else in it is given the cream here
            a = (((a / 255) ** 2.2 * (rgb(CREAM) / 255) ** 2.2) ** (1 / 2.2)) * 255
            for mask, color, folds in zip(masks, MARKS if options.marks else colors, ({"depth": 1.0, "high": 1.06}, {})):
                a = paint(a, mask, color, **folds)
        else:
            for mask, color in zip(masks, MARKS if options.marks else colors):
                a = paint(a, mask, color)
        save(a, (options.out / path.name) if options.out else path, size)
    if not options.names or "therapist_reference" in options.names:
        for path, color in ((CLINIC / "therapist_reference_Doctor coat panels.png", DOCTOR[0]), (STAFF / "guest_doctor_coat.png", INSPECTOR[0])):
            save(coat_panels(color), (options.out / path.name) if options.out else path)


if __name__ == "__main__":
    main()
