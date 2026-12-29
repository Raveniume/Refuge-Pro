"""Verify the actual APK against the same runtime assets for every build variant."""
import gzip
import hashlib
import json
from pathlib import Path
import struct
import sys
from zipfile import ZipFile

from select_flight_scenes import verify as verify_flight_catalog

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
    for component in ("photos","modes","extra"):
        require(apk.read(f"assets/armory/{component}.json") == (folder/f"{component}.json").read_bytes(),
                f"Wrong {component} data")
    photos=json.loads(apk.read("assets/armory/photos.json"))
    modes=json.loads(apk.read("assets/armory/modes.json"))["weapons"]
    require(set(modes)<=set(items), "Orphan weapon profile")
    build = apk.read("assets/data/reference_build.txt").decode("ascii").strip().lower()
    variants = {row["uuid"] for row in json.loads(apk.read("assets/armory/extra.json"))
                if '"Tripwire"' in row["name"] or '"Debonair"' in row["name"]}
    require(len(variants) == 17 and variants <= set(photos) & set(modes) & set(items),
            "Missing linked weapon finishes")
    require(len({photos[i] for i in variants}) == len(variants), "Repeated inventory photo")
    require(all(row["version"].lower() == build for row in items.values()), "Incorrect weapon mount build")
    for family in ("asad_rifle_energy_01","volt_rifle_energy_01","ksar_lmg_energy_01","ksar_pistol_energy_01"):
        ids=[uuid for uuid,row in items.items() if row["family"]==family]
        require(ids and all(i in modes and i in photos for i in ids), f"Incomplete {family}")
        require(len({photos[i] for i in ids})==len(ids), f"Repeated skin artwork for {family}")
    for key in set(photos.values()):
        image=f"assets/flutter_assets/assets/inventory/{key}.webp"
        source=folder.parents[4]/"flutter_chrome"/"assets"/"inventory"/(key+".webp")
        require(apk.read(image)==source.read_bytes(),f"Stale inventory photo {key}")
    require(not any("ship_placeholder" in entry for entry in apk.namelist()),"Retired placeholder present")
    for logo in folder.glob("*.png"):
        require(apk.getinfo("assets/armory/" + logo.name).file_size > 0, logo.name)
    print(f"Verified {len(items)} armory entries, {len(renders)} distinct renders")


