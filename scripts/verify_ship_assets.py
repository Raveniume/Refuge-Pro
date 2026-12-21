"""Verify the actual APK against the same runtime assets for every build variant."""
import gzip
import hashlib
import json
from pathlib import Path
import struct
import sys
from zipfile import ZipFile

ASSETS = Path(__file__).resolve().parents[1] / "app/src/main/assets"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(stream):
    result = hashlib.sha256()
    for block in iter(lambda: stream.read(1024 * 1024), b""):
        result.update(block)
    return result.digest()


def verify_ships(apk):
    # Android packages .mesh.gz and .uvmesh.gz as unwrapped streams without .gz.
    root = ASSETS / "ships"
    sources = {file.relative_to(root).as_posix().removesuffix(".gz"): file
               for file in root.rglob("*") if file.is_file()}
    bundled = [name.removeprefix("assets/ships/") for name in apk.namelist()
               if name.startswith("assets/ships/") and not name.endswith("/")]
    require(sorted(bundled) == sorted(sources), "APK ship files differ from source")
    models = json.loads(apk.read("assets/data/holoviews.json"))["models"]
    index = json.loads(apk.read("assets/ships/fleet/index.json"))
    needed = {"fleet/index.json", "hercules_normals.webp", "hercules_paint.webp", "hercules_finish.webp"}
    variants = {"162": "C2 Hercules", "163": "M2 Hercules", "164": "A2 Hercules"}
    geometry = {}
    for model in models:
        code = str(model["id"])
        require(code not in geometry, f"Duplicate model {code}")
        if code in variants:
            require(model["name"] == variants[code], f"Wrong Hercules ID {code}")
            name = f"{code}.uvmesh"
        elif f"{code}.mesh" in sources:
            name = f"{code}.mesh"
            needed.add(f"{code}.panes")
        else:
            key = hashlib.sha256(model["url"].encode()).hexdigest()[:18]
            require(index.get(code) == key, f"Missing or mismatched fleet entry {code}")
            name = f"fleet/{key}.pack"
        geometry[code] = name
        needed.add(name)
    require(variants.keys() <= geometry.keys(), "Hercules model missing")
    require(set(index) == {k for k, v in geometry.items() if v.endswith(".pack")}, "Stale fleet aliases")
    require(needed == set(sources), f"Unexpected or missing files: {needed ^ set(sources)}")
    hashes = set()
    for name, file in sources.items():
        if name == "fleet/index.json":
            # Git may check out the same text as CRLF on Windows and LF on the release runner.
            require(file.read_text(encoding="utf-8") == apk.read("assets/ships/" + name).decode("utf-8").replace("\r\n", "\n"),
                    "Stale ship index")
            continue
        opener = gzip.open if file.suffix == ".gz" else open
        with opener(file, "rb") as src, apk.open("assets/ships/" + name) as packaged:
            expected = digest(src)
            require(expected == digest(packaged), f"Stale or corrupt ship asset: {name}")
        if name.endswith(".uvmesh"):
            with apk.open("assets/ships/" + name) as model:
                magic, vertices, indices, glass = struct.unpack("<4sIII", model.read(16))
            require(magic == b"RUV1" and vertices and indices and 0 < glass <= indices, name)
            require(apk.getinfo("assets/ships/" + name).file_size == 16 + vertices * 28 + indices * 4, name)
            hashes.add(expected)
    require(len(hashes) == len(variants), "Hercules variants must have distinct models")
    print(f"Verified {len(models)} ship IDs, {len(set(geometry.values()))} meshes and {len(sources)} runtime files")


if __name__ == "__main__":
    with ZipFile(sys.argv[1]) as archive:
        verify_ships(archive)
