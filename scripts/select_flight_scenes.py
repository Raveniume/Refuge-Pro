"""Stage manually reviewed StarBreaker models, then pin their published revision.

Local inputs belong in qa/ or build/. This command never changes the existing
illustrations. Invoke it first with --stage and a list of visually approved IDs.
Commit/push only the resulting model_data/flight files. Then run --pin with that
commit's full id. APK checks re-read the exact files shipped by that revision.
"""

import argparse
import gzip
import hashlib
import json
import re
import struct
import subprocess
from functools import lru_cache
from pathlib import Path
from zipfile import ZIP_STORED, ZipFile

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "model_data" / "flight"
DATA = ROOT / "app/src/main/assets/data"
INDEX = DATA / "flight_scenes.json"
LOCAL = {244, 301}
WOLF_DETAIL = {302, 305}
SOURCES = ROOT / "scripts/flight_sources.json"


def read(path):
    return json.loads(path.read_bytes())


def require(check, info):
    if not check:
        raise ValueError(info)


@lru_cache(maxsize=1)
def directory():
    rows = read(DATA / "wiki_directory.json")["vehicles"]
    names = {
        m["id"]: m["name"].lower() for m in read(DATA / "holoviews.json")["models"]
    }

    return read(SOURCES), rows, names


def binding(code, build):
    sources, rows, names = directory()
    klass = sources.get(str(code))

    def same_gallery(v):
        # The matrix and holoviews do not share an ID namespace. For example,
        # Retaliator has matrix ID 72 and gallery ID 99. An exact name is
        # usable only with the already matched game class and build.
        if code >= 500000 or v.get("id") == code:
            return True
        if v.get("id") in names or code not in names or not klass:
            return False
        maker = klass.partition("_")[0]
        return v["name"].lower().removeprefix(maker + " ") == names[code]

    matches = [
        v
        for v in rows
        # Keys from 500000 are local to this catalog. Some variants have no
        # gallery ID or share it with another hull. Only their class is unique.
        if same_gallery(v)
        and v.get("version") == build
        and (v.get("class_name") or "").lower() == klass
    ]
    require(klass and len(matches) == 1, f"Mismatched ship {code} for {build}")
    result = {"entity": klass}
    gallery = matches[0].get("id")
    if code >= 500000 and gallery in names:
        require(0 < gallery < 500000, code)
        result["gallery"] = gallery
    return result


def inspect(path, code, full=False):
    size = path.stat().st_size
    require(0 < size <= 8 * 1024 * 1024, path)
    sha = hashlib.sha256(path.read_bytes()).hexdigest()
    with ZipFile(path) as package:
        names = [
            f"{code}{s}" for s in (".hull", "-seams.webp", "-marks.webp", "-logo.webp")
        ]
        require(names == package.namelist(), path)
        require(
            all(
                p.compress_type == ZIP_STORED and 0 < p.file_size <= size
                for p in package.infolist()
            ),
            path,
        )
        body = gzip.decompress(package.read(names[0]))
        magic, vertices, *counts = struct.unpack_from("<4sI5I", body)
        offset = 28 + vertices * 16
        require(
            magic == b"RFU3"
            and 3 <= vertices <= 1580000
            and counts[0] > 0
            and all(n % 3 == 0 for n in counts)
            and sum(counts) <= 5100000
            and offset + 4 * sum(counts) == len(body),
            path,
        )
        for name in names[1:]:
            image = package.read(name)
            require(image[:4] == b"RIFF" and image[8:12] == b"WEBP", name)
        if full:
            import io

            import numpy as np
            from PIL import Image

            verts = np.frombuffer(
                body,
                dtype=[
                    ("pos", "<i2", 3),
                    ("normal", "i1", 3),
                    ("rgb", "u1", 3),
                    ("tex", "<f2", 2),
                ],
                offset=28,
                count=vertices,
            )
            indices = np.frombuffer(body, dtype="<u4", offset=offset).cumsum(dtype="u4")
            require(
                np.max(indices) < vertices and np.isfinite(verts["tex"]).all(), path
            )
            normals = np.linalg.norm(verts["normal"].astype("f4") / 127, axis=1)
            require(
                np.all((normals > 0.98) & (normals < 1.02)), f"Invalid normals: {path}"
            )
            require(np.max(np.abs(verts["pos"].astype("i4"))) <= 32002, path)
            for name in names[1:]:
                with Image.open(io.BytesIO(package.read(name))) as image:
                    require(max(image.size) <= 2048, name)
                    image.load()
    return {"bytes": size, "sha256": sha}


