"""Rebuild the compact, offline LIVE field guide. No player account or RSI cookie.
python scripts/project_field_guide.py qa/current/field --fetch
"""

from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import re
import time
import unicodedata
import zipfile
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "app/src/main/assets/data"
UEX = "https://api.uexcorp.uk/2.0/"
SCMDB = "https://scmdb.net/data/"
ENDPOINTS = (
    "game_versions",
    "game_versions_all",
    "terminals",
    "categories",
    "commodities",
    "commodities_prices_all",
    "vehicles",
    "vehicles_purchases_prices",
    "vehicles_rentals_prices",
    "items_prices_all",
    "refineries_methods",
)


def read(file):
    return json.loads(file.read_bytes())


def fetch(folder):
    import requests

    def load(url, dest):
        r = requests.get(url, timeout=(12, 90))
        r.raise_for_status()
        dest.write_bytes(r.content)
        time.sleep(0.65)

    for name in ENDPOINTS:
        load(UEX + name, folder / (name + ".json"))
    fetch_price_releases(folder)
    load(SCMDB + "game-versions.json", folder / "versions.json")
    ver = next(
        r["version"]
        for r in read(folder / "versions.json")
        if "-live." in r["version"].lower()
    )
    assert re.fullmatch(r"[0-9.]+-live\.[0-9]+", ver, re.IGNORECASE)
    for name in ("mining_data", "crafting_blueprints", "mining_equipment"):
        load(SCMDB + name + "-" + ver + ".json", folder / (name + ".json"))
    load("https://loot-verse.com/", folder / "loot.html")
    for name in ("zh-CN.js", "game.zh-CN.js"):
        load("https://loot-verse.com/i18n/" + name, folder / name)


def fold(s):
    return re.sub("[^a-z0-9]", "", unicodedata.normalize("NFKD", s.lower()))


def uex(folder, name):
    d = read(folder / (name + ".json"))
    if d.get("status") != "ok" or not d["data"]:
        raise ValueError("No data for " + name)
    return d["data"]


def fetch_price_releases(folder, reuse=False):
    """Bulk UEX responses omit game_version. Match their record IDs to
    the public detailed endpoints, in documented batches of ten terminals.
    Only retain the public record keys and version, never reporter identities.
    """
    import requests

    with requests.Session() as http:
        for kind, entity in (("items", "id_item"), ("commodities", "id_commodity")):
            raw = uex(folder, kind + "_prices_all")
            terminals = sorted({int(row["id_terminal"]) for row in raw})
            result = []
            detailed = []
            for skip in range(0, len(terminals), 10):
                ids = ",".join(map(str, terminals[skip : skip + 10]))
                filename = folder / f"{kind}-releases-{skip}.json"
                if (
                    reuse
                    and filename.exists()
                    and read(filename).get("ids") == ids
                    and (kind == "items" or "quotes" in read(filename))
                ):
                    result.extend(read(filename)["rows"])
                    detailed.extend(read(filename).get("quotes", []))
                    continue
                url = UEX + kind + "_prices?id_terminal=" + ids
                for attempt in range(4):
                    try:
                        response = http.get(url, timeout=(12, 45))
                        response.raise_for_status()
                        doc = response.json()
                        if doc.get("status") != "ok":
                            raise ValueError(doc.get("status"))
                        break
                    except (requests.RequestException, ValueError):
                        if attempt == 3:
                            raise
                        time.sleep(3 * (attempt + 1))
                rows = [
                    [
                        v["id"],
                        v[entity],
                        v["id_terminal"],
                        v["game_version"],
                        v["date_modified"],
                    ]
                    for v in doc["data"]
                ]
                payload = {"ids": ids, "rows": rows}
                if kind == "commodities":
                    # These prices change while records are being retrieved.
                    # Take values and patch identity from the very same reply.
                    payload["quotes"] = [{k: v[k] for k in raw[0]} for v in doc["data"]]
                    detailed.extend(payload["quotes"])
                filename.write_text(json.dumps(payload), encoding="utf-8")
                result.extend(rows)
                if skip % 100 == 0:
                    print(kind, skip, len(terminals), len(result), flush=True)
                time.sleep(0.65)
            if detailed:
                (folder / "commodities-checked.json").write_text(
                    json.dumps(detailed), encoding="utf-8"
                )
            target = folder / f"{kind}-versions.json"
            target.write_text(json.dumps(result), encoding="utf-8")
            print(kind, len(result), "detailed records", flush=True)


