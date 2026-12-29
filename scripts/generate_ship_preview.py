"""Build optional first views from pinned, reviewed flight scenes.

The staging folder belongs in qa/ or build/. After comparing each view, copy
only approved .hull files to app/src/main/assets/flight_previews. The APK check
rejects stale files or out-of-range indices.
"""

import argparse
import gzip
import hashlib
import json
import struct
import subprocess
from pathlib import Path
from zipfile import ZipFile

import numpy as np

ROOT = Path(__file__).resolve().parents[1]


def reduce_model(code, meshoptimizer, target, glass):
    path = ROOT / f"model_data/flight/{code}.flight"
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    with ZipFile(path) as z:
        raw = gzip.decompress(z.read(f"{code}.hull"))
    command = [
        "node",
        str(Path(__file__).with_name("reduce_ship.mjs")),
        str(meshoptimizer.resolve()),
        str(target),
        str(glass),
    ]
    result = subprocess.run(command, input=raw, capture_output=True, check=True)
    a, b = struct.unpack_from("<II", result.stdout)
    indices = np.frombuffer(result.stdout, "<u4", a + b, 8)
    source = np.frombuffer(raw, "V16", struct.unpack_from("<I", raw, 4)[0], 28)
    # Keep original positions, normals, color and UV values byte-for-byte.
    active, at, rank = np.unique(indices, return_index=True, return_inverse=True)
    order = np.argsort(at)
    vertices = source[active[order]]
    delta = order.argsort()[rank.ravel()].astype("<u4")
    delta[1:] = delta[1:] - delta[:-1]
    packet = (
        struct.pack("<4sI5I", b"RFU3", len(vertices), a, 0, 0, 0, b)
        + vertices.tobytes()
        + delta.tobytes()
    )
    stream = gzip.compress(packet, 9, mtime=0)
    print(code, len(vertices), len(stream), result.stderr.decode(), flush=True)
    return digest, stream


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--optimizer", type=Path, required=True, help="meshoptimizer 1.3.0 index.js"
    )
    parser.add_argument("--ids", type=int, nargs="+", required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--faces", type=int, default=45000)
    parser.add_argument("--glass", type=int, default=2400)
    parser.add_argument("--review", action="store_true")
    args = parser.parse_args()
    folder = args.out.resolve()
    if not any(folder.is_relative_to(ROOT / base) for base in ("qa", "build")):
        parser.error("Use a staging directory under qa/ or build/")
    folder.mkdir(parents=True, exist_ok=True)
    index = json.loads(
        (ROOT / "app/src/main/assets/data/flight_scenes.json").read_bytes()
    )["scenes"]
    for code in args.ids:
        digest, stream = reduce_model(code, args.optimizer, args.faces, args.glass)
        if index[str(code)]["sha256"] != digest:
            raise ValueError(f"Unpublished model {code}")
        (folder / f"{code}-{digest[:16]}.hull").write_bytes(stream)
        if args.review:
            from bake_flight_materials import preview
            from PIL import Image

            rendered = folder / "review"
            rendered.mkdir(exist_ok=True)
            (rendered / f"{code}.hull").write_bytes(stream)
            for layer in ("seams", "marks", "logo"):
                Image.new("RGBA", (2, 2)).save(rendered / f"{code}-{layer}.webp")
            preview(
                code,
                rendered,
                rendered,
                ["oblique", "top", "side", "ventral", "front", "back"],
                484,
                1,
            )


if __name__ == "__main__":
    main()
