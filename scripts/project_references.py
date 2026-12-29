"""Build compact offline reference tables from public API pages (see docs/ASSET_SOURCES.md)."""

from pathlib import Path
import json
import re
import sys

root = Path(__file__).resolve().parents[1]
assets = root / "app/src/main/assets/data"
cache = Path(sys.argv[1])


def read(name):
    return json.loads((cache / (name + ".json")).read_bytes())


def write(name, data):
    payload = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
    (assets / (name + ".json")).write_text(payload, encoding="utf8")
    print(name, len(payload))


def retain(row, keys):
    return {k: row[k] for k in keys if k in row and row[k] is not None}


source, lang = read("missions"), read("language")
mission_only = "--missions-only" in sys.argv
bps = (
    json.loads((assets / "blueprints_live.json").read_bytes())
    if mission_only
    else read("blueprints")
)
version = source["version"]
assert (
    version.lower() == lang["version"].lower()
    and version.lower().split("-live.")[0] == bps["version"]
)
reader = root / "app/src/main/java/com/refuge/next/data/MissionSnapshotReader.kt"
keys = re.findall(
    '"([A-Za-z]+)"',
    reader.read_text(encoding="utf8").split("contractFields = setOf(")[1].split(")")[0],
)
rows = [retain(row, keys) for row in source["contracts"]]
assert len(rows) > 1000 and len(bps["rows"]) > 1000
game = retain(
    source, ["version", "blueprintPools", "locationPools", "resourcePools", "shipPools"]
)
game["contracts"] = rows
texts = set(re.findall(r'"@?([^" ]+)"', json.dumps(game)))
translations = {k: v for k, v in lang["keys"].items() if k in texts}


# Intern repeated public data. Every restored row must be identical to its
# projection, including order, missing values, translated markers and spaces.
def compact(contracts, language):
    fields = (
        "minStanding",
        "maxStanding",
        "prerequisites",
        "locations",
        "destinations",
    )
    pool = {key: [] for key in fields}
    codes = {key: {} for key in fields}
    result = []
    for contract in contracts:
        row = dict(contract)
        for field in fields:
            if field not in row:
                continue
            value = row[field]
            assert isinstance(value, (dict, list))
            encoded = json.dumps(value, ensure_ascii=False, separators=(",", ":"))
            if encoded not in codes[field]:
                codes[field][encoded] = len(pool[field])
                pool[field].append(value)
            row[field] = codes[field][encoded]
        desc = (
            row.get("descriptionLocKey") or row.get("descriptionKey") or ""
        ).removeprefix("@")
        if (
            desc
            and "description" in row
            and row["description"] == language.get(desc, {}).get("en")
        ):
            row["description"] = True
        restored = dict(row)
        if restored.get("description") is True:
            restored["description"] = language[desc]["en"]
        for field in fields:
            if field in restored:
                restored[field] = pool[field][restored[field]]
        assert restored == contract
        result.append(row)
    return result, pool


game["contracts"], game["_shared"] = compact(rows, translations)
write(
    "missions_live",
    {"game": game, "language": {"version": lang["version"], "keys": translations}},
)
(assets / "reference_build.txt").write_text(version, encoding="ascii")
if mission_only:
    sys.exit(0)
fields = "id recordGuid internalName blueprintName blueprintNameCn categoryName isReward rewardMissionCount craftTimeSeconds thumbnailUrl thumbnailUrlHd".split()
write(
    "blueprints_live",
    {"version": bps["version"], "rows": [retain(row, fields) for row in bps["rows"]]},
)
# Wiki pagination, version and projection checks live in project_wiki.py.
