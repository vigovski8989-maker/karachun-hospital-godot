"""Repaint the clinic's rigged clothing atlases (requires Pillow and NumPy)."""

import json
import struct
from pathlib import Path

import numpy as np
from PIL import Image


CHARACTERS = Path(__file__).resolve().parents[1] / "assets" / "chars"
OUTPUT = CHARACTERS / "clinic"
SIZE = 512
PALETTES = (
    ("#6d806c", "#393d40"),  # sage pullover
    ("#965849", "#494c53"),  # brick overshirt
    ("#486577", "#696251"),  # slate cardigan
    ("#9a793f", "#434b56"),  # mustard knit
    ("#695a76", "#55544e"),  # plum jacket
    ("#416c67", "#53463e"),  # petrol blouse
)


def rgb(color):
    return np.array([int(color[i:i + 2], 16) for i in (1, 3, 5)], dtype=np.float32)


def mesh_positions(model, mesh_name):
    """Sample rest coordinates in the selected mesh's UV layout."""
    source = (CHARACTERS / f"{model}.glb").read_bytes()
    json_length = struct.unpack_from("<I", source, 12)[0]
    document = json.loads(source[20:20 + json_length])
    binary = memoryview(source)[28 + json_length:]
    mesh = next(node["mesh"] for node in document["nodes"] if node["name"] == mesh_name)
    primitive = document["meshes"][mesh]["primitives"][0]

    def read(index, width, dtype):
        accessor = document["accessors"][index]
        view = document["bufferViews"][accessor["bufferView"]]
        offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        itemsize = np.dtype(dtype).itemsize
        return np.ndarray((accessor["count"], width), dtype=dtype, buffer=binary, offset=offset,
                          strides=(view.get("byteStride", width * itemsize), itemsize))

    uv = read(primitive["attributes"]["TEXCOORD_0"], 2, "<f4") * SIZE - 0.5
    vertices = read(primitive["attributes"]["POSITION"], 3, "<f4")
    index = primitive["indices"]
    index_type = {5123: "<u2", 5125: "<u4"}[document["accessors"][index]["componentType"]]
    triangles = read(index, 1, index_type).reshape(-1, 3)
    positions = np.full((SIZE, SIZE, 3), np.nan, dtype=np.float32)
    for tri in triangles:
        a, b, c = uv[tri]
        low = np.maximum(0, np.floor(uv[tri].min(axis=0)).astype(int))
        high = np.minimum(SIZE, np.ceil(uv[tri].max(axis=0)).astype(int) + 1)
        x, y = np.meshgrid(np.arange(low[0], high[0]), np.arange(low[1], high[1]))
        u, v = b - a, c - a
        cross = u[0] * v[1] - u[1] * v[0]
        if abs(cross) < 1e-8:
            continue
        s = ((x - a[0]) * v[1] - (y - a[1]) * v[0]) / cross
        t = (u[0] * (y - a[1]) - u[1] * (x - a[0])) / cross
        valid = (s >= -0.005) & (t >= -0.005) & (s + t <= 1.005)
        p, q, r = vertices[tri]
        positions[y[valid], x[valid]] = p + s[valid, None] * (q - p) + t[valid, None] * (r - p)
    return positions


def save(name, pixels):
    image = Image.fromarray(np.clip(pixels, 0, 255).astype(np.uint8))
    image.save(OUTPUT / f"{name}.jpg", quality=91, subsampling=0)


def paint_uniform(model, weave):
    src = np.asarray(Image.open(CHARACTERS / f"{model}_{model}_cloth_base.jpg").resize((SIZE, SIZE)),
                     dtype=np.float32)
    red, green, blue = src.transpose(2, 0, 1)
    value = src.mean(axis=2)
    if model == "doctor":
        paper = src * rgb("#ede7dd") / 255 * 0.91
        shirt = ((blue - red > 19) & (blue - green > 10) & (blue > 88)) | ((red - green > 34) & (red > 82))
        # Hue shift the entire collar and old tie at once. Retain fabric folds on the base texture.
        pixels = np.where(shirt[..., None], rgb("#427b78") * (0.76 + value[..., None] / 520), paper)
        dark = (value > 13) & (value < 72) & (blue > red + 3)
        pixels[dark] += rgb("#171715")
    else:
        blue_fabric = np.clip((blue - red - 8) / 30, 0, 1)[..., None]
        teal = rgb("#3e7d7b") * (0.55 + value[..., None] / 260)
        pixels = src * rgb("#d7e2db") / 255 * (1 - blue_fabric) + teal * blue_fabric
    save(model, pixels + weave)


