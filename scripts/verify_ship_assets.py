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


def projection():
    model_dir = ASSETS.parents[3] / "model_data"
    index = json.loads((model_dir / "fleet/index.json").read_bytes())
    result = {}
    def sha(name):
        with (model_dir / name).open("rb") as stream:
            return digest(stream).hex()
    for ship in json.loads((ASSETS / "data/holoviews.json").read_bytes())["models"]:
        code = str(ship["id"])
        if (model_dir / (code + ".mesh.gz")).exists():
            name = code + ".mesh.gz"
            result[code] = dict(file=name, digest=sha(name), glass=sha(code + ".panes"))
        elif code in index and index[code] == hashlib.sha256(ship["url"].encode()).hexdigest()[:18]:
            name = f"fleet/{index[code]}.pack"
            result[code] = dict(file=name, digest=sha(name))
    return result


def verify_armory(apk):
    folder = ASSETS / "armory"
    index = apk.read("assets/armory/index.json")
    require(index == (folder / "index.json").read_bytes(), "Incorrect weapon index")
    items = json.loads(index)
    require(len(items) >= 350, "Weapon list incomplete")
    renders = {item["image"] for item in items.values()}
    for key in renders:
        raw = apk.read(f"assets/armory/{key}.webp")
        require(raw[:4] == b"RIFF" and hashlib.sha256(raw).hexdigest()[:16] == key, f"Invalid render {key}")
    for entry in items.values():
        require(len(entry["cm"]) == 3 and min(entry["cm"]) > 0, entry["class"])
        for port in entry["ports"].values():
            require(len(port) in (1,3) and port[0] > 0 and all(0 <= p <= 1 for p in port[1:]), entry["class"])
    for logo in folder.glob("*.png"):
        require(apk.getinfo("assets/armory/" + logo.name).file_size > 0, logo.name)
    print(f"Verified {len(items)} armory entries, {len(renders)} distinct renders")


def verify_ships(apk):
    verify_armory(apk)
    # Android packages .mesh.gz and .uvmesh.gz as unwrapped streams without .gz.
    root = ASSETS / "ships"
    sources = {file.relative_to(root).as_posix().removesuffix(".gz"): file
               for file in root.rglob("*") if file.is_file()}
    bundled = [name.removeprefix("assets/ships/") for name in apk.namelist()
               if name.startswith("assets/ships/") and not name.endswith("/")]
    require(sorted(bundled) == sorted(sources), "APK ship files differ from source")
    models = json.loads(apk.read("assets/data/holoviews.json"))["models"]
    manifest = json.loads(apk.read("assets/data/ship_models.json"))
    require(manifest == projection(), "Model map does not match source")
    require(apk.filename is None or Path(apk.filename).stat().st_size < 170_000_000,
            "Unexpected APK growth. Check for bulk fleet assets.")
    needed = {"hercules_normals.webp", "hercules_paint.webp", "hercules_finish.webp"}
    variants = {"162": "C2 Hercules", "163": "M2 Hercules", "164": "A2 Hercules"}
    geometry = {}
    for model in models:
        code = str(model["id"])
        require(code not in geometry, f"Duplicate model {code}")
        if code in variants:
            require(model["name"] == variants[code], f"Wrong Hercules ID {code}")
            name = f"{code}.uvmesh"
            needed.add(name)
        else:
            name = manifest.get(code, {}).get("file",model["url"])
            require(name and model["url"].endswith(".ctm"),f"Missing model {code}")
            paint = f"underside/{code}.webp"
            if paint in sources:
                needed.add(paint)
        geometry[code] = name
    require(variants.keys() <= geometry.keys(), "Hercules model missing")

    require(needed == set(sources), f"Unexpected or missing files: {needed ^ set(sources)}")
    hashes = set()
    for name, file in sources.items():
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
    if sys.argv[1] == "--index":
        (ASSETS / "data/ship_models.json").write_text(json.dumps(projection(),sort_keys=True,separators=(",",":")),encoding="utf8")
    else:
        with ZipFile(sys.argv[1]) as archive:
            verify_ships(archive)