def verify_field_guide(apk):
    tables = {}
    for key in ("market", "prices", "purchases", "mining", "recipes", "retail"):
        name = "data/field/" + key + ".json"
        raw = apk.read("assets/" + name)
        require(raw == (ASSETS / name).read_bytes(), f"Stale field guide data: {key}")
        tables[key] = json.loads(raw)
    metadata, rates, shops, mining, plans = (
        tables[key] for key in ("market", "prices", "purchases", "mining", "recipes")
    )
    base = json.loads(apk.read("assets/data/blueprints_live.json"))
    for filename in ("reference_build.txt", "reference_search.tsv", "wiki_directory.json", "missions_live.json"):
        raw = apk.read("assets/data/" + filename)
        require(raw == (ASSETS / "data" / filename).read_bytes(), f"Stale reference: {filename}")
    build = apk.read("assets/data/reference_build.txt").decode("ascii").strip()
    index = apk.read("assets/data/reference_search.tsv").decode("utf8").split("\n")
    require(index[0] == "refuge-1\t" + build and index[-1] == "", "Search lookup version")
    keys = [row.split("\t")[1] for row in index[1:-1] if row.count("\t") == 12]
    require(len(set(keys)) == len(keys) == len(index) - 2 and len(keys) > 7000, "Duplicate or incomplete search entries")
    wiki = json.loads(apk.read("assets/data/wiki_directory.json"))
    require(len(wiki) == 8 and all(
        rows and all(row.get("version", "").lower() == build.lower() for row in rows)
        for rows in wiki.values()
    ), "Mixed Wiki releases")
    vehicle_ids = {row["uuid"] for row in wiki["vehicles"]}
    require(set(metadata["vehicles"].values()) <= vehicle_ids, "Vehicle without matching Wiki ID")
    contracts = json.loads(apk.read("assets/data/missions_live.json"))["game"]
    require(contracts["version"].lower() == build.lower(), "Mission build differs from search")
    require({"missions/" + c["id"] for c in contracts["contracts"]} ==
            {k for k in keys if k.startswith("missions/")}, "Stale mission lookup")
    require({"blueprints/" + str(b["id"]) for b in base["rows"]} ==
            {k for k in keys if k.startswith("blueprints/")}, "Stale recipe lookup")
    loot = apk.read("assets/data/acquisition.json")
    require(loot == (ASSETS / "data/acquisition.json").read_bytes(), "Stale acquisition data")
    payload = json.loads(loot)
    require(payload["version"].startswith(base["version"]+"-LIVE."), "Wrong loot release")
    places = payload["locationSets"]
    require(places and all(0 <= row["locationSet"] < len(places) for row in payload["items"].values()
                           if "locationSet" in row), "Invalid container references")
    print(f"Verified {len(keys)} public search records and {sum(map(len,wiki.values()))} Wiki records")
    require(base["version"] == metadata["version"] == rates["version"] == shops["version"],
            "Field guide LIVE releases disagree")
    require(plans["version"] == mining["version"] and
            mining["version"].lower().startswith(base["version"] + "-live."), "Wrong mining release")
    require(metadata["start"] == rates["start"] == shops["start"], "Market launch times disagree")
    require({b["recordGuid"].lower() for b in base["rows"]} == set(plans["index"]), "Missing local recipe")
    for item, index in plans["index"].values():
        require(item and 0 <= index < len(plans["slots"]), "Invalid blueprint product")
    for i,template in enumerate(plans["slots"]):
        slots = json.loads(template)
        require(slots and all(row["options"] for row in slots), "Empty material list")
        required = sorted({entry["materialName"] for slot in slots for entry in slot["options"]})
        require(required == plans["materials"][i], "Material index no longer matches recipe")
    counter = {}
    for _, i in plans["index"].values():
        for key in plans["materials"][i]:
            counter[key] = counter.get(key,0) + 1
    require(counter == mining["recipeCounts"], "Incorrect linked blueprint counts")
    def on_release(ident, port, stamp):
        return stamp >= metadata["start"] or port in metadata["imports"].get(str(stamp), {}).get(str(ident), [])
    for quote in rates["data"]:
        require(str(quote["id_commodity"]) in metadata["items"] and
                str(quote["id_terminal"]) in metadata["stations"] and
                on_release(quote["id_commodity"],quote["id_terminal"],quote["date_modified"]), "Incorrect commodity or station")
    require(metadata["mapping"] == rates["mapping"] == shops["mapping"], "Price mapping is stale")
    require(len(set(metadata["vehicles"].values())) == len(metadata["vehicles"]), "Duplicate models")
    require(tables["retail"]["version"] == metadata["version"] and
            set(tables["retail"]["items"]) == {o[0] for o in shops["data"] if o[1]=="item"}, "Missing priced items")
    require(len({tuple(o[:3]) for o in shops["data"]}) == len(shops["data"]), "Duplicate retail price")
    for identity, kind, port, price, date in shops["data"]:
        require(identity and kind in ("rent", "buy", "item") and str(port) in metadata["stations"] and
                price > 0 and (kind != "item" or on_release(identity,port,date)), "Invalid retail quote")
        require(metadata["stations"][str(port)]["hubName"], "Missing shopping destination")
    inventory = set(apk.namelist())
    for row in tables["retail"]["items"].values():
        if len(row) > 5:
            require(f"assets/flutter_assets/assets/inventory/{row[5]}.webp" in inventory, "Missing equipment finish")
    item_ids = [v[4] for v in tables["retail"]["items"].values()]
    require(len(item_ids) == len(set(item_ids)), "Duplicate retail ID")
    require(len(plans["index"]) > 1700 and len(mining["ores"]) >= 38 and
            len(rates["data"]) > 2000 and len(shops["data"]) > 9000, "Incomplete offline data")
    print(f"Verified {len(plans['index'])} recipes, {len(rates['data'])} commodity prices "
          f"and {len(shops['data'])} retail quotes in the APK")