def strings(folder):
    book = {}
    for name in ("zh-CN.js", "game.zh-CN.js"):
        raw = (
            (folder / name).read_text("utf8").split("I18N.add(", 1)[1].split(",", 1)[1]
        )
        book.update(json.JSONDecoder().raw_decode(raw.lstrip())[0])
    book.update(
        {
            "Acceleration Unit": "加速单元",
            "Amino Solution": "氨基酸溶液",
            "Anchor Pins": "固定销",
            "Aperture Iris": "光圈",
            "Armored Carapace": "装甲外壳",
            "Bus Bars": "汇流排",
            "Cabling": "线缆",
            "Canister": "罐体",
            "Casing Weave": "外壳编织层",
            "Charge Chamber": "充能室",
            "Conduit Channel": "导管",
            "Containment Matrix": "约束矩阵",
            "Distorter Unit": "畸变单元",
            "Field Array": "力场阵列",
            "Filament Coating": "丝材涂层",
            "Focus Zone Plate": "聚焦波带片",
            "Frequency Controller": "频率控制器",
            "Injector Nozzles": "喷嘴",
            "Internal Array": "内部阵列",
            "Magnetizer": "磁化器",
            "Material 1": "材料 1",
            "Ocular Enhancer": "视觉增强器",
            "Plating Barrier": "装甲屏障",
            "Protective Sheathing": "防护套",
            "Pump Impeller": "泵叶轮",
            "Reinforced Frame": "强化框架",
            "Segment Paneling": "分段面板",
            "Sheathing Coating": "护套涂层",
            "Signal Provessor": "信号处理器",
            "Stator Cores": "定子铁芯",
            "Suit Underlay": "内衬",
            "Tensive Fibre": "张力纤维",
            "Thermal Sink": "散热器",
            "Torque Junction": "扭矩接头",
            "Voltage Regulator": "稳压器",
            "Construction Rubble": "建筑碎料",
            "Construction Salvage": "建筑回收物",
            "Fireworks": "烟花",
            "Year of the Monkey Envelope": "猴年红包",
            "Year of the Rooster Envelope": "鸡年红包",
            "Year of the Dog Envelope": "狗年红包",
            "Year of the Pig Envelope": "猪年红包",
            "Anti-Hydrogen": "反氢",
            "Magnesium": "镁",
            "Coal": "煤",
            "Arsenic": "砷",
            "Krypton": "氪",
            "Xenon": "氙",
            "Crude Oil": "原油",
            "Phosphorus": "磷",
            "Selenium": "硒",
            "Tellurium": "碲",
            "Atacamite": "氯铜矿",
            "Construction Material Rubble": "建筑材料碎料",
            "Construction Material Pebbles": "建筑材料石子",
            "Construction Material Salvage": "建筑回收材料",
            "Pouchweed": "囊草",
            "Molina Mold Samples": "莫利纳霉菌样本",
            "Molina Ventilation Filters": "莫利纳通风滤芯",
            "Molina Mold Treatment": "莫利纳除霉剂",
            "CryoPod": "冷冻舱",
            "Redfin Energy Modulators": "Redfin 能量调制器",
            "Funt Cryptokey (Recalled)": "Funt 密钥（召回）",
            "Icepick Cryptokey (Recalled)": "Icepick 密钥（召回）",
            "Sunset Berries": "日落浆果",
            "Asteroid Cluster (Low Yield)": "小行星群（低产）",
            "Asteroid Cluster (Medium Yield)": "小行星群（中产）",
            "Breaker Stations Interior": "拆解站内部",
            "Breaker Stations Large Geode": "拆解站大型晶洞",
            "Hathor Caves": "哈索尔洞穴",
            "Lagrange (Occupied)": "拉格朗日点（已占用）",
            **{f"Lagrange {i}": f"拉格朗日点 {i}" for i in "ABCDEFG"},
            **{
                f"Pyro Belt ({t} {n})": f"派罗小行星带（{s}区 {n}）"
                for t, s in (("Cool", "冷"), ("Warm", "暖"))
                for n in (1, 2)
            },
            "Pyro Deep Space Asteroids": "派罗深空小行星",
            "Yela Asteroid Belt": "耶拉小行星带",
            "Astatine": "砹",
            "Audio-Visual Equipment": "影音设备",
            "Diamond": "钻石",
            "Fluorine": "氟",
            "Gasping Weevil Eggs": "喘息象鼻虫卵",
            "Hydrogen": "氢",
            "Inert Materials": "惰性材料",
            "Iodine": "碘",
            "Osoian Hides": "奥索兽皮",
            "Party Favors": "派对礼物",
            "Souvenirs": "纪念品",
            "Ammonia": "氨",
            "Quantum Fuel": "量子燃料",
            "LifeCure Medsticks": "LifeCure 医疗针",
            "Human Food Bars": "食品棒",
            "Hydrogen Fuel": "氢燃料",
            "Steel": "钢",
            "Cobalt": "钴",
            "Argon": "氩",
            "Bioplastic": "生物塑料",
            "Carbon-Silk": "碳丝",
            "Methane": "甲烷",
            "Diamond Laminate": "金刚石层压板",
            "Ship Ammunition": "舰载弹药",
            "HexaPolyMesh Coating": "六角复合网涂层",
            "Tritium": "氚",
            "Cargo": "货物",
            "Corundum": "刚玉",
            "Ship Decoy Countermeasures": "诱饵弹",
            "Ship Noise Countermeasures": "干扰弹",
            "Aluminium": "铝",
            "Hephaestanite": "火神石",
            "Quantainium": "量子矿物",
            "Ice": "冰",
            "Pressurized Ice": "加压冰",
            "Copper": "铜",
            "Tin": "锡",
            "Iron": "铁",
            "Silicon": "硅",
            "Aluminum": "铝",
            "Gold": "金",
            "Titanium": "钛",
            "Tungsten": "钨",
            "Nitrogen": "氮",
            "Agricium": "艾格瑞金属",
            "WiDoW": "黑寡妇",
            "MicroTech": "微科星",
            "ArcCorp": "弧光星",
            "Stanton": "斯坦顿",
            "Pyro": "派罗",
            "Nyx": "尼克斯",
            "Area 18": "18 区",
            "Area18": "18 区",
            "New Babbage": "新巴贝奇",
            "Lorville": "罗威尔",
            "Orison": "奥里森",
            "Levski": "列夫斯基",
            "Valakkar Fang (Apex)": "瓦拉卡尖牙（顶级）",
            "Yormandi Eye": "约曼迪之眼",
            "Frame": "机匣",
            "Cycler": "循环器",
            "Barrel": "枪管",
            "Barrels": "枪管",
            "Casing": "外壳",
            "Insulative Liner": "绝缘内衬",
            "Drive Motor": "驱动电机",
            "Lattice": "格架",
            "Emitter": "发射器",
            "Core": "核心",
            "Wiring": "布线",
            "Magazine": "弹匣",
            "Stabilizer": "稳定器",
            "Grip": "握把",
            "Stock": "枪托",
            "Radiator": "散热器",
            "Power Regulator": "功率调节器",
            "Substrate": "基材",
            "Panel Covering": "面板覆层",
            "Shot": "弹丸",
            "Precision Parts": "精密零件",
            "Plating": "镀层",
            "Support Structure": "支撑结构",
            "Filter": "过滤器",
            "Coolant": "冷却剂",
            "Lenses": "镜片",
            "Conduit": "导管",
            "Shell": "外壳",
            "Electronics": "电子元件",
            "Case": "外壳",
            "Main Valve": "主阀",
            "Transmitter": "发射器",
            "Integrity": "完整性",
            "Impact Force": "冲击力",
            "Recoil Handling": "后坐力控制",
            "Reload Speed": "装填速度",
            "Recoil Smoothness": "后坐平顺性",
            "Full Strength Dist.": "全功率距离",
            "Max. Volume": "最大容积",
            "Max. Distance": "最大距离",
            "Speed": "速度",
            "Coolant Rating": "冷却能力",
            "Fire Rate": "射速",
            "Radiation Dissipation": "辐射消散",
            "Min Temp": "最低温度",
            "Max Temp": "最高温度",
            "Quantum Speed": "量子速度",
            "Spread": "散布",
            "Damage Mitigation": "伤害减免",
            "Efficiency": "效率",
            "Radius": "半径",
            "Min. Assist Distance": "最小辅助距离",
            "Power Pips": "能源格",
            "Max. Shield Strength": "护盾容量",
            "Beam Force": "光束强度",
            "Quantum Fuel Burn": "量子燃耗",
            "Craft Speed": "制造速度",
            "Max. Assist Distance": "最大辅助距离",
            "Recoil Kick": "后坐冲击",
            "Dismantle Efficiency": "拆解效率",
            "Radiation Capacity": "辐射容量",
        }
    )

    # Prefer the names players see in the installed Chinese game dictionary.
    # Restrict exact matches to commodity names so "Mercury" cannot match
    # a cooler or a ship. Retain conventional search aliases separately.
    game = {
        fold(key[len("items_commodities_") :].split(",")[0]): value
        for key, value in read(DATA / "item_names.json").items()
        if key.lower().startswith("items_commodities_") and value and len(value) <= 26
    }
    for item in uex(folder, "commodities"):
        label = item["name"]
        local = game.get(fold(label))
        if local and re.search("[一-龥]", local):
            book[label] = local
    book.update(
        {
            "AcryliPlex Composite": game["acryliplex"],
            "CK13-GID Seed Blend": game["ck13gidseeds"],
            "Lastaphrene": game["lastaprene"],
            "Lunes": "月果",
        }
    )

    def translate(s):
        if not s:
            return ""
        raw = re.sub(r" \((Ore|Raw)\)$", "", s)
        if raw != s and s not in book:
            return translate(raw) + "原矿"
        if s.startswith("Ship Ammunition - Size "):
            return "舰载弹药 S" + s.split()[-1]
        v = book.get(s) or book.get("g\x04" + s)
        if not isinstance(v, str) or not re.search("[一-鿿]", v):
            return s
        v = v.replace(r"\n", "\n").splitlines()[0]
        return re.sub(re.escape(s) + r"$", "", v, flags=re.IGNORECASE).strip()

    return translate


