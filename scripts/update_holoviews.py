"""Index the model URLs from the official public RSI pledge ship pages."""
import html
import json
import re
import time
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from urllib.parse import urljoin

import requests

ROOT = "https://robertsspaceindustries.com"
OUTPUT = Path(__file__).resolve().parents[1] / "app/src/main/assets/data/holoviews.json"
QUERY = """query GetShip($query: SearchQuery!) {
 store(name: "pledge", browse: true) {
   search(query: $query) { resources { ... on RSIShip { id title media { ctm } } } }
 }
}"""


def read_model(ship):
    try:
        time.sleep(.35)
        url = urljoin(ROOT, ship["url"])
        if not url.startswith(ROOT + "/pledge/ships/"):
            return
        with requests.Session() as client:
            response = client.get(url, timeout=16)
            response.raise_for_status()
            match = re.search(r'"shipSlug"\s*:\s*"([a-zA-Z0-9]+)"', html.unescape(response.text))
            if not match:
                return
            data = {"query": QUERY, "variables": {"query": {"ships": {
                "slugs": [match[1]], "unslottedMedia": True}}}}
            reply = client.post(ROOT + "/graphql", json=data, timeout=16, headers={
                "Referer": response.url, "Origin": ROOT, "X-RSI-Token": client.cookies.get("Rsi-Token", "")})
            reply.raise_for_status()
            resources = reply.json()["data"]["store"]["search"]["resources"]
            for row in resources:
                link = (row.get("media") or {}).get("ctm") or ""
                if link.startswith("/media/"):
                    link = ROOT + link
                if str(row["id"]) == str(ship["id"]) and link.startswith(("https://media.robertsspaceindustries.com/", ROOT + "/media/")) and link.endswith(".ctm"):
                    return dict(name=ship["name"], id=ship["id"], url=link)
    except (requests.RequestException, KeyError, ValueError, TypeError):
        print("Unavailable", ship["id"], flush=True)


def main():
    response = requests.get(ROOT + "/ship-matrix/index", timeout=35)
    response.raise_for_status()
    ships = response.json()["data"]
    ships.sort(key=lambda s: s["name"] not in ["400i", "600i Explorer", "Avenger Titan", "M80", "Perseus"])
    with ThreadPoolExecutor(max_workers=4) as pool:
        rows = [row for row in pool.map(read_model, ships) if row]
    if len(rows) < 10:
        raise RuntimeError("Incomplete model catalog")
    if OUTPUT.exists():
        previous = json.loads(OUTPUT.read_text(encoding="utf-8"))
        if len(rows) < len(previous["models"]) * .9:
            raise RuntimeError("Incomplete model catalog")
    OUTPUT.write_text(json.dumps({"models": rows}, indent=2, ensure_ascii=False)+"\n", encoding="utf-8")
    print(len(rows), "official models")


if __name__ == "__main__":
    main()