def verify(index):
    require(re.fullmatch(r"[a-f0-9]{40}", index["revision"]), "Unpinned flight models")
    models = {int(i): value for i, value in index["scenes"].items()}
    require(
        {i for i, v in models.items() if "bytes" not in v} == LOCAL,
        "Wrong built-in models",
    )
    files = {int(f.stem) for f in OUTPUT.glob("*.flight")}
    require(WOLF_DETAIL <= files, "Missing full detail Wolf models")
    require(files == models.keys() - LOCAL, "Unlisted or missing flight models")
    for code, entry in models.items():
        chosen = binding(code, index["version"])
        require(
            entry["entity"] == chosen["entity"]
            and entry.get("gallery") == chosen.get("gallery"),
            code,
        )
        if code not in LOCAL:
            actual = inspect(OUTPUT / f"{code}.flight", code)
            require(all(entry[k] == value for k, value in actual.items()), code)
    return len(files)


def stage(folder, ids):
    root = folder.resolve()
    require(any(root.is_relative_to(ROOT / d) for d in ("qa", "build")), root)
    build = read(INDEX)["version"]
    items = []
    for code in ids:
        require(code not in LOCAL, code)
        info = read(root / "results" / f"{code}.json")
        src = root / "drafts" / f"{code}.flight"
        require(
            info["entity"] == binding(code, build)["entity"] and info["id"] == code,
            code,
        )
        for angle in ("oblique", "top", "front", "back", "side", "ventral"):
            require(
                (
                    root
                    / ("views" if code in WOLF_DETAIL else "renders")
                    / f"review-{code}-{angle}.webp"
                ).is_file(),
                (code, angle),
            )
        require(
            inspect(src, code, full=True)
            == {"bytes": info["bytes"], "sha256": info["hash"]},
            code,
        )
        items.append(src)
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for src in items:
        (OUTPUT / src.name).write_bytes(src.read_bytes())
    print(
        "Approved", len(items), "files", sum(f.stat().st_size for f in items), "bytes"
    )


def pin(revision):
    require(
        re.fullmatch(r"[a-f0-9]{40}", revision), "Use the published commit's full hash"
    )
    doc = read(INDEX)
    doc["scenes"] = {k: v for k, v in doc["scenes"].items() if int(k) in LOCAL}
    doc["revision"] = revision
    for file in sorted(OUTPUT.glob("*.flight"), key=lambda f: int(f.stem)):
        ident = int(file.stem)
        relative = file.relative_to(ROOT).as_posix()
        committed = subprocess.check_output(
            ["git", "show", f"{revision}:{relative}"], cwd=ROOT
        )
        require(committed == file.read_bytes(), f"Unpublished file {relative}")
        doc["scenes"][str(ident)] = dict(
            **binding(ident, doc["version"]), **inspect(file, ident)
        )
    print("Pinned", verify(doc), "models to", revision)
    INDEX.write_text(
        json.dumps(doc, ensure_ascii=False, indent=2) + "\n",
        encoding="utf8",
        newline="\n",
    )


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    group = p.add_mutually_exclusive_group(required=True)
    group.add_argument("--stage", type=Path)
    group.add_argument("--pin")
    group.add_argument("--verify", action="store_true")
    p.add_argument("--ids", type=int, nargs="+")
    a = p.parse_args()
    if a.stage:
        if not a.ids:
            p.error("--stage requires --ids")
        stage(a.stage, a.ids)
    elif a.pin:
        pin(a.pin)
    else:
        print("Verified", verify(read(INDEX)), "remote models")
