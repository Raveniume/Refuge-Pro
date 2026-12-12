"""Rebuild ship views from SC Org.Tools ship pages and Hangar Link's public fleet manifest.

Reads HTML/JSON and checks image availability using HEAD, without saving image
bodies. Normal runs leave the previous asset intact on
an incomplete directory or network failure. Requires requests and beautifulsoup4.
"""
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import re
import threading
import unicodedata
from urllib.parse import urljoin

from bs4 import BeautifulSoup
import requests
from requests.adapters import HTTPAdapter
from urllib3.util.retry import Retry

SC = "https://scorg.tools"
INDEX = SC + "/ship-information"
MANIFEST = "https://hangar.link/ships.json"
TARGET = Path(__file__).resolve().parents[1] / "app/src/main/assets/data/ship_views.json"
THREAD = threading.local()
ANGLES = ("top", "side", "front", "back", "iso")


def http():
    if not hasattr(THREAD, "session"):
        session = requests.Session()
        session.mount("https://", HTTPAdapter(max_retries=Retry(total=3, backoff_factor=1,
            status_forcelist=(429, 502, 503, 504), allowed_methods={"GET", "HEAD"})))
        THREAD.session = session
    return THREAD.session


def get(url):
    response = http().get(url, timeout=(10, 20))
    response.raise_for_status()
    return response


def has_image(url):
    response = http().head(url, timeout=(10, 20), allow_redirects=True)
    if response.status_code in (403, 404, 410):
        return False
    response.raise_for_status()
    return response.headers.get("Content-Type", "").lower().startswith("image/")


def check_sc(ship):
    for key, full in list(ship["views"].items()):
        preview = ship["previews"].get(key)
        if not full.startswith(SC + "/media/ships/"):
            continue
        full_ok, preview_ok = has_image(full), has_image(preview)
        if not full_ok:
            medium = full[:-5] + "-1000.webp"
            full = medium if has_image(medium) else preview if preview_ok else None
        if full:
            ship["views"][key] = full
            ship["previews"][key] = preview if preview_ok else full
        else:
            del ship["views"][key], ship["previews"][key]
    return ship


def directory():
    page = BeautifulSoup(get(INDEX).content, "html.parser")
    ships = []
    for card in page.select("#ship-info-grid .ship-mini"):
        anchor = card.select_one(".name a[href]")
        href = anchor["href"]
        ship_id = int(re.fullmatch(r"/ship-information/(\d+)/[^/]+", href)[1])
        ships.append(dict(id=ship_id, page=urljoin(SC, href), displayName=anchor.get_text(strip=True),
                          manufacturerCode=card["data-manufacturer-code"].upper()))
    if not ships or len(ships) != len({s["id"] for s in ships}):
        raise ValueError("Missing or duplicate SC Org ship IDs")
    return ships


def read_ship(ship):
    page = BeautifulSoup(get(ship["page"]).content, "html.parser")
    info = {label.get_text(strip=True).rstrip(":"): label.find_next_sibling(class_="value").get_text(strip=True)
            for label in page.select(".info .label")}
    ship.update(name=info["Model"], manufacturer=info["Manufacturer"], views={}, previews={})
    for label, key, unit in [("Length", "length", "m"), ("Beam", "width", "m"),
                             ("Height", "height", "m"), ("Mass", "mass", "kg")]:
        match = re.fullmatch(r"([\d,.]+)\s*" + unit, info.get(label, ""))
        if match:
            value = float(match[1].replace(",", ""))
            if value > 0:
                ship[key] = int(value) if value.is_integer() else value
    for a in page.select("a[onclick]"):
        match = re.search(r"ship_data_image\(\s*(\d+)\s*,\s*'([a-z]+)'", a["onclick"])
        if not match or int(match[1]) != ship["id"] or match[2] not in ANGLES:
            continue
        view = match[2]
        base = f"/media/ships/{ship['id']}-{view}"
        # Use only views actually offered by the site's selector. Its main JS
        # switches the image to the unsuffixed original at maximum resolution.
        small = next((s.get("srcset") for s in a.select("source[srcset]") if s["srcset"] == base+"-500.webp"), None)
        if small and page.select_one("#main-image-max"):
            ship["views"][view] = SC + base + ".webp"
            ship["previews"][view] = SC + small
    return ship