def locations(folder, cn):
    stations = {}
    for v in uex(folder, "terminals"):
        if not all(
            v[k] for k in ("is_available", "is_available_live", "is_visible")
        ) or v.get("is_player_owned"):
            continue
        name = v["nickname"] or v["name"]
        layers = list(
            dict.fromkeys(
                filter(
                    None,
                    (
                        v.get(key)
                        for key in (
                            "planet_name",
                            "moon_name",
                            "city_name",
                            "space_station_name",
                            "outpost_name",
                        )
                    ),
                )
            )
        )
        area = [p for p in layers if fold(p) != fold(name)]
        # Terminals in one city can be visited without flying to a second
        # destination. Do not group every shop orbiting the same planet.
        place = next(
            (key for key in ("outpost", "city", "space_station") if v.get("id_" + key)),
            None,
        )
        hub = f"{place}/{v['id_' + place]}" if place else f"port/{v['id']}"
        hub_name = (v.get(place + "_name") if place else None) or name

        def place_label(label):
            translated = cn(label)
            code = re.match(r"^[A-Z]{3}-L[0-9]+", label)
            if code and code.group() not in translated:
                translated = (
                    code.group() + " " + re.sub(r"^.{1,6} L[0-9]+\s+", "", translated)
                )
            return translated

        stations[str(v["id"])] = {
            "hub": hub,
            "hubName": hub_name,
            "hubCn": place_label(hub_name),
            "name": name,
            "zh": cn(name),
            "full": v["name"],
            "system": v["star_system_name"] or "",
            "area": area,
            "areaCn": list(map(place_label, area)),
            "code": v.get("code") or "",
            "lift": bool(v.get("has_freight_elevator")),
            "box": v.get("max_container_size"),
            "auto": bool(v.get("is_auto_load")),
        }
    return stations