def verify_previews(apk, scenes):
    prefix = "assets/flight_previews/"
    files = list((ASSETS / "flight_previews").glob("*.hull"))
    packaged = {name for name in apk.namelist() if name.startswith(prefix)}
    require(packaged == {prefix + f.name for f in files}, "Unexpected or missing first views")
    seen = set()
    for path in files:
        code = path.stem.split("-")[0]
        expected = scenes[code]["sha256"]
        require(path.name == f"{code}-{expected[:16]}.hull" and code not in seen, path)
        seen.add(code)
        stream = apk.read(prefix + path.name)
        require(stream == path.read_bytes(), f"Stale first view for {code}")
        data = gzip.decompress(stream)
        tag, n, faces, a, b, c, glass = struct.unpack_from("<4sI5I", data)
        offset = 28 + n * 16
        require(tag == b"RFU3" and a == b == c == 0 and 3 <= n <= 200000, path)
        require(faces > 0 and faces % 3 == glass % 3 == 0, path)
        require(len(data) == offset + 4 * (faces + glass), path)
        index = 0
        for delta, in struct.iter_unpack("<i", memoryview(data)[offset:]):
            index += delta
            require(0 <= index < n, path)
        with ZipFile(ASSETS.parents[3] / f"model_data/flight/{code}.flight") as z:
            raw = gzip.decompress(z.read(f"{code}.hull"))
        count = struct.unpack_from("<I", raw, 4)[0]
        vertices = {raw[i:i+16] for i in range(28, 28 + 16 * count, 16)}
        require(all(data[i:i+16] in vertices for i in range(28, offset, 16)), path)
        del vertices
    print(f"Verified {len(files)} first views against the full meshes")


