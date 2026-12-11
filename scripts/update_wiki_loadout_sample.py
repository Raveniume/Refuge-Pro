"""Build the offline fitting sample from one released Star Citizen Wiki game build."""
import concurrent.futures
import json
from pathlib import Path
import requests

API = "https://api.star-citizen.wiki/api"
OUT = Path(__file__).resolve().parents[1] / "app/src/main/assets/data/wiki_loadouts.json"
SHIPS = ["AEGS_Avenger_Stalker", "AEGS_Gladius", "ANVL_Arrow"]
TYPES = {"Shield", "PowerPlant", "Cooler", "WeaponGun", "QuantumDrive"}
FIELDS = {
    "uuid", "name", "class_name", "version", "type", "sub_type", "port_tags",
    "mass", "mass_total", "cargo_capacity", "shield_hp", "is_spaceship",
}


def fetch(path):
    response = requests.get(f"{API}/{path}", timeout=25)
    response.raise_for_status()
    return response.json()["data"]


def project(row):
    item = {k: row[k] for k in sorted(FIELDS) if row.get(k) is not None}
    if isinstance(row.get("size"), int):
        item["size"] = row["size"]
    if row.get("manufacturer"):
        item["manufacturer"] = {"name": row["manufacturer"]["name"]}
    metrics = {
        "shield": ("hp", "regeneration", "max_health", "regen_rate"),
        "speed": ("scm", "max"), "weaponry": ("pilot_dps", "pilot_sustained_dps"),
        "power": ("generation_segments", "used_segments_shields"),
        "cooling": ("generation_segments", "used_segments_shields"),
        "quantum": ("quantum_speed",),
        "power_plant": ("power_segment_generation",),
        "cooler": ("coolant_segment_generation",),
    }
    for group, keys in metrics.items():
        values = row.get(group) or {}
        projected = {k: values[k] for k in keys if values.get(k) is not None}
        if projected:
            item[group] = projected
    for group, field, keys in [
        ("vehicle_weapon", "damage", ("burst", "sustained_60s")),
        ("resource_network", "generation", ("coolant", "power")),
        ("quantum_drive", "standard_jump", ("drive_speed",)),
    ]:
        values = (row.get(group) or {}).get(field) or {}
        projected = {k: values[k] for k in keys if values.get(k) is not None}
        if projected:
            item[group] = {field: projected}
    return item


def ports(nodes, part_ids, parent=""):
    result = []
    for index, port in enumerate(nodes):
        path = f"{index}:{port['name']}"
        if parent:
            path = f"{parent}/{path}"
        children = port.get("ports") or []
        has_children = any(child.get("equipped_item_uuid") or child.get("editable") for child in children)
        types = {t["type"] for t in port.get("compatible_types") or []}
        if port["editable"] and not has_children and types & TYPES:
            result.append({key: port[key] for key in [
                "name", "position", "type", "sizes", "editable", "equipped_item_uuid",
                "compatible_types", "required_tags",
            ] if port.get(key) is not None} | {"snapshot_id": path})
            if port.get("equipped_item_uuid"):
                part_ids.add(port["equipped_item_uuid"])
        result.extend(ports(children, part_ids, path))
    return result


def main():
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        raw = list(pool.map(fetch, [f"vehicles/{s}" for s in SHIPS]))
        part_ids = set()
        ships = [project(ship) | {"ports": ports(ship["ports"], part_ids)} for ship in raw]
        parts = list(pool.map(fetch, [f"vehicle-items/{i}" for i in sorted(part_ids)]))
    assert len({row["version"] for row in raw + parts}) == 1
    assert all(ship["ports"] for ship in ships)
    data = {"source": API, "vehicles": ships, "items": [project(p) for p in parts]}
    OUT.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(raw[0]["version"], len(ships), len(parts), OUT.stat().st_size)


if __name__ == "__main__":
    main()