def vehicle_ids(folder, vehicles):
    # UEX has reused UUIDs for a few variants and changed the Constellation
    # records between builds. Resolve by one exact, playable model only.
    live = uex(folder, "game_versions")["live"]
    with zipfile.ZipFile(DATA / "stock_fittings.zip") as archive:
        current = json.loads(archive.read("index.json"))["ships"]
    active = {v["ref"].lower() for v in current}
    names = defaultdict(list)
    for v in vehicles:
        uid = v.get("uuid", "").lower()
        if (
            not uid
            or v["class_name"].lower().endswith("_display")
            or "wikelo" in v["name"].lower()
        ):
            continue
        for raw in (v["name"], v.get("game_name"), v["name"].removeprefix("MISC ")):
            if raw and uid not in names[fold(raw)]:
                names[fold(raw)].append(uid)
    aliases = {
        "600i Explorer": "600i",
        "85X": "85X Limited",
        "M50": "M50 Interceptor",
        "Dragonfly Black": "Dragonfly",
        "Caterpillar Pirate Edition": "Caterpillar Pirate",
        "Mustang Alpha Vindicator": "Mustang CitizenCon 2948 Edition",
        "Nova Tank": "Nova",
        "Scythe": "Vanduul Scythe",
    }
    candidates = {}
    for v in uex(folder, "vehicles"):
        name = aliases.get(v["name"], v["name"])
        matches = names.get(fold(name), [])
        if len(matches) > 1:
            matches = [key for key in matches if key in active]
        if len(matches) == 1:
            key = matches[0]
            # Power suits are not part of the ship fitting catalogue.
            if key == v.get("uuid") or key in active or name in ("ATLS", "ATLS GEO"):
                candidates[v["id"]] = key
    # A duplicated source record can only contribute when it is the one
    # quoted for this LIVE build. Do not pool data on ambiguous products.
    quoted = {
        row["id_vehicle"]
        for key in ("purchases", "rentals")
        for row in uex(folder, f"vehicles_{key}_prices")
        if row["game_version"] == live
    }
    reverse = defaultdict(list)
    for uex_id, uuid in candidates.items():
        reverse[uuid].append(uex_id)
    result = {}
    for key, ids in reverse.items():
        chosen = ids if len(ids) == 1 else [i for i in ids if i in quoted]
        if len(chosen) == 1:
            result[chosen[0]] = key
    missing = quoted - result.keys()
    if missing:
        print(
            "Unmatched vehicles:",
            [
                (v["id"], v["name"])
                for v in uex(folder, "vehicles")
                if v["id"] in missing
            ],
        )
    return result


def retail_identities(verified, live):
    """Resolve an exact in-build equipment record. Local store-only identifiers
    do not match the Wiki by name and never become Erkul loadout keys.
    """
    with zipfile.ZipFile(DATA / "stock_fittings.zip") as archive:
        assert (
            json.loads(archive.read("index.json"))["dataVersion"].split("-")[0] == live
        )
        catalog = {}
        names = defaultdict(set)
        for entry in archive.namelist():
            if "/" in entry or entry in (
                "index.json",
                "catalog.json",
                "manufacturers.json",
            ):
                continue
            for item in json.loads(archive.read(entry)):
                name = (item.get("i18n") or {}).get("name")
                uid = item.get("ref")
                if name and uid:
                    catalog[uid] = (name, entry)
                    names[fold(name)].add(uid)
    # UEX has assigned one UUID to both the ATVS and the Axiom L-22,
    # and labelled a Calamity IR torpedo with the EM model's ID.
    classes = {
        19: "coolers",
        21: "powerplants",
        22: "quantumdrives",
        23: "shields",
        25: "mounts",
        29: "mininglasers",
        30: "modules",
        31: "salvageheads",
        32: "weapons",
        33: "missileracks",
        34: "missiles",
        35: "turrets",
        67: "tractorbeams",
        70: "bombs",
        74: "modules",
        82: "blades",
        83: "radars",
        86: "jumpdrives",
        90: "missileracks",
    }
    ids = {}
    claimed = defaultdict(set)
    for row in verified:
        key = row["id_item"]
        uid = (row["item_uuid"] or "").lower()
        raw = row["item_name"].strip()
        suffix = classes.get(row["id_category"])
        found = names.get(fold(raw), set())
        if suffix and len(found) == 1:
            (actual,) = found
            if catalog[actual][1] == suffix + ".json" and (not uid or uid in catalog):
                uid = actual
        if uid:
            claimed[uid].add(key)
        if key in ids:
            assert ids[key] == uid
        ids[key] = uid
    return {
        k: v if v and len(claimed[v]) == 1 else f"uex-item-{k}" for k, v in ids.items()
    }


