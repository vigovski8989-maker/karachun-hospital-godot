"""Register the detailed head drawings to the therapist's body coordinates."""
import cv2
import numpy as np
from PIL import Image
from scipy.ndimage import binary_fill_holes, distance_transform_edt, map_coordinates

from prepare_views import ROOT
from reconstruct import smoothstep


# Panel bounds, horizontal origin, horizontal scale and vertical scale.
# The origins are the sagittal plane viewed from the front, side and rear.
PANELS = (
    (0, 497, 258., .247, .242),
    (497, 1038, 710., .272, .246),
    (1038, 1536, 1280., .247, .241),
)
HAIR_TOP = 90.
BODY_HAIR_TOP = 26.0


class HeadSheet:
    def __init__(self, sheet_path=ROOT / "docs" / "therapist-head-turnaround.png"):
        sheet = np.array(Image.open(sheet_path).convert("RGB"))
        if sheet.shape != (1024, 1536, 3):
            raise ValueError("Detailed head calibration requires the 1536 by 1024 turnaround")
        self.panels = []
        for start, end, origin, scale_x, scale_y in PANELS:
            rgb = sheet[:, start:end]
            background = np.median(rgb[:65], axis=0)
            contrast = np.linalg.norm(rgb.astype(np.float32) - background, axis=-1)
            count, labels, stats, _ = cv2.connectedComponentsWithStats((contrast > 17).astype(np.uint8))
            if count < 2:
                raise ValueError(f"No head silhouette in the panel beginning at {start}")
            mask = binary_fill_holes(labels == (1 + np.argmax(stats[1:, cv2.CC_STAT_AREA])))
            # Discard the sage studio backdrop that can fringe the hair even
            # where the cutout includes a single anti-aliased boundary pixel.
            red, green, _ = rgb.astype(np.int16).transpose(2, 0, 1)
            foreground = mask & ((red - green >= 5) | (contrast > 56))
            nearest = distance_transform_edt(~foreground, return_distances=False, return_indices=True)
            rgb = rgb[nearest[0], nearest[1]].astype(np.float32) / 255.0
            color = np.where(rgb <= .04045, rgb / 12.92, ((rgb + .055) / 1.055) ** 2.4)
            self.panels.append((origin - start, scale_x, scale_y, mask, color))

    @staticmethod
    def coordinates(panel, distance, row):
        origin, scale_x, scale_y, _, _ = panel
        return np.broadcast_arrays((row - BODY_HAIR_TOP) / scale_y + HAIR_TOP,
                                   distance / scale_x + origin)

    def body_masks(self, body_views):
        registered = {}
        for name, panel in zip(("front", "right", "back"), self.panels):
            center, mask, color = body_views[name]
            y, x = np.ogrid[:mask.shape[0], :mask.shape[1]]
            coords = self.coordinates(panel, x - center, y)
            head = map_coordinates(panel[3], coords, order=0, mode="constant")
            registered[name] = center, head, color
        return registered

    def body_landmarks(self, landmarks):
        _, _, origin, scale_x, scale_y = PANELS[0]
        guide = landmarks.copy()
        guide[:, 0] = (guide[:, 0] - origin) * scale_x + 322.
        guide[:, 1] = (guide[:, 1] - HAIR_TOP) * scale_y + BODY_HAIR_TOP
        guide[:, 2] *= scale_x
        return guide

    @staticmethod
    def ear_relief(pixels):
        x, row, depth = pixels.T
        distance = np.sqrt(((row - 119.) / 19.) ** 2 + ((depth + 2.) / 13.6) ** 2)
        outline = np.exp(-((distance - .68) / .28) ** 2)
        concha = np.exp(-((row - 119.) / 9.) ** 2 - ((depth - 1.) / 7.) ** 2)
        x += np.sign(x) * smoothstep(34, 49, np.abs(x)) * (3.2 * outline - 1.7 * concha)
        return pixels

    def tint(self, base, pixels):
        x, row, depth = pixels.T
        blend = 1 - smoothstep(181, 204, row)
        # The head drawings show a bare neck. In the overlap use the authored
        # collar and hairline from the outfit where the projected cloth begins.
        collar = smoothstep(166, 184, row)
        saturation = (base[:, 0] - base[:, 2]) / np.maximum(base[:, 0], .07)
        skin = smoothstep(.34, .56, saturation) * smoothstep(.13, .28, base[:, 0])
        blend *= 1 - collar * (1 - skin)
        near = blend > 1e-5
        x, row, depth = x[near], row[near], depth[near]
        angle = np.arctan2(np.abs(x - 1.5), depth + 2.)
        rear = smoothstep(1.89, 2.68, angle)
        side = smoothstep(.49, 1.19, angle)
        frontal_skin = smoothstep(73, 91, row) * (1 - smoothstep(173, 183, row))
        frontal_skin *= 1 - smoothstep(31, 51, np.abs(x - 5))
        frontal_skin *= smoothstep(18, 63, depth)
        side *= 1 - .83 * frontal_skin
        weights = np.column_stack((1 - side, side * (1 - rear), side * rear))
        colors = []
        for panel, axis in zip(self.panels, (x, depth, -x)):
            coords = self.coordinates(panel, axis, row)
            img = panel[4]
            colors.append(np.column_stack([map_coordinates(img[..., c], coords, order=1,
                                                           mode="nearest", prefilter=False)
                                           for c in range(3)]))
        head = np.sum(np.stack(colors, axis=1) * weights[..., None], axis=1)
        base[near] += blend[near, None] * (head - base[near])
        return base
