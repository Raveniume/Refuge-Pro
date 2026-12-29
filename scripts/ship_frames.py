"""Measure the displayed geometry in its current pose, before Android opens it.

RSI CTMs store the source AABB in centimetres. StarBreaker exports in metres.
The mobile buffers have already been normalized, so the source unit scales
only the *rendered* vertex bounds. Store both the actual camera pivot and
metres to avoid scanning hundreds of thousands of points on every open.
"""

import argparse
import gzip
import hashlib
import json
import math
import struct
from pathlib import Path
from zipfile import ZipFile

from starlifter_mesh import read_mesh

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "app/src/main/assets"
DATA = ASSETS / "data"
OUTPUT = DATA / "ship_frames.json"

# These source CTMs use metres rather than centimetres. Several concept
# previews are scaled maquettes with no trustworthy world unit. Keep their
# camera bounds but let the catalog supply just the three labels.
METRIC = {103, 149, 174, 260, 278, 279}
NO_UNIT = {71, 91, 97, 100, 116, 155, 165, 186, 187, 317}


def read(p):
    return json.loads(p.read_bytes())


def digest(data):
    return hashlib.sha256(data).hexdigest()


def inventory():
    return (
        read(DATA / "ship_models.json"),
        read(DATA / "flight_scenes.json")["scenes"],
    )


def check(table):
    catalog, flights = inventory()
    models = {str(v["id"]) for v in read(DATA / "holoviews.json")["models"]}
    if set(table["base"]) != models or set(table["flight"]) != set(flights):
        raise ValueError("Incomplete ship frame catalog")
    for group in ["base", "flight"]:
        for code, row in table[group].items():
            if group == "base" and code in catalog:
                key = catalog[code]["digest"]
            elif group == "base":
                key = digest((ASSETS / f"ships/{code}.uvmesh.gz").read_bytes())
            else:
                key = flights[code].get("sha256") or digest(
                    (ASSETS / f"ships/flight/{code}.hull").read_bytes()
                )
            if row[0] != key or len(row) != 9:
                raise ValueError(f"Stale geometry for {group}/{code}")
            if (
                not all(math.isfinite(n) for n in row[1:])
                or not 0 <= row[1] < 10000
                or (row[1] == 0) != (group == "base" and int(code) in NO_UNIT)
                or not 0 < row[2] <= 1
                or not all(row[i] < row[i + 3] for i in range(3, 6))
            ):
                raise ValueError(f"Invalid extent for {group}/{code}")
    return len(table["base"]), len(table["flight"])


def public_scale(root, url):
    code = digest(url.encode())[:18]
    with (root / f"{code}.ctm").open("rb") as f:
        head = f.read(36)
        if head[:12] != b"OCTM\x05\0\0\0MG2\0":
            raise ValueError(f"Expected MG2 input for {code}")
        f.seek(struct.unpack_from("<I", head, 32)[0], 1)
        bounds = f.read(36)
    if bounds[:4] != b"MG2H":
        raise ValueError(code)
    values = struct.unpack_from("<6f", bounds, 12)
    return max(values[i + 3] - values[i] for i in range(3)) / 100


def measure(key, unit, raw, kind):
    import numpy as np

    if kind == "flight":
        if raw[:4] != b"RFU3":
            raise ValueError(key)
        offset, stride, fmt = 28, 16, "<i2"
    elif kind == "uv":
        offset, stride, fmt = 16, 28, "<f4"
    elif kind == "pack":
        offset, stride, fmt = 8, 10, "<i2"
    else:
        offset, stride, fmt = 4, 20, "<f4"
    n = struct.unpack_from("<I", raw, 4 if kind in ("flight", "uv") else 0)[0]
    v = np.ndarray((n, 3), fmt, raw, offset, (stride, np.dtype(fmt).itemsize))
    if fmt == "<i2":
        v = v.astype("f4") / 64000
    lo, hi = v.min(0), v.max(0)
    radius = np.linalg.norm(v, axis=1).max() + np.linalg.norm((hi + lo) * 0.5)
    return [
        key,
        round(unit, 6),
        round(min(1.0, 0.52 / float(radius)), 8),
        *[round(float(x), 8) for x in (*lo, *hi)],
    ]


def build(ctm, roots, scales, rebuild=False):
    table = {"base": {}, "flight": {}}
    old = read(OUTPUT) if OUTPUT.is_file() and not rebuild else {}
    catalog, flights = inventory()
    urls = {str(s["id"]): s["url"] for s in read(DATA / "holoviews.json")["models"]}

    def saved(kind, code, key):
        prev = old.get(kind, {}).get(code)
        if not prev or prev[0] != key:
            return False
        table[kind][code] = prev
        return True

    for code, url in urls.items():
        info = catalog.get(code)
        if info is None:
            key = digest((ASSETS / f"ships/{code}.uvmesh.gz").read_bytes())
            if saved("base", code, key):
                continue
            table["base"][code] = measure(
                key, 94.0, read_mesh(ASSETS / "ships", code), "uv"
            )
        else:
            key = info["digest"]
            if saved("base", code, key):
                continue
            payload = (ROOT / "model_data" / info["file"]).read_bytes()
            if digest(payload) != key:
                raise ValueError(code)
            unit = public_scale(ctm, url)
            if int(code) in METRIC:
                unit *= 100
            if int(code) in NO_UNIT:
                unit = 0
            table["base"][code] = measure(
                key,
                unit,
                gzip.decompress(payload),
                "pack" if info["file"].endswith(".pack") else "mesh",
            )

    for code, entry in flights.items():
        key = entry.get("sha256") or digest(
            (ASSETS / f"ships/flight/{code}.hull").read_bytes()
        )
        if saved("flight", code, key):
            continue
        if "sha256" in entry:
            with ZipFile(ROOT / f"model_data/flight/{code}.flight") as z:
                raw = gzip.decompress(z.read(f"{code}.hull"))
        else:
            raw = gzip.decompress((ASSETS / f"ships/flight/{code}.hull").read_bytes())
        span = scales.get(code)
        for directory in roots:
            report = directory / f"results/{code}.json"
            if not report.is_file():
                continue
            item = read(report)
            if item.get("hash") != key or item.get("entity") != entry["entity"]:
                continue
            reference = directory / f"compare/{code}.json"
            span = item.get("span") or (
                read(reference)["span"] if reference.exists() else span
            )
            if span:
                break
        if not span:
            raise ValueError(f"No metre scale for {code}")
        table["flight"][code] = measure(key, max(span), raw, "flight")
    print("Measured", check(table))
    OUTPUT.write_text(
        json.dumps(table, separators=(",", ":"), sort_keys=True) + "\n",
        encoding="utf8",
        newline="\n",
    )


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--ctm", type=Path, default=ROOT / "qa/current/meshcheck")
    ap.add_argument("--sources", type=Path, nargs="*", default=[])
    ap.add_argument(
        "--scale-file",
        type=Path,
        help="External bake spans keyed by an internal model ID",
    )
    ap.add_argument("--verify", action="store_true")
    ap.add_argument("--rebuild", action="store_true")
    args = ap.parse_args()
    if args.verify:
        print("Verified", check(read(OUTPUT)))
    else:
        build(
            args.ctm,
            args.sources,
            read(args.scale_file) if args.scale_file else {},
            args.rebuild,
        )