def retail(folder, cn, live, offers, confirmed_items, identities):
    raw = (folder / "loot.html").read_text("utf8").split("const PACK = ", 1)[1]
    pack = json.JSONDecoder().raw_decode(raw)[0]
    matching = any(
        build["id"] == "LIVE" and build["version"] == live for build in pack["channels"]
    )
    # Use a verified UUID solely to resolve a public thumbnail. No stats,
    # loot probabilities or prices from another build enter the offers.
    classes = {
        uuid.lower(): key
        for key, uuid in pack["guids"].items()
        if matching and uuid and re.fullmatch(r"[a-z0-9_-]+", key)
    }
    # Exact finish illustrations only. This does not join stats or prices
    # across releases. Never use the default paint for a missing variant.
    armory = read(DATA.parent / "armory/photos.json")
    by_title = defaultdict(set)
    for entry in read(DATA / "wiki_directory.json")["weapons"]:
        uid = entry.get("uuid")
        if uid in armory and entry.get("name"):
            by_title[entry["name"].strip().casefold()].add(armory[uid])
    pictures = defaultdict(set)
    for item_key, desc in pack["shopItems"].items():
        if matching and desc[0] and re.fullmatch(r"[a-z0-9_-]+", item_key):
            pictures[desc[0].strip().casefold()].add(item_key)
    sold = {uid for uid, kind, *rest in offers if kind == "item"}
    classes_cn = {
        1: "臂甲",
        2: "背包",
        3: "头盔",
        4: "腿甲",
        5: "胸甲",
        8: "鞋靴",
        9: "手套",
        10: "帽子",
        11: "外套",
        12: "连身服",
        13: "裤装",
        14: "上衣",
        16: "消耗品",
        17: "武器配件",
        18: "单兵武器",
        19: "冷却器",
        20: "涂装",
        21: "发电机",
        22: "量子引擎",
        23: "护盾",
        24: "内衬服",
        25: "对接口",
        26: "外挂油箱",
        28: "工具",
        29: "采矿激光器",
        30: "采矿模组",
        31: "刮削光束",
        32: "舰载武器",
        33: "导弹架",
        34: "导弹",
        35: "炮塔",
        61: "杂项",
        62: "饮品",
        63: "食物",
        64: "容器",
        65: "载具货箱",
        67: "牵引光束",
        70: "炸弹",
        73: "手环",
        74: "模组",
        75: "装饰品",
        82: "飞行刀片",
        83: "雷达",
        86: "跳跃模块",
        90: "炸弹架",
        107: "摆件",
        109: "制造机",
        110: "回收光束",
    }
    categories = {
        v["id"]: (v["name"], classes_cn.get(v["id"], cn(v["name"])))
        for v in uex(folder, "categories")
    }
    for code, label in {
        64: "Storage containers",
        65: "Vehicle containers",
        107: "Collectibles",
    }.items():
        if code in categories:
            categories[code] = label, categories[code][1]
    local_names = {
        "Argus Helmet Gold/Gray/Black": "阿格斯头盔 金色/灰色/黑色",
        "TrueDef-Pro Core White/Silver/Gray": "真实防御Pro 胸甲 白色/银色/灰色",
        "TrueDef-Pro Arms White/Silver/Gray": "真实防御Pro 臂甲 白色/银色/灰色",
        "TruBarrier Hazard Suit Cinnabar": "TruBarrier 防护服 朱红色",
        "Oracle Helmet": "Oracle 头盔",
        'Deadrig "Noxious" Shotgun': "Deadrig “剧毒” 霰弹枪",
        'P8-SC "Midnight" SMG': "P8-SC “午夜” 冲锋枪",
        'P8-SC "Nightstalker" SMG': "P8-SC “夜袭迷彩” 冲锋枪",
        "Anvil F7C-M MK II Ball Turret": "铁砧 F7C-M Mk II 球形炮塔",
        "Neutrino Racing Flight Suit Blackfire": "Neutrino 竞速飞行服 黑焰",
        "Neutrino Racing Helmet Blackfire": "Neutrino 竞速头盔 黑焰",
        "Bantam Hat Taba": "Bantam 帽子 Taba",
        "Hyun MiningSack": "Hyun 采矿袋",
        "Constellation MK IV Dark Green Livery": "星座 Mk IV 深绿涂装",
    }
    items = {}
    for item in confirmed_items:
        key = identities[item["id_item"]]
        if key not in sold:
            continue
        name = item["item_name"].strip()
        title = cn(name)
        if name == title:
            match = re.fullmatch(r"(.+?) (Magazine|Battery) \((\d+) Cap\)", name)
            if match:
                model = match[1]
                for alias, word in {
                    " Sniper Rifle": " 狙击步枪",
                    " Rifle": " 步枪",
                    " Shotgun": " 霰弹枪",
                    " SMG": " 冲锋枪",
                    " LMG": " 轻机枪",
                    " Frag Pistol": " 破片手枪",
                    " Toy Pistol": " 玩具手枪",
                    " Twin Shotgun": " 双管霰弹枪",
                    " Grenade Launcher": " 榴弹发射器",
                    " Missile Launcher": " 导弹发射器",
                    " Railgun": " 轨道炮",
                    " Pistol": " 手枪",
                }.items():
                    if model.endswith(alias):
                        model = model[: -len(alias)] + word
                        break
                title = (
                    model
                    + (" 弹匣" if match[2] == "Magazine" else " 电池")
                    + "（"
                    + match[3]
                    + " 发）"
                )
            title = {
                "Aurora MK I Light and Dark Grey Livery": "极光 Mk I 深浅灰涂装",
                "Aurora MK I Green and Gold Livery": "极光 Mk I 绿金涂装",
                "Get Up Coffee (Milk)": "醒神咖啡（加奶）",
                "Lynx Legs": "山猫腿甲",
                "Hellion Scattergun": "Hellion 霰弹炮",
            }.get(name, title)
            title = local_names.get(name, title)
            if name == title:
                title = title.replace(" Flight Blade", " 飞行刀片").replace(
                    "Emod Stabilizer", "Emod 稳定器"
                )
            if name == title and item["id_category"] in (3, 19, 32, 83):
                title = name + " " + classes_cn[item["id_category"]]
        thumbnail = classes.get(key, "")
        matches = pictures.get(name.casefold(), set())
        if not thumbnail and len(matches) == 1 and key.startswith("uex-item-"):
            (thumbnail,) = matches
        row = [name, title, item["id_category"], thumbnail, item["id_item"]]
        if item["id_category"] == 18:
            local = armory.get(key)
            options = by_title.get(name.casefold(), set())
            if not local and len(options) == 1:
                (local,) = options
            if local:
                row.append(local)
        if key in items and row != items[key]:
            raise ValueError("Two item identities share a UUID: " + key)
        items[key] = row
    assert set(items) == sold
    assert all(row[2] in categories for row in items.values())
    print(
        "Stocked items",
        len(items),
        "translated",
        sum(i[0] != i[1] for i in items.values()),
        "thumbnails",
        sum(bool(i[3]) or len(i) > 5 for i in items.values()),
    )
    return {
        "version": live,
        "items": items,
        "categories": {
            k: v for k, v in categories.items() if k in {i[2] for i in items.values()}
        },
    }


