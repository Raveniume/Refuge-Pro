"""Import verified Star Citizen Wiki pages without shipping the expanded API payloads.

python scripts/project_wiki.py qa/current/wiki --fetch
python scripts/project_wiki.py qa/current/wiki

Always run the second command against the same downloaded pages when checking
reproducibility. Do not mix builds or silently drop a truncated last page.
"""

import argparse
import json
import time
from pathlib import Path

DATA = Path(__file__).resolve().parents[1] / "app/src/main/assets/data"
GROUPS = (
    "vehicles",
    "vehicle-weapons",
    "weapons",
    "weapon-attachments",
    "Shield",
    "Cooler",
    "PowerPlant",
    "QuantumDrive",
)
# In build 13486822 both 40 and 80 element pages include the Banu repeater,
# including GET by UUID, although the server counts one fewer in meta.total.
EXTRA = (
    "5.0.0-LIVE.13486822",
    "vehicle-weapons",
    177,
    "dfe5aeb2-3b56-422b-ba88-f165e827facd",
)


def fetch(group, page, path):
    import requests

    params = {"page[number]": page, "page[size]": 80}
    resource = group
    if group[0].isupper():
        resource = "vehicle-items"
        params["filter[type]"] = group
    r = requests.get(
        f"https://api.star-citizen.wiki/api/{resource}",
        params=params,
        headers={"Accept": "application/json", "User-Agent": "RefugeNext/1.0"},
        timeout=(12, 60),
    )
    r.raise_for_status()
    doc = r.json()
    if not doc.get("data"):
        raise ValueError(f"Empty {group} page {page}")
    path.write_bytes(r.content)
    time.sleep(0.9)


def group_rows(group, version, folder, download):
    rows = []
    page, end, total = 1, 1, None
    while page <= end:
        file = folder / f"{group}-{page}.json"
        if download:
            fetch(group, page, file)
        doc = json.loads(file.read_bytes())
        meta = doc["meta"]
        if total is None:
            total, end = meta["total"], meta["last_page"]
        if (meta["current_page"], meta["total"], meta["last_page"]) != (
            page,
            total,
            end,
        ) or not 1 <= end <= 100:
            raise ValueError(f"{group}: inconsistent pagination")
        if not doc["data"] or (page < end and len(doc["data"]) != meta["per_page"]):
            raise ValueError(f"{group}: incomplete page")
        rows.extend(doc["data"])
        page += 1
    by_id = {v["uuid"]: v for v in rows}
    if len(rows) != len(by_id) or not all(
        v["version"].casefold() == version.casefold() and v.get("name") for v in rows
    ):
        raise ValueError(f"{group}: duplicate or mixed release")
    if len(rows) != total and not (
        (rows[0]["version"], group, total) == EXTRA[:3]
        and len(rows) == total + 1
        and by_id.get(EXTRA[3], {}).get("class_name") == "BANU_EnergyRepeater_S2"
    ):
        raise ValueError(f"{group}: {len(rows)} of {total}")
    return rows


# Keep the fields consumed by terminalDetails, TerminalWikiParser, identity
# matching and product links. Unused recursive attachment meshes, tuning arrays
# and duplicated damage modes are expensive to materialize on the first tap.
FIELDS = {
    "manufacturer": "name code",
    "dimension": "width height length volume true_dimension",
    "speed": "scm max",
    "shield": "hp regeneration face_type max_health max_shield_health regen_rate regen_time regen_delay reserve_pool absorption",
    "cooler": "cooling_rate coolant_segment_generation suppression_ir_factor suppression_heat_factor",
    "power_plant": "power_output power_segment_generation",
    "quantum_drive": "quantum_fuel_requirement disconnect_range_formatted fuel_consumption_scu_per_gm fuel_efficiency travel_time_10gm standard_jump",
    "personal_weapon": "class type magazine_size capacity effective_range range damage_per_shot pellets_per_shot rpm rof fire_mode damage spread ammunition",
    "vehicle_weapon": "type capacity range damage_per_shot rpm damage heat ammunition",
    "resource_network": "usage generation repair",
    "weaponry": "pilot_dps pilot_sustained_dps",
    "power": "generation_segments used_segments_shields",
    "cooling": "generation_segments used_segments_shields",
    "quantum": "quantum_speed",
    "durability": "health repairable salvageable",
    "emission": "ir em_min em_max em_decay",
    "ammunition": "speed lifetime max_penetration_thickness damage_drop_min_distance damage_drop_min_damage",
    "damage": "sustained_60s burst dps_total alpha_total max maximum",
    "damage_drop_min_distance": "physical",
    "damage_drop_min_damage": "physical",
    "heat": "per_shot overheat_max_shots cooling_per_second overheat_cooldown",
    "standard_jump": "drive_speed drive_speed_formatted stage_one_accel_rate_formatted stage_two_accel_rate_formatted spool_up_time cooldown_time",
    "travel_time_10gm": "formatted",
}
BASIC = (
    "uuid id name slug version class_name manufacturer_name game_name type sub_type classification_label "
    "type_label class grade size size_class role career mass mass_total cargo_capacity health shield_hp "
    "is_gravlev is_spaceship filter_attributes msrp warbond_price manufacturer dimension speed "
    "shield cooler power_plant quantum_drive personal_weapon vehicle_weapon resource_network "
    "weaponry power cooling quantum durability emission"
)


def keep(row, fields):
    result = {}
    for key in fields.split():
        value = row.get(key)
        if isinstance(value, dict) and key in FIELDS:
            value = keep(value, FIELDS[key])
        if value is not None and value != "" and value != [] and value != {}:
            result[key] = value
    return result


def project(row):
    item = keep(row, BASIC)
    images = row.get("images")
    if images:
        item["images"] = images[:2] if isinstance(images, list) else images
    shops = [
        keep(shop, "price_buy terminal_name game_version date_updated starmap_location")
        for shop in (row.get("uex_prices") or {}).get("purchase") or ()
        if (shop.get("game_version") or "").lower() == row["version"].lower()
    ]
    if shops:
        item["uex_prices"] = {"purchase": shops}
    return item


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--fetch", action="store_true")
    parser.add_argument("--dest", type=Path, default=DATA / "wiki_directory.json")
    args = parser.parse_args()
    args.folder.mkdir(parents=True, exist_ok=True)
    version = (DATA / "reference_build.txt").read_text().strip()
    result = {}
    for group in GROUPS:
        records = group_rows(group, version, args.folder, args.fetch)
        result[group] = [project(r) for r in records]
        print(group, version, len(records))
    # Each line is a complete array. Keep this valid JSON for desktop tooling,
    # and let Android skip all nested values in unrequested categories.
    body = (
        "{\n"
        + ",\n".join(
            json.dumps(k)
            + ":"
            + json.dumps(v, separators=(",", ":"), ensure_ascii=False, allow_nan=False)
            for k, v in result.items()
        )
        + "\n}\n"
    )
    args.dest.write_bytes(body.encode("utf8"))


if __name__ == "__main__":
    main()
