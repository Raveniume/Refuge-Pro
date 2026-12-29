"""Resolve the thrust axis of stock Erkul maneuver ports from matching local rigs.

Regenerate with --starbreaker and --p4k to extract missing hierarchies.
Only the principal direction of a port is used. All performance values
continue to come from the Erkul vessel in the bundled stock catalog.
"""

import argparse
import json
import re
import subprocess
import zipfile
from collections import Counter
from pathlib import Path

DATA = Path(__file__).resolve().parents[1] / "app/src/main/assets/data"


def hierarchy(source, name):
    # 0.3.2 leaves trailing commas on object lists. Read individual port rows.
    text = source.read_text("utf8")
    entity = re.search(r'"entity":\s*"EntityClassDefinition\.([^"]+)"', text)
    assert entity and entity[1].lower() == name, name
    ports = {}
    for row in text.splitlines():
        if '"bone_to_world"' not in row or '"node"' not in row:
            continue
        node = json.loads(row.strip().removesuffix(","))
        # CryEngine is Z-up, +Y forward. The second column maps forward to ship space.
        basis = [v[1] for v in node["bone_to_world"][:3]]
        ports[node["node"].lower()] = basis
    return ports


def thrust_axis(name, part, basis):
    # A rotating nozzle at rest can point down even when it serves a side port.
    # Keep explicit steering roles on the jointed assemblies.
    words = set(name.split("_"))
    if "grav" in name or "grav" in part:
        return None
    if any(tag in part for tag in ("joint", "gimbal", "vector")):
        if "side" in words and "left" in words:
            return 3
        if "side" in words and "right" in words:
            return 2
        if "top" in words or "upper" in words:
            return 5
        if words & {"bottom", "bot", "lower"}:
            return 4
    if not basis:
        return None
    major = max(range(3), key=lambda a: abs(basis[a]))
    if abs(basis[major]) < 0.80 or major == 1:
        return None
    if major == 0:
        return 3 if basis[0] > 0 else 2
    return 4 if basis[2] > 0 else 5


def project(ship, ports):
    result = {}
    for slot in ship["slots"]:
        item = slot.get("item") or {}
        engine = item.get("thruster") or {}
        name = slot["portName"].lower()
        if (
            engine.get("thrusterType") != "Maneuver"
            or "vtol" in name
            or engine.get("onlyActiveInVTOL")
        ):
            continue
        axis = thrust_axis(name, item["className"].lower(), ports.get(name))
        if axis is None:
            return {}
        assert name not in result
        result[name] = axis
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rigs", type=Path)
    parser.add_argument("--p4k", type=Path, required=True)
    parser.add_argument("--starbreaker", type=Path)
    parser.add_argument("--out", type=Path, default=DATA / "thrust_axes.json")
    args = parser.parse_args()
    args.rigs.mkdir(parents=True, exist_ok=True)
    manifest = json.loads((args.p4k.parent / "build_manifest.id").read_bytes())["Data"]
    directions = {}
    with zipfile.ZipFile(DATA / "stock_fittings.zip") as z:
        version = json.loads(z.read("index.json"))["dataVersion"]
        assert version.endswith("-LIVE." + str(manifest["RequestedP4ChangeNum"]))
        for path in sorted(z.namelist()):
            if not path.startswith("v/"):
                continue
            ship = json.loads(z.read(path))
            if ship["vehicle"].get("movementClass") != "Spaceship":
                continue
            name = ship["className"].lower()
            assert re.fullmatch(r"[a-z0-9_]+", name)
            file = args.rigs / (name + ".json")
            if not file.exists() and args.starbreaker:
                subprocess.run(
                    [
                        args.starbreaker,
                        "entity",
                        "export",
                        name,
                        file,
                        "--p4k",
                        args.p4k,
                        "--dump-hierarchy",
                        "--no-interior",
                        "--no-lights",
                        "--no-attachments",
                        "--materials",
                        "none",
                        "--threads",
                        "2",
                    ],
                    check=True,
                )
            axes = project(ship, hierarchy(file, name))
            if axes:
                directions[name] = axes
    package = {"version": version, "ships": directions}
    args.out.write_text(
        json.dumps(package, sort_keys=True, separators=(",", ":")) + "\n",
        encoding="utf8",
    )
    print(
        version,
        len(directions),
        "mapped rigs, distinct maneuver axes:",
        Counter(len(set(v.values())) for v in directions.values()),
    )


if __name__ == "__main__":
    main()