def verified_prices(folder, kind, entity, live):
    # Confirm the detailed record as well as the entity and counter. A release
    # import can precede the game_versions_all timestamp by several seconds.
    details = read(folder / f"{kind}-versions.json")
    records = {
        (rid, product, store, modified)
        for rid, product, store, version, modified in details
        if version == live
    }
    rows = (
        read(folder / "commodities-checked.json")
        if kind == "commodities"
        else uex(folder, kind + "_prices_all")
    )
    matched = [
        row
        for row in rows
        if (row["id"], row[entity], row["id_terminal"], row["date_modified"]) in records
    ]
    print(kind, len(rows), "bulk", len(matched), "matching", live)
    return matched


def market(folder, cn, live, starts):
    wiki = read(DATA / "wiki_directory.json")
    stations = locations(folder, cn)
    items = {
        str(v["id"]): {
            "name": v["name"],
            "zh": cn(v["name"]),
            "code": v["code"] or "",
            "restricted": bool(v["is_illegal"]),
            "kind": v["kind"],
        }
        for v in uex(folder, "commodities")
        if v["is_available_live"] and v["is_visible"] and not v["is_buggy"]
    }
    stamp = {"version": live, "start": starts}
    quotes = []
    for r in verified_prices(folder, "commodities", "id_commodity", live):
        if str(r["id_terminal"]) not in stations or str(r["id_commodity"]) not in items:
            continue
        quotes.append(
            {
                k: r[k]
                for k in (
                    "id_terminal",
                    "id_commodity",
                    "price_buy",
                    "price_sell",
                    "date_modified",
                    "scu_buy",
                    "scu_sell",
                    "scu_sell_stock",
                    "status_buy",
                    "status_sell",
                    "container_sizes",
                )
            }
        )
    vehicle = vehicle_ids(folder, wiki["vehicles"])
    offers = []
    for key, tag in [
        ("vehicles_purchases_prices", "buy"),
        ("vehicles_rentals_prices", "rent"),
    ]:
        for r in uex(folder, key):
            if (
                r["game_version"] != live
                or r["id_vehicle"] not in vehicle
                or str(r["id_terminal"]) not in stations
            ):
                continue
            if r["price_" + tag] > 0:
                offers.append(
                    [
                        vehicle[r["id_vehicle"]],
                        tag,
                        r["id_terminal"],
                        r["price_" + tag],
                        r["date_modified"],
                    ]
                )
    confirmed_items = verified_prices(folder, "items", "id_item", live)
    identities = retail_identities(confirmed_items, live)
    for r in confirmed_items:
        if str(r["id_terminal"]) not in stations:
            continue
        if r["price_buy"] > 0:
            offers.append(
                [
                    identities[r["id_item"]],
                    "item",
                    r["id_terminal"],
                    r["price_buy"],
                    r["date_modified"],
                ]
            )
    assert len(quotes) > 300 and len(offers) > 250
    assert len(offers) == len({tuple(line[:3]) for line in offers})
    assert len(vehicle) == len(set(vehicle.values()))
    catalog = retail(folder, cn, live, offers, confirmed_items, identities)
    imports = defaultdict(lambda: defaultdict(list))
    for quote in quotes:
        if quote["date_modified"] < starts:
            imports[quote["date_modified"]][str(quote["id_commodity"])].append(
                quote["id_terminal"]
            )
    for identifier, kind, port, price, date in offers:
        if kind == "item" and date < starts:
            imports[date][identifier].append(port)
    checksum = json.dumps(
        [vehicle, live, starts, catalog["items"], sorted(stations), imports],
        sort_keys=True,
    ).encode()
    stamp["mapping"] = hashlib.sha256(checksum).hexdigest()[:16]
    # Only include fields that drive the UI, never reporter profiles or account identifiers.
    methods = [
        {k: item[k] for k in ("name", "rating_speed", "rating_cost", "rating_yield")}
        for item in uex(folder, "refineries_methods")
    ]
    print(
        "Live",
        live,
        "quotes",
        len(quotes),
        "offers",
        len(offers),
        "stations",
        len(stations),
    )
    return {
        "market": dict(
            **stamp,
            quotes=len(quotes),
            offers=len(offers),
            stations=stations,
            items=items,
            vehicles=vehicle,
            methods=methods,
            imports=imports,
        ),
        "prices": dict(**stamp, data=quotes),
        "retail": catalog,
        "purchases": dict(**stamp, data=offers),
    }


