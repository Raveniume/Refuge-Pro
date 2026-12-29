"""Project fixed defense guns for intact armor comparisons from a matching LIVE build.

Extract the three paths in SOURCES using StarBreaker dcb extract --format json.
Database entries point to physical gun classes. Follow those links to projectile
damage rather than looking up a similarly named, player-equippable ship weapon.
"""

import argparse
import json
import zipfile
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "app/src/main/assets/data"
SOURCES = (
    "entities/scitem/weapons/turret_unmanned",
    "entities/scitem/ships/weapons",
    "ammoparams/vehicle",
)

# One representative for each distinct in-game tower and gun pairing. Equal
# faction variants share an entry. Continuous beams and missiles do not have
# a comparable direct per-projectile impact here.
TOWERS = [
    (
        "AAT-34",
        "automated_apar_aa_ground_destructable_pu",
        "klwe_laserrepeater_s2",
        "CF-227",
        "CF-227",
    ),
    (
        "AAT-34",
        "unmanned_kbar_aa_ground_pu_hos",
        "hrst_laserrepeater_s4_turret",
        "磨损-4",
        "Attrition-4",
    ),
    (
        "PTS-4R",
        "automated_kbar_aa_ground_destructible_pu_securitynetwork",
        "hrst_laserrepeater_s4_turret",
        "磨损-4",
        "Attrition-4",
    ),
    (
        "PTS-4R",
        "automated_kbar_aa_ground_destructible_pu_hos_outpost",
        "apar_ballisticgatling_s4",
        "亡魂",
        "Revenant",
    ),
    (
        "AOD-LX",
        "unmanned_behr_s10_ground_destructible_securitynetwork",
        "behr_laserrepeater_s10_securitynetwork",
        "S10 激光",
        "S10 laser",
    ),
    (
        "AOD-LX",
        "unmanned_behr_s10_ground_destructible_securitynetwork_weak",
        "behr_laserrepeater_s10_securitynetwork_weak",
        "S10 低威力型",
        "S10 low power",
    ),
    (
        "FOS-M1",
        "automated_energy_balancingsize1_pu_securitynetwork",
        "hrst_laserrepeater_s1_turret",
        "磨损-1",
        "Attrition-1",
    ),
    (
        "FOS-M3",
        "automated_energy_balancingsize3_pu_securitynetwork",
        "hrst_laserrepeater_s3_turret",
        "磨损-3",
        "Attrition-3",
    ),
    (
        "FOS-M6",
        "automated_energy_balancingsize6_pu_securitynetwork",
        "amrs_lasercannon_s6_turret",
        "激光加农炮",
        "Laser cannon",
    ),
    (
        "FOS-M8",
        "automated_energy_balancingsize8_pu_securitynetwork",
        "amrs_lasercannon_s8_turret",
        "激光加农炮",
        "Laser cannon",
    ),
]


def location(source):
    # The "ground" flag describes a mount, not its deployment. S4 and S10
    # mounts also occur on stations. Keep these labels scoped to this build.
    if source.startswith("turret_automated_energy_balancingsize"):
        return "nyx1"
    if source.endswith("_hos_outpost"):
        return "outpost"
    if source.endswith("securitynetwork"):
        return "station"
    return "ground"


def verify_sites(extract, world, rows):
    """Check object container -> invisible port -> DataCore weapon mount."""
    ports = extract / "libs/foundry/records/entities/scitem/spawers"
    containers = {
        f.relative_to(world).as_posix().lower(): f for f in world.rglob("*.socpak")
    }

    def content(path, extension):
        with zipfile.ZipFile(containers[path + ".socpak"]) as archive:
            name = next(
                n
                for n in archive.namelist()
                if n.lower() == path.split("/")[-1] + extension
            )
            return archive.read(name).lower()

    nyx = content("pu/system/nyx/nyx1", ".xml")
    deployments = {
        "station_s4": (
            "pu/loc/mod/nyx/station/ser/reststop_ext/rs_ext_nyx-castra_jp1",
            "s4_turret_advocacy",
        ),
        "station_s10": (
            "pu/loc/mod/nyx/station/ser/reststop_ext/rs_ext_glaciem_01",
            "s10_turret_securitynetwork_respawnontimer",
        ),
        "outpost": (
            "pu/loc/mod/outpost/col/module/standalone/element/turret/sa_elem_trrt_a",
            "turretspawner_kbar_aa_ground_destructible_pu_hos_outpost",
        ),
    }
    for row in rows:
        target = row["source"]
        where = row["site"]
        if where == "ground":
            assert "_ground_" in target
            continue
        if where == "nyx1":
            tile = {"FOS-M1": 1, "FOS-M3": 3, "FOS-M6": 6, "FOS-M8": 9}[row["model"]]
            path = f"pu/starchitect/tile/ht_a/turret/tile_ht_a_turret_020m_{tile:03d}"
            assert (path + ".socpak").encode() in nyx
            key = target
        else:
            if where == "station":
                where += "_s10" if "s10" in target else "_s4"
            path, key = deployments[where]
        port = "invisibleitemport_" + key
        assert port.encode() + bytes(1) in content(path, ".soc"), path
        spawner = (ports / (port + ".json")).read_text("utf8").lower()
        assert target in spawner, target