def identity(value):
    text = unicodedata.normalize("NFKD", value).casefold()
    return "".join(c for c in text if c.isalnum())


# Canvas main.dart.js constructs these CDN addresses from the public ships.json
# entry: ship slug + "_" + default variant slug ("") + angle/size + hash.
def hangar_image(record, variant, angle, sizes):
    for size in sizes:
        tag = angle + "_" + size
        part = variant.get(tag)
        if part and re.fullmatch(r"(?:[a-fA-F0-9]{32}|[a-fA-F0-9]{64})", str(part.get("hash"))) and min(part["w"],part["h"]) > 0:
            url = f"https://cdn1.fleetviewer.link/{record['slug']}__{tag}_{part['hash']}.png"
            if has_image(url):
                return url, [part["w"],part["h"]]
    return None


def add_oblique(ships, manifest):
    by_key = defaultdict(list)
    for record in manifest["ships"]:
        if record.get("fake") or not record.get("manufacturerCode"):
            continue
        maker_keys = {identity(record["manufacturerCode"]), identity(record.get("manufacturerName", ""))}
        for title in {record["name"], *(record.get("pledgeItemTitle") or [])}:
            for maker in maker_keys:
                if maker and isinstance(title, str) and title.strip():
                    by_key[maker, identity(title)].append(record)
    jobs = []
    for ship in ships:
        models = [identity(ship["name"]), identity(ship["displayName"])]
        matches = {record["slug"]: record
                   for maker in (identity(ship["manufacturerCode"]), identity(ship["manufacturer"]))
                   for model in models for record in by_key[maker, model]}
        if len(matches) != 1:
            continue
        record = next(iter(matches.values()))
        default = [v for v in record.get("variants", []) if v.get("slug") == "" and
                   v.get("official") is True and v.get("supporter") is False]
        if len(default) != 1:
            continue
        variant = default[0]
        ship["hangarSlug"] = record["slug"]
        jobs.append((ship, record, variant))

    def supply(job):
        ship, record, variant = job
        for key, angle in (("oblique", "iso"), ("top", "top"), ("side", "profile"), ("front", "front")):
            if key in ship["views"]:
                continue
            full = hangar_image(record, variant, angle, ("xl", "l", "s", "xs"))
            if not full:
                continue
            preview = hangar_image(record, variant, angle, ("xs", "s")) or full
            ship["views"][key] = full[0]
            ship["previews"][key] = preview[0]
            if key == "oblique":
                ship["obliquePixels"] = full[1]
                ship["obliquePreviewPixels"] = preview[1]
        return "oblique" in ship["views"]

    with ThreadPoolExecutor(max_workers=4) as pool:
        matched = sum(pool.map(supply, jobs))
    return matched


def main():
    ships = directory()
    manifest = get(MANIFEST).json()
    with ThreadPoolExecutor(max_workers=4) as pool:
        ships = sorted(pool.map(read_ship, ships), key=lambda row: row["id"])
    print(f"Checking images for {len(ships)} SC Org pages", flush=True)
    with ThreadPoolExecutor(max_workers=4) as pool:
        for count, _ in enumerate(pool.map(check_sc, ships), 1):
            if count % 50 == 0:
                print(f"Checked {count}/{len(ships)} ships", flush=True)
    matched = add_oblique(ships, manifest)
    if not any("iso" in row["views"] for row in ships) or not matched:
        raise ValueError("Source format changed")
    result = dict(source="SC Org.Tools", directory=INDEX, obliqueSource="Hangar Link / StarJump",
                  obliqueManifest=MANIFEST, obliqueSnapshot=manifest.get("snapshotId"), ships=ships)
    tmp = TARGET.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    tmp.replace(TARGET)
    print(f"{len(ships)} ships, {matched} matched oblique images")


if __name__ == "__main__":
    main()