def recipes(folder, cn, live):
    scm = read(DATA / "blueprints_live.json")
    doc = read(folder / "crafting_blueprints.json")
    assert scm["version"] == doc["version"].lower().split("-live.")[0] == live
    blueprints = {b["guid"].lower(): b for b in doc["blueprints"]}
    assert len(blueprints) == len(scm["rows"])
    mapped = {}
    templates = {}
    uses = defaultdict(list)
    for row in scm["rows"]:
        guid = row["recordGuid"].lower()
        b = blueprints[guid]
        (tier,) = b["tiers"]
        materials = []
        for ix, slot in enumerate(tier["slots"]):
            modifiers = []
            for m in slot.get("modifiers") or []:
                prop = m["propertyName"]
                if m.get("additive"):
                    assert m["propertyKey"] == "itemresource_powergeneration"
                modifiers.append(
                    {
                        "property": m["propertyKey"],
                        "property_cn": cn(prop),
                        "property_en": prop,
                        "startQuality": m["startQuality"],
                        "endQuality": m["endQuality"],
                        "modifierAtStart": m["modifierAtStart"],
                        "modifierAtEnd": m["modifierAtEnd"],
                        "modifierType": "additive"
                        if m.get("additive")
                        else "multiplicative",
                    }
                )
            options = []
            for o in slot["options"]:
                name = o["resourceName"] if o["type"] == "resource" else o["itemName"]
                quantity = (
                    "standardCargoUnits" if o["type"] == "resource" else "quantity"
                )
                options.append(
                    dict(
                        materialName=name,
                        materialNameCn=cn(name),
                        materialType=o["type"],
                        minQuality=o["minQuality"],
                        modifiers=modifiers,
                        **{quantity: o["quantity"]},
                    )
                )
                uses[name].append(row["id"])
            label = slot["name"]
            if not label or "PLACEHOLDER" in label:
                label = "Material " + str(ix + 1)
            materials.append(
                {
                    "slotIndex": ix,
                    "slotDisplayName": label,
                    "slotDisplayNameCn": cn(label),
                    "options": options,
                }
            )
        template = json.dumps(materials, separators=(",", ":"), ensure_ascii=False)
        mapped[guid] = [
            b["productEntityClass"],
            templates.setdefault(template, len(templates)),
        ]
    print("Recipes", len(mapped), "templates", len(templates), "materials", len(uses))
    # A mineral page only needs a count. Its linked list needs template
    # membership, but neither needs to expand hundreds of modifier tables.
    by_slot = [
        sorted(
            {
                entry["materialName"]
                for slot in json.loads(text)
                for entry in slot["options"]
            }
        )
        for text in templates
    ]
    return {
        "version": doc["version"],
        "index": mapped,
        "slots": list(templates),
        "materials": by_slot,
        "counts": {key: len(set(ids)) for key, ids in uses.items()},
    }


