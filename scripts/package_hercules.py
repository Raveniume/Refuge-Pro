"""Export just the three owner-supplied meshes and their shared maps for local import.
Run after bake_hercules.py. No private assets are included in the public build.
"""
import gzip
import hashlib
import json
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
assets = ROOT / "app/build/generated/personalAssets/ships"
dest = ROOT / "app/build/outputs/models/Hercules-HD.zip"


def main():
    dest.parent.mkdir(parents=True, exist_ok=True)
    hashes = {}
    with ZipFile(dest, "w", compression=ZIP_DEFLATED, compresslevel=5) as pack:
        for name in ["162.uvmesh", "163.uvmesh", "164.uvmesh",
                     "hercules_paint.webp", "hercules_normals.webp", "hercules_finish.webp"]:
            if name.endswith(".uvmesh"):
                data = gzip.decompress((assets / (name + ".gz")).read_bytes())
            else:
                data = (assets / name).read_bytes()
            pack.writestr(name, data)
            hashes[name] = hashlib.sha256(data).hexdigest()
    # Only fingerprints go to the public build, so untrusted vertex streams
    # are rejected before being sent to the GPU.
    manifest = ROOT / "app/src/main/assets/data/hercules-pack.json"
    manifest.write_text(json.dumps(hashes, indent=2) + chr(10), encoding="ascii")
    print(dest, dest.stat().st_size)


if __name__ == "__main__":
    main()