def verify_ships(apk):
    from ship_frames import check as check_frames
    frames = apk.read("assets/data/ship_frames.json")
    require(frames == (ASSETS / "data/ship_frames.json").read_bytes(), "Stale ship measurements")
    check_frames(json.loads(frames))
    verify_field_guide(apk)
    verify_armory(apk)
    flight_data = {}
    for name in ("defense_turrets", "thrust_axes", "flight_scenes"):
        data = apk.read(f"assets/data/{name}.json")
        require(data == (ASSETS / f"data/{name}.json").read_bytes(), name)
        flight_data[name] = json.loads(data)
    verify_previews(apk, flight_data["flight_scenes"]["scenes"])
    require(apk.read("assets/data/stock_fittings.zip") == (ASSETS / "data/stock_fittings.zip").read_bytes(),
            "Stale loadout archive")
    with ZipFile(ASSETS / "data/stock_fittings.zip") as stock:
        index = json.loads(stock.read("index.json"))
        build = index["dataVersion"]
        catalog = json.loads(stock.read("catalog.json"))["catalogSource"]
        require(catalog["branch"] == "LIVE" and catalog["dataVersion"] == build, "Stale Erkul manifest")
        require(sum(g["count"] for g in catalog["groups"]) == len(index["ships"]), "Missing Erkul ships")
        for v in index["ships"]:
            ship = json.loads(stock.read("v/" + v["className"] + ".json"))
            require(ship["ref"] == v["ref"] and ship["className"] == v["className"], "Swapped ship record")
    require(apk.read("assets/lighting/studio.bin") == (ASSETS/"lighting/studio.bin").read_bytes(), "Stale studio probe")
    require(not any(n.endswith(".flight") for n in apk.namelist()), "On-demand models included in APK")
    count = verify_flight_catalog(flight_data["flight_scenes"])
    print(f"Verified {count} pinned downloads and {len(index['ships'])} local loadouts")
    require(all(t["version"] == build for t in flight_data.values()), "Inconsistent ship data build")
    require(len(flight_data["defense_turrets"]["rows"]) >= 10, "Defense guns incomplete")
    require(len(flight_data["thrust_axes"]["ships"]) >= 100, "Thrust axes incomplete")
    # Android packages .uvmesh.gz as unwrapped streams without .gz.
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
    needed = {"paint/crop.json", "hercules_normals.webp", "hercules_paint.webp", "hercules_finish.webp"}
    variants = {"162": "C2 Hercules", "163": "M2 Hercules", "164": "A2 Hercules"}
    flight = {"35", "174", "222", "244", "265", "301", "302", "305"}
    layered = {"244", "301"}
    geometry = {}
    for model in models:
        code = str(model["id"])
        require(code not in geometry, f"Duplicate model {code}")
        if code in variants:
            require(model["name"] == variants[code], f"Wrong Hercules ID {code}")
            name = f"{code}.uvmesh"
            needed.add(name)
        elif code in layered:
            for part in ("seams", "marks", "logo"):
                tex = f"flight/{code}-{part}.webp"
                require(tex in sources and apk.read("assets/ships/"+tex)[8:12] == b"WEBP", tex)
                needed.add(tex)
        elif code not in flight:
            name = manifest.get(code, {}).get("file",model["url"])
            require(name and model["url"].endswith(".ctm"),f"Missing model {code}")
            for angle in ("top","side"):
                layer=f"paint/{code}-{angle}.webp"
                require(layer in sources and sources[layer].stat().st_size>100, f"Missing paint {layer}")
                needed.add(layer)
            paint = f"underside/{code}.webp"
            if paint in sources:
                needed.add(paint)
        if code in flight:
            for angle in ("oblique","top","side","front","back"):
                asset = f"assets/flight_views/{code}-{angle}.webp"
                reference = ASSETS.parents[3] / "flutter_chrome" / asset
                require(reference.is_file() and apk.read("assets/flutter_assets/"+asset) == reference.read_bytes(), asset)
                if angle in {"top", "side"}:
                    require(f"paint/{code}-{angle}.webp" not in sources, f"Duplicate view for {code}")
            name = f"flight/{code}.hull"
            if code not in layered:
                remote = flight_data["flight_scenes"]["scenes"].get(code)
                require(remote and remote.get("bytes") and name not in sources, f"Missing on-demand scene for {code}")
                geometry[code] = f"{code}.flight"
                continue
            needed.add(name)
            raw = gzip.decompress(apk.read("assets/ships/"+name))
            magic, vertices, *ranges = struct.unpack_from("<4sI5I", raw)
            require(magic == b"RFU3" and all(n > 0 and n % 3 == 0 for n in ranges), name)
            count = sum(ranges)
            offset = 28 + vertices * 16
            require(3 <= vertices <= 1580000 and 3 <= count <= 5100000 and count%3==0, name)
            require(len(raw) == offset + count*4, name)
            idx = 0
            for (delta,) in struct.iter_unpack("<i", memoryview(raw)[offset:]):
                idx += delta
                require(0 <= idx < vertices, name)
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
            from starlifter_mesh import restore, header
            mesh = apk.read("assets/ships/" + name)
            if name != "164.uvmesh":
                mesh = restore(mesh,apk.read("assets/ships/164.uvmesh"))
            header(mesh)
            hashes.add(hashlib.sha256(mesh).hexdigest())
    require(len(hashes) == len(variants), "Hercules variants must have distinct models")
    print(f"Verified {len(models)} ship IDs, {len(set(geometry.values()))} meshes and {len(sources)} runtime files")


if __name__ == "__main__":
    if sys.argv[1] == "--index":
        (ASSETS / "data/ship_models.json").write_text(json.dumps(projection(),sort_keys=True,separators=(",",":")),encoding="utf8")
    else:
        with ZipFile(sys.argv[1]) as archive:
            verify_ships(archive)