def mining(folder, cn, live):
    src = read(folder / "mining_data.json")
    gear = read(folder / "mining_equipment.json")
    assert src["version"] == gear["version"]
    assert src["version"].lower().split("-live.")[0] == live
    elements = src["mineableElements"]
    methods = {
        "SpaceShip_Mineables": "ship",
        "GroundVehicle_Mineables": "rover",
        "FPS_Mineables": "hand",
        "SpaceShip_Mineables_Rare": "ship",
    }

    def key(e):
        name = e.get("materialName") or e["name"]
        return "Saldynium (Ore)" if name == "Saldynium" else name

    ores = {}
    for entry in elements.values():
        item = key(entry)
        grades = entry["qualityBands"]
        if len(grades) != 8 or sorted(set(grades)) != grades or grades[-1] != 1000:
            raise ValueError(f"Check the quality bands for {item}")
        if item in ores:
            assert ores[item]["grades"] == grades
        ores.setdefault(
            item,
            {
                "key": item,
                "zh": cn(item),
                "density": entry.get("density"),
                "instability": entry.get("instability"),
                "resistance": entry.get("resistance"),
                "scan": entry.get("scanSignature"),
                "grades": entry["qualityBands"],
                "ground": entry.get("groundScanSignature"),
                "sites": [],
                "refineries": [],
            },
        )

    # Each number is the share of templates that can contain a material
    # within one equipment class. It is NOT the chance to find it on a trip.
    def sites(place, group, deposits, terrain=None):
        if group not in methods:
            return
        parts = defaultdict(list)
        total = 0
        for dep in deposits:
            weight = dep.get("density") if terrain else dep["relativeProbability"]
            if weight <= 0:
                continue
            comp = src["compositions"].get(dep.get("compositionGuid"))
            if not comp:
                continue
            total += weight
            seen = set()
            for part in comp["parts"]:
                if part.get("probability", 1) <= 0 or part.get("maxPercent", 0) <= 0:
                    continue
                item = key(elements[part["elementGuid"]])
                if item in seen:
                    continue
                seen.add(item)
                parts[item].append((weight, part))
        for item, applicable in parts.items():
            name = place["locationName"]
            ores[item]["sites"].append(
                {
                    "name": name,
                    "zh": cn(name),
                    "system": place["system"],
                    "method": methods[group],
                    "weight": round(sum(val for val, p in applicable) / total * 100, 3),
                    "min": min(p["minPercent"] for v, p in applicable),
                    "max": max(p["maxPercent"] for v, p in applicable),
                    "terrain": terrain,
                    "density": round(sum(v for v, p in applicable), 5)
                    if terrain
                    else None,
                }
            )

    for place in src["locations"]:
        for row in place["groups"]:
            if row["groupProbability"] > 0:
                sites(place, row["groupName"], row["deposits"])
    for place in src.get("terrainLocations", []):
        for layer in place["terrainLayers"]:
            groups = defaultdict(list)
            for row in layer["deposits"]:
                groups[row["miningGroup"]].append(row)
            for group, deposits in groups.items():
                sites(place, group, deposits, layer["name"])

    def normalized(s):
        return fold(re.sub(r" \((Ore|Raw)\)$", "", s).replace("Aluminium", "Aluminum"))

    links = {normalized(e["name"]): key(e) for e in elements.values()}
    for port in src["refineries"]:
        for name, bonus in src["refineryProfiles"][port["profileId"]].items():
            match = links.get(normalized(name.removeprefix("Raw ")))
            if name in ("Construction Rubble", "Construction Salvage"):
                match = name
                ores.setdefault(
                    name,
                    {
                        "key": name,
                        "zh": "建筑碎料" if name.endswith("Rubble") else "建筑回收物",
                        "sites": [],
                        "refineries": [],
                    },
                )
            if not match:
                raise ValueError("Unmatched refinery material " + name)
            ores[match]["refineries"].append(
                {"name": port["name"], "system": port["system"], "bonus": bonus}
            )
    for ore in ores.values():
        ore["refineries"].sort(key=lambda row: (-row["bonus"], row["name"]))
        ore["sites"].sort(key=lambda row: (-row["weight"], row["name"]))
    materials = read(folder / "crafting_blueprints.json")
    labels = {
        k: cn(k)
        for k in sorted(
            set(ores) | set(materials["resources"]) | set(materials["items"])
        )
    }
    print(
        "Materials",
        len(ores),
        "locations",
        len(src["locations"]) + len(src["terrainLocations"]),
        "refineries",
        len(src["refineries"]),
        "rows",
        sum(len(x["sites"]) for x in ores.values()),
    )
    return {
        "version": src["version"],
        "ores": list(ores.values()),
        "labels": labels,
        "lasers": gear["lasers"],
        "modules": gear["modules"],
        "gadgets": gear["gadgets"],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--fetch", action="store_true")
    parser.add_argument("--dest", type=Path, default=DATA / "field")
    args = parser.parse_args()
    folder = args.folder
    folder.mkdir(exist_ok=True, parents=True)
    if args.fetch:
        fetch(folder)
    cn = strings(folder)
    live = uex(folder, "game_versions")["live"]
    starts = next(
        r["date_added"]
        for r in uex(folder, "game_versions_all")
        if r["game_version"] == live
    )
    tables = market(folder, cn, live, starts)
    tables["mining"] = mining(folder, cn, live)
    tables["recipes"] = recipes(folder, cn, live)
    tables["mining"]["recipeCounts"] = tables["recipes"].pop("counts")
    assert tables["recipes"]["version"] == tables["mining"]["version"]
    args.dest.mkdir(parents=True, exist_ok=True)
    for name, data in tables.items():
        payload = json.dumps(
            data, ensure_ascii=False, separators=(",", ":"), allow_nan=False
        ).encode("utf8")
        compressed = gzip.compress(payload, 9, mtime=0)
        print(name, len(payload), len(compressed))
        (args.dest / (name + ".json")).write_bytes(payload)


if __name__ == "__main__":
    main()
