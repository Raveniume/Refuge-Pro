"""Refresh Wiki port sizes and weapon ratings. Keep calibrated camera/anchor coordinates.
Input folders are the public Wiki responses from project_wiki and the Loot Verse files
from project_field_guide. Use --fetch for new unmodified inventory photographs.
"""

import argparse
import hashlib
import json
import re
import time
from copy import deepcopy
from pathlib import Path

from project_wiki import DATA, group_rows

ASSETS = DATA.parent / "armory"
PHOTOS = DATA.parents[4] / "flutter_chrome/assets/inventory"
SLOTS = {"optics_attach", "barrel_attach", "underbarrel_attach"}


def read(name):
    return json.loads((ASSETS / (name + ".json")).read_bytes())


def sizes(record):
    return {
        port["name"]: port["size"]
        for port in record["ports"]
        if port["name"] in SLOTS and port.get("size", 0) > 0
    }


def photograph(folder, name, fetch):
    assert re.fullmatch(r"[a-z0-9_]+", name)
    path = folder / (name + ".webp")
    if not path.is_file() and fetch:
        import requests

        response = requests.get(
            "https://loot-verse.com/thumbs/" + name + ".webp", timeout=30
        )
        response.raise_for_status()
        if response.content[:4] != b"RIFF" or response.content[8:12] != b"WEBP":
            raise ValueError(name)
        path.write_bytes(response.content)
        time.sleep(0.6)
    data = path.read_bytes()
    if len(data) < 2048 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
        raise ValueError(name)
    return hashlib.sha256(data).hexdigest()[:16], data


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("wiki", type=Path)
    ap.add_argument("loot", type=Path)
    ap.add_argument("--fetch", action="store_true")
    ap.add_argument("--write", action="store_true")
    args = ap.parse_args()
    version = (DATA / "reference_build.txt").read_text().strip()
    game = {r["uuid"]: r for r in group_rows("weapons", version, args.wiki, False)}
    index = read("index")
    photos = read("photos")
    modes = read("modes")
    extra = {row["uuid"]: row for row in read("extra")}
    if modes["build"].lower() != version.lower():
        raise ValueError("Refresh the game firing profiles first")
    family = {
        row["class"]: uid
        for uid, row in index.items()
        if not row["baseView"] or row["class"] == row["family"]
    }
    metadata = json.JSONDecoder().raw_decode(
        (args.loot / "loot.html").read_text("utf8").split("const PACK = ", 1)[1]
    )[0]
    text = (
        (args.loot / "game.zh-CN.js")
        .read_text("utf8")
        .split("I18N.add(", 1)[1]
        .split(",", 1)[1]
    )
    translations = json.JSONDecoder().raw_decode(text)[0]
    art = args.wiki / "art"
    art.mkdir(exist_ok=True)
    new = {}
    for uid, record in game.items():
        if not re.search(r'"(Tripwire|Debonair)"', record["name"]):
            continue
        name = record["class_name"].lower()
        standard = family[name.rsplit("_", 1)[0]]
        # A painted item may use the standard drawing only if measurements,
        # every slot, and the full firing profile agree in the same game build.
        base = game[standard]
        for field in ("personal_weapon", "dimension", "manufacturer"):
            if base[field] != record[field]:
                raise ValueError((name, field))
        if sizes(record) != sizes(base) or metadata["guids"].get(name) != uid:
            raise ValueError(name)
        picture, raw = photograph(art, name, args.fetch)
        if picture in new or picture in (v for k, v in photos.items() if k != uid):
            raise ValueError("Repeated finish " + name)
        new[picture] = raw
        photos[uid] = picture
        index[uid] = dict(
            deepcopy(index[standard]), **{"class": name, "baseView": True}
        )
        modes["weapons"][uid] = modes["weapons"][standard]
        label = (
            translations.get(record["name"]) or translations["g\x04" + record["name"]]
        )
        label = (
            label.replace("阿灵顿", "阿林顿")
            .replace("Tripwire", "绊索")
            .replace(" “", "「")
            .replace("” ", "」")
        )
        extra[uid] = {
            "uuid": uid,
            "name": record["name"],
            "cn": label,
            "class_name": name,
            "size": record["size"],
            "sub_type": record["sub_type"],
            "type": record["type"],
            "manufacturer": {k: record["manufacturer"][k] for k in ("name", "code")},
            "version": record["version"],
            "personal_weapon": {"type": record["personal_weapon"]["type"]},
            "ports": [{k: r[k] for k in ("name", "size")} for r in record["ports"]],
        }
    changed = 0
    for uid, row in index.items():
        current = game[uid]
        if current["class_name"].lower() != row["class"]:
            raise ValueError(uid)
        supported = sizes(current)
        if set(row["ports"]) != set(supported):
            raise ValueError("Recheck camera anchors for " + row["class"])
        for key, number in supported.items():
            row["ports"][key][0] = number
        row["version"] = current["version"]
        brand = current["manufacturer"]["code"]
        row["brand"] = "ASD" if brand == "ASAD" else brand
        firing = current["personal_weapon"]["modes"] or []
        dps = max((m.get("damage_per_second") or 0 for m in firing), default=0)
        changed += row.get("dps") != dps
        row["dps"] = dps
    print(
        "Checked",
        len(index),
        "weapons,",
        changed,
        "DPS changes,",
        len(new),
        "finishes,",
        sum(map(len, new.values())),
        "bytes",
    )
    if not args.write:
        return
    for name, raw in new.items():
        dest = PHOTOS / (name + ".webp")
        if dest.exists() and dest.read_bytes() != raw:
            raise ValueError(name)
        dest.write_bytes(raw)
    for key, doc in [
        ("index", index),
        ("photos", photos),
        ("modes", modes),
        ("extra", list(extra.values())),
    ]:
        (ASSETS / (key + ".json")).write_bytes(
            json.dumps(
                doc, ensure_ascii=False, separators=(",", ":"), allow_nan=False
            ).encode("utf8")
        )


if __name__ == "__main__":
    main()