def paint_patients(model, weave):
    pos = mesh_positions(model, "Clothes")
    x, y, z = pos.transpose(2, 0, 1)
    mapped = np.isfinite(y)
    shirt = y > (1.005 if model == "patient_a" else 1.03)
    front = (z > 0.07) & (np.abs(x) < 0.18)
    belt = np.abs(y - 1.012) < 0.02
    seam = np.abs(np.abs(x) - 0.125) < 0.003
    source = np.asarray(Image.open(CHARACTERS / f"{model}_{model}_cloth_base.jpg").resize((SIZE, SIZE)),
                        dtype=np.float32).mean(axis=2)
    folds = 1.0 + np.clip((source - 115) / 550, -0.13, 0.13)
    # Push colors out beyond island edges to keep mipmaps from exposing bright atlas seams.
    for index, (top, bottom) in enumerate(PALETTES):
        color = np.where(shirt[..., None], rgb(top), rgb(bottom)) * folds[..., None] + weave
        opening = front & (np.abs(x) < .011) & (y > 1.04) & (y < 1.50)
        if index % 3 == 0:
            color[shirt & ((y < 1.065) | ((np.abs(x) > .60) & (y > 1.28)))] *= .86
        elif index % 3 == 1:
            pocket = front & (x > .066) & (x < .138) & (y > 1.28) & (y < 1.38)
            color[pocket] *= .89
            color[opening] *= .78
        else:
            color[opening] = rgb("#d2c4ad") * folds[opening, None]
            color[shirt & front & seam] *= .90
        color[belt & ~shirt] *= .88
        keep = mapped.copy()
        for _ in range(8):
            for dx, dy in ((0, 1), (0, -1), (1, 0), (-1, 0)):
                fill = ~keep & np.roll(keep, (dy, dx), axis=(0, 1))
                color[fill] = np.roll(color, (dy, dx), axis=(0, 1))[fill]
                keep[fill] = True
        color[~keep] = rgb(top)
        save(f"{model}_{index}", color)


def paint_doctor_hair(weave):
    x, y, z = mesh_positions("doctor", "Hair_SimpleParted").transpose(2, 0, 1)
    x, y, z = np.nan_to_num(x), np.nan_to_num(y), np.nan_to_num(z)
    sides = np.clip((np.abs(x) - .054) / .021, 0, 1)
    temples = sides * np.clip((1.774 - y) / .052, 0, 1) * np.clip((z + .071) / .043, 0, 1)
    source = np.asarray(Image.open(CHARACTERS / "doctor_T_Hair_1_BaseColor.jpg").resize((SIZE, SIZE)),
                        dtype=np.float32).mean(axis=2)
    strands = 1.0 + (source - 130) / 460
    color = rgb("#51453c") + temples[..., None] * (rgb("#9a9690") - rgb("#51453c"))
    save("doctor_hair", color * strands[..., None] + weave * .65)


def main():
    OUTPUT.mkdir(exist_ok=True)
    y, x = np.mgrid[:SIZE, :SIZE]
    rng = np.random.default_rng(103)
    weave = (2.2 * np.sin(x * 1.8) * np.sin(y * 2.7) + rng.normal(0, 1.25, (SIZE, SIZE)))[..., None]
    for model in ("doctor", "nurse"):
        paint_uniform(model, weave)
    for model in ("patient_a", "nurse"):
        paint_patients(model, weave)
    paint_doctor_hair(weave)


if __name__ == "__main__":
    main()
