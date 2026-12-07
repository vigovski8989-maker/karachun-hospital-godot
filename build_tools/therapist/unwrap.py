"""Unwrap a mesh with NumPy and xatlas 0.0.11."""
import sys

import numpy as np
import xatlas


with np.load(sys.argv[1]) as mesh:
    atlas = xatlas.Atlas()
    atlas.add_mesh(mesh["positions"], mesh["triangles"])
    pack = xatlas.PackOptions()
    pack.resolution = 2048
    pack.padding = 7
    pack.bilinear = True
    atlas.generate(pack_options=pack)
    mapping, indices, uv = atlas[0]
    if atlas.atlas_count != 1:
        raise ValueError(f"Expected one texture atlas, got {atlas.atlas_count}")
    np.savez(sys.argv[2], mapping=mapping, indices=indices, uv=uv)
    print("UV_OK", atlas.width, atlas.height, len(mapping), len(indices), flush=True)
