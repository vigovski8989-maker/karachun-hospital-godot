"""Measure the relative facial depth of an illustrated orthographic view."""
import argparse
from pathlib import Path

import cv2
import mediapipe as mp
import numpy as np
from PIL import Image


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sheet", type=Path)
    parser.add_argument("model", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--crop", nargs=4, required=True, type=int,
                        metavar=("LEFT", "TOP", "RIGHT", "BOTTOM"))
    args = parser.parse_args()
    image = np.asarray(Image.open(args.sheet).convert("RGB").crop(args.crop))
    size = 640
    factor = size / max(image.shape[:2])
    scaled = cv2.resize(image, None, fx=factor, fy=factor, interpolation=cv2.INTER_CUBIC)
    x, y = ((size - n) // 2 for n in (scaled.shape[1], scaled.shape[0]))
    padded = np.full((size, size, 3), (164, 164, 151), np.uint8)
    padded[y:y + scaled.shape[0], x:x + scaled.shape[1]] = scaled
    options = mp.tasks.vision.FaceLandmarkerOptions(
        base_options=mp.tasks.BaseOptions(model_asset_path=str(args.model)),
        running_mode=mp.tasks.vision.RunningMode.IMAGE,
        num_faces=1,
    )
    with mp.tasks.vision.FaceLandmarker.create_from_options(options) as detector:
        result = detector.detect(mp.Image(image_format=mp.ImageFormat.SRGB, data=padded))
    if len(result.face_landmarks) != 1:
        raise RuntimeError(f"Expected one face in the crop {args.crop}")
    left, top, _, _ = args.crop
    points = np.array([((p.x * size - x) / factor + left, (p.y * size - y) / factor + top, p.z * size / factor)
                       for p in result.face_landmarks[0]], np.float32)
    np.savez_compressed(args.output, front=points)
    print("FACE_GUIDE_OK", args.output, len(points))


if __name__ == "__main__":
    main()
