"""Rebuild BIS artwork references. Store URLs and source metadata, never image bodies.

The winner list is curated against https://starcitizen.tools/Ship_Showdown.
A different model that can equip the same paint is not the pictured ship.
"""
import concurrent.futures
import json
from pathlib import Path
from urllib.parse import quote

import requests
from bs4 import BeautifulSoup

WIKI = "https://starcitizen.tools/api.php"
VEHICLES = "https://api.star-citizen.wiki/api/vehicles/"
TARGET = Path(__file__).resolve().parents[1] / "app/src/main/assets/data/bis_art.json"
# (depicted model, exact file on the public media wiki, verified vehicle class if present).
GALLERY = {
    2949: [
        ("Hammerhead", "Hammerhead Best In Show Edition 2949.jpg", None),
        ("Reclaimer", "Reclaimer Best In Show Edition 2949.jpg", "AEGS_Reclaimer_Showdown"),
        ("Caterpillar", "Caterpillar Best In Show Edition 2949.jpg", None),
        ("Cutlass Black", "Cutlass Black Best In Show Edition 2949.jpg", None),
    ],
    2950: [
        ("Eclipse", "Eclipse BIS2950 in space - Isometric.jpg", "AEGS_Eclipse_BIS2950"),
        ("Valkyrie", "Valkyrie BIS2950 in space - Isometric.jpg", "ANVL_Valkyrie_BIS2950"),
        ("Carrack", "Carrack BIS2950 in space - Isometric.jpg", "ANVL_Carrack_BIS2950"),
        ("Cutlass Black", "Cutlass BIS2950 in space - Isometric.jpg", "DRAK_Cutlass_Black_BIS2950"),
    ],
    2951: [
        ("600i Explorer", "600i BIS2951 in space - Isometric.jpg", "ORIG_600i_BIS2951"),
        ("MPUV-1C", "MPUV 1C BIS2951 in space - Isometric.jpg", None),
        ("Mercury Star Runner", "Mercury BIS2951 in space - Isometric.jpg", None),
        ("C2 Hercules Starlifter", "Hercules C2 BIS2951 in space - Isometric.jpg", None),
    ],
    2952: [
        ("Carrack", "Carrack Red Alert in space - Isometric.jpg", None),
        ("Scorpius", "Scorpius Red Alert in space - Isometric.jpg", None),
        ("C8X Pisces Expedition", "C8X Red Alert in space - Isometric.jpg", None),
        ("Mercury Star Runner", "Mercury Red Alert in space - Isometric.jpg", None),
    ],
    2953: [
        ("600i Explorer", "600i BIS2953 in space - Isometric.jpg", None),
        ("Redeemer", "Redeemer BIS2953 in space - Isometric.jpg", None),
        ("Corsair", "Corsair BIS2953 in space - Isometric.jpg", None),
        ("Vulture", "Vulture BIS2953 in space - Isometric.jpg", None),
    ],
    2954: [
        ("F8C Lightning", "F8C Best In Show 2954 in space - Isometric.jpg", None),
        ("Reclaimer", "Reclaimer BIS2954 landed in hangar - cropped and adjusted.jpg", None),
        ("C1 Spirit", "Spirit C1 BIS2954 landed in hangar - cropped and adjusted.png", None),
        ("Terrapin", "Terrapin BIS2954 in space - Isometric.jpg", None),
    ],
    2955: [
        ("Asgard", "Asgard BIS2955 landed in hangar - cropped.png", None),
        ("Gladiator", "Gladiator BIS2955 landed in hangar - cropped.png", None),
        ("Polaris", "Polaris BIS2955 landed in hangar - cropped.jpg", None),
        ("Zeus Mk II ES", "Zeus MkII BIS2955 landed in hangar - cropped.jpg", None),
    ],
    2956: [
        ("Perseus", "Iae-2956-bis-rsi-perseus.webp", None),
        ("Ironclad Assault", "Iae-2956-bis-drake-ironclad-assault.webp", None),
        ("M80", "Iae-2956-bis-origin-m80.webp", None),
        ("Corsair", "Iae-2956-bis-drake-corsair.webp", None),
    ],
}
ALIASES = {"MPUV-1C": ["MPUV Cargo"], "C2 Hercules Starlifter": ["C2 Hercules"],
           "C8X Pisces Expedition": ["C8X Pisces"], "Zeus Mk II ES": ["Zeus MkII ES"]}


def get_json(url, **params):
    r = requests.get(url, params=params, timeout=(10, 30))
    r.raise_for_status()
    return r.json()


def verify_image(url):
    with requests.get(url, headers={"Range": "bytes=0-31"}, stream=True, timeout=(10, 25)) as r:
        r.raise_for_status()
        header = next(r.iter_content(32), b"")
        if not r.headers.get("Content-Type", "").startswith("image/") or not (
            header.startswith((b"\xff\xd8\xff", b"\x89PNG\r\n\x1a\n")) or
            (header.startswith(b"RIFF") and header[8:12] == b"WEBP")
        ):
            raise ValueError("Not a verified JPEG, PNG or WebP: " + url)


def entry(args):
    year, model, file_name, vehicle_class, page = args
    info = page["imageinfo"][0]
    image, preview = info["url"], info.get("thumburl") or info["url"]
    for url in dict.fromkeys([image, preview]):
        verify_image(url)
    result = dict(year=year, model=model, models=[model, *ALIASES.get(model, [])],
                  classes=[], vehicleIds=[], image=image, preview=preview,
                  fileTitle=page["title"], source=info["descriptionurl"], width=info["width"], height=info["height"])
    metadata = info.get("extmetadata", {})
    for key, field in (("Artist", "artist"), ("LicenseShortName", "license"), ("LicenseUrl", "licenseUrl")):
        value = metadata.get(key, {}).get("value")
        if value:
            result[field] = BeautifulSoup(value, "html.parser").get_text(" ", strip=True) if "<" in value else value.strip()
    if vehicle_class:
        url = VEHICLES + quote(vehicle_class)
        vehicle = get_json(url)["data"]
        if vehicle["class_name"].casefold() != vehicle_class.casefold():
            raise ValueError("Vehicle API returned another class for " + vehicle_class)
        result.update(classes=[vehicle["class_name"]], vehicleIds=[vehicle["uuid"]],
                      wikiName=vehicle["name"], shipMatrixName=vehicle.get("shipmatrix_name"), vehicleSource=url)
    return result


def main():
    todo = []
    for year, records in GALLERY.items():
        titles = ["File:" + name for _, name, _ in records]
        reply = get_json(WIKI, action="query", format="json", prop="imageinfo",
                         iiprop="url|size|mime|extmetadata", iiurlwidth=640, titles="|".join(titles))
        pages = {v["title"]: v for v in reply["query"]["pages"].values()}
        for model, name, vehicle_class in records:
            todo.append((year, model, name, vehicle_class, pages["File:" + name]))
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        entries = list(pool.map(entry, todo))
    result = {"source": "https://starcitizen.tools/Ship_Showdown", "entries": entries}
    tmp = TARGET.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    tmp.replace(TARGET)
    print(f"{len(entries)} verified ship/year pairs")


if __name__ == "__main__":
    main()
