"""Dye the therapist's coat for role changes while keeping the face and hands."""
from pathlib import Path

import numpy as np
from PIL import Image


def dye(source: Path, target: Path, color: tuple[float, float, float], panels: bool) -> None:
    rgb = np.asarray(Image.open(source).convert("RGB"), dtype=np.float32) / 255.
    luminance = rgb @ np.array([.2126, .7152, .0722])
    if panels:
        mask = np.ones(rgb.shape[:2], dtype=np.float32)
    else:
        # Skin and leather are much warmer than the cream cloth. The wide
        # lower chart contains the face, except for the collar at its edge.
        warm = rgb[:, :, 0] - rgb[:, :, 1]
        mask = np.clip((.105 - warm) / .035, 0., 1.) * np.clip((luminance - .43) / .15, 0., 1.)
        mask[int(.748 * mask.shape[0]):int(.946 * mask.shape[0])] = 0.
    # Use the same midtone on both pieces; the source lighting is slightly
    # different where the two atlases meet at the waist.
    strength = np.clip(1. + .48 * (luminance / .76 - 1.), .55, 1.18)
    tinted = strength[:, :, None] * np.array(color)[None, None, :]
    result = np.clip(np.rint((rgb * (1. - mask[:, :, None]) + tinted * mask[:, :, None]) * 255.), 0, 255)
    Image.fromarray(result.astype(np.uint8)).save(target, quality=94, optimize=True)


if __name__ == "__main__":
    clinic = Path(__file__).resolve().parents[2] / "assets" / "chars" / "clinic"
    for role, color in [("chief", (.27, .32, .40)), ("surgeon", (.32, .58, .56))]:
        dye(clinic / "therapist_reference_Image_0.jpg", clinic / f"therapist_{role}_upper.jpg", color, False)
        dye(clinic / "therapist_reference_Doctor coat panels.png", clinic / f"therapist_{role}_coat.jpg", color, True)