def component(record, kind):
    return next(row for row in record["Components"] if row["_Type_"] == kind)


def values(node, key):
    if isinstance(node, list):
        for part in node:
            yield from values(part, key)
    elif isinstance(node, dict):
        for k, v in node.items():
            if k == key:
                yield v
            else:
                yield from values(v, key)


def projectile(table, model, tower, gun, zh, en):
    source = "turret_" + tower
    host = table[source]
    entries = component(host, "SEntityComponentDefaultLoadoutParams")["loadout"][
        "entries"
    ]
    guns = Counter(
        (
            Path(entry.get("entityClassReference") or "").stem
            or entry["entityClassName"]
        ).lower()
        for entry in entries
        if "weapon" in entry["itemPortName"].lower()
    )
    assert guns[gun] >= 1, (source, guns)
    part = table[gun]
    ref = component(part, "SAmmoContainerComponentParams")["ammoParamsRecord"]
    ammo = Path(ref).stem.lower()
    stats = table[ammo]["projectileParams"]["damage"]
    channels = [key for key in ("Physical", "Energy") if stats["Damage" + key] > 0]
    assert len(channels) == 1, ammo
    channel = channels[0]
    action = component(part, "SCItemWeaponComponentParams")["fireActions"][0]
    (multiplier,) = set(values(action, "damageMultiplier"))
    assert set(values(action, "pelletCount")) == {1}, source
    hit = stats["Damage" + channel] * multiplier
    assert 0 < hit < 1_000_000
    return {
        "source": source,
        "model": model,
        "weapon": gun,
        "ammo": ammo,
        "ground": "_ground" in source,
        "site": location(source),
        "barrels": guns[gun],
        "zh": zh,
        "en": en,
        "channel": channel.lower(),
        "hit": hit,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("extract", type=Path)
    parser.add_argument("manifest", type=Path)
    parser.add_argument(
        "--world",
        type=Path,
        help="Verify with extracted Data/ObjectContainers and scitem/spawers",
    )
    parser.add_argument("--out", type=Path, default=ROOT / "defense_turrets.json")
    args = parser.parse_args()
    build = json.loads(args.manifest.read_bytes())["Data"]
    with zipfile.ZipFile(ROOT / "stock_fittings.zip") as archive:
        version = json.loads(archive.read("index.json"))["dataVersion"]
        weapons = {w["className"]: w for w in json.loads(archive.read("weapons.json"))}
    assert version.endswith("-LIVE." + str(build["RequestedP4ChangeNum"]))
    table = {}
    for folder in SOURCES:
        for path in (args.extract / "libs/foundry/records" / folder).glob("*.json"):
            table[path.stem.lower()] = json.loads(path.read_bytes())["_RecordValue_"]
    rows = [projectile(table, *entry) for entry in TOWERS]
    if args.world:
        verify_sites(args.extract, args.world, rows)
    for row in rows:
        if row["weapon"] in weapons:
            # Dedicated defense rounds stay independent. Identical weapons
            # also fitted on ships must agree with the Erkul shot damage.
            gun = weapons[row["weapon"]]["weapon"]
            assert gun["ammo"]["damage"][row["channel"]] == row["hit"]
    assert len({row["source"] for row in rows}) == len(rows)
    args.out.write_text(
        json.dumps(
            {"version": version, "rows": rows},
            ensure_ascii=False,
            separators=(",", ":"),
        )
        + "\n",
        encoding="utf8",
    )
    print(version, len(rows), "defense loadouts")


if __name__ == "__main__":
    main()
