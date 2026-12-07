from pathlib import Path

import cv2
import numpy as np
from PIL import Image
from scipy.ndimage import binary_fill_holes


ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / ".godot" / "therapist-reconstruction"
SHEET = ROOT / "docs" / "therapist-turnaround.png"
VIEWS = {
    "front": (75, 568, 322),
    "right": (617, 895, 745),
    "back": (979, 1468, 1223),
}


def isolate(source, low, high):
    original = source[:994, low:high].copy()
    samples = np.concatenate((original[:, :12], original[:, -12:]), axis=1)
    background = np.median(samples.astype(np.float32), axis=1)[:, None, :]
    difference = np.linalg.norm(original.astype(np.float32) - background, axis=2)
    h, w = difference.shape
    # Give GrabCut certain background around the contour and strong foreground well within it.
    mask = np.full((h, w), cv2.GC_PR_BGD, np.uint8)
    mask[difference <= 7.0] = cv2.GC_BGD
    mask[difference >= 13.0] = cv2.GC_PR_FGD
    mask[difference >= 33.0] = cv2.GC_FGD
    mask[:15] = cv2.GC_BGD
    mask[:, :12] = cv2.GC_BGD
    mask[:, -12:] = cv2.GC_BGD
    mask[976:, :] = cv2.GC_BGD
    m1, m2 = np.zeros((1, 65), np.float64), np.zeros((1, 65), np.float64)
    cv2.grabCut(original, mask, None, m1, m2, 5, cv2.GC_INIT_WITH_MASK)
    keep = np.isin(mask, [cv2.GC_PR_FGD, cv2.GC_FGD]).astype(np.uint8)
    # Preserve the opening in the coat and between the legs while dropping floor shadows.
    for i in range(934, h):
        keep[i] &= (difference[i] >= 18.0).astype(np.uint8)
    count, labels, stats, _ = cv2.connectedComponentsWithStats(keep)
    assert count >= 2
    keep = labels == stats[1:, cv2.CC_STAT_AREA].argmax() + 1
    kept = binary_fill_holes(keep)
    # Restore visible passages between hands/coat rather than filling large silhouette holes.
    removed = (kept & ~keep).astype(np.uint8)
    count, labels, stats, _ = cv2.connectedComponentsWithStats(removed)
    for i in range(1, count):
        if stats[i, cv2.CC_STAT_AREA] < 270:
            keep[labels == i] = True
    rr, cc = np.nonzero(keep)
    return original, keep, low + int(cc.min()), low + int(cc.max()), int(rr.min()), int(rr.max())


def main():
    WORK.mkdir(parents=True, exist_ok=True)
    source = np.asarray(Image.open(SHEET).convert("RGB"))
    if source.shape[:2] != (1024, 1536):
        raise ValueError("The camera calibration expects the approved 1536x1024 sheet")
    processed = {}
    for name, (low, high, center) in VIEWS.items():
        rgb, mask, left, right, top, bottom = isolate(source, low, high)
        output = np.concatenate((rgb, mask[:, :, None].astype(np.uint8) * 255), axis=2)
        Image.fromarray(output).save(WORK / f"{name}.png")
        processed[name] = (rgb, mask)
        print(name, "native bounds", left, right, top, bottom, "center", center)
    for row in (27, 45, 82, 110, 150, 185, 220, 250, 290, 330, 365, 410, 465, 510, 550, 595, 630, 690, 720, 768, 810, 896, 931, 950, 965):
        line = [row]
        for name, (low, _, center) in VIEWS.items():
            keys = np.flatnonzero(np.diff(np.pad(processed[name][1][row], 1).astype(int)))
            line.append((keys + low - center).reshape(-1, 2).tolist())
        print(line)


if __name__ == "__main__":
    cv2.setNumThreads(3)
    main()
