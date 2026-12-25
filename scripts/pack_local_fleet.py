"""Prepare the bundled offline fleet from the validated ModelReviewTest exports.
Requires numpy and moderngl. Only the runtime assets belong in the Android source set.
"""
import gzip
import hashlib
import json
import struct
from pathlib import Path

import numpy as np

from bake_local_ship import ambient_visibility, OUTPUT, ROOT


def pack(raw):
    n, = struct.unpack_from("<I", raw)
    end = 4 + n * 20
    v = np.frombuffer(raw, dtype=[("p", "<f4", 3), ("normal", "i1", 4), ("paint", "u1", 4)], count=n, offset=4)
    indices = np.frombuffer(raw, "<u4", offset=end)
    assert 3 <= n <= 1580000 and len(indices) % 3 == 0 and indices.max() < n
    pos = v["p"].copy()
    assert np.isfinite(pos).all() and np.max(abs(pos)) < .501
    normals = v["normal"][:, :3].astype("f4") / 127
    # Retain the original topology and all hard-edge splits. The depth maps
    # give the hull recesses occlusion even on the unphotographed underside.
    light = ambient_visibility(pos, normals, indices)
    out = np.empty(n, dtype=[("p", "<i2", 3), ("normal", "i1", 3), ("ao", "u1")])
    out["p"] = np.rint(pos * 64000)
    out["normal"] = v["normal"][:, :3]
    out["ao"] = np.rint(255 * light)
    return gzip.compress(struct.pack("<II", n, len(indices)) + out.tobytes() + indices.tobytes(), 4, mtime=0)


def main():
    models = json.loads((ROOT / "app/src/main/assets/data/holoviews.json").read_bytes())["models"]
    directory = OUTPUT / "fleet"
    directory.mkdir(parents=True, exist_ok=True)
    refs = {}
    for model in models:
        code = str(model["id"])
        if (OUTPUT / (code + ".mesh.gz")).exists() or (ROOT / "app/src/main/assets/ships" / (code + ".uvmesh.gz")).exists():
            continue
        key = hashlib.sha256(model["url"].encode()).hexdigest()[:18]
        target = directory / (key + ".pack")
        if not target.exists():
            data = pack((ROOT / "qa/current/meshcheck" / (key + ".bin")).read_bytes())
            tmp = target.with_suffix(".tmp")
            tmp.write_bytes(data)
            tmp.replace(target)
        refs[code] = key
        print(len(refs), code, target.stat().st_size, flush=True)
    (directory / "index.json").write_text(json.dumps(refs), "ascii")


if __name__ == "__main__":
    main()
