"""Snapshot official grid dimensions for the matching vehicle class. No private data."""
import json
from pathlib import Path
import requests
from cargo_layouts import attach

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / 'qa/current'
OUT = ROOT / 'app/src/main/assets/data/ship_charts.json'
URL = 'https://api.star-citizen.wiki/api/vehicles'


def build():
    page = 1
    ships = {}
    while True:
        path = CACHE / ('fleet480.json' if page == 1 else f'fleet480-{page}.json')
        if not path.exists():
            response = requests.get(URL, params={'page[size]': 100, 'page[number]': page}, timeout=45)
            response.raise_for_status()
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(response.content)
        payload = json.loads(path.read_bytes())
        assert payload['meta']['current_page'] == page
        for v in payload['data']:
            name = v.get('class_name')
            if not name:
                continue
            grids = []
            for g in v.get('cargo_grids') or []:
                size = [(g.get(key) or 0) / 1.25 for key in ('length', 'width', 'height')]
                l, w, h = map(round, size)
                if min(l, w, h) < 1 or any(abs(n-round(n)) > .002 for n in size):
                    continue
                if l*w*h != g.get('scu'):
                    continue
                grids.append([l, w, h, g.get('max_scu_box') or 0])
            if sum(a*b*c for a,b,c,_ in grids) != v.get('cargo_capacity'):
                grids.clear()
            ships[name.lower()] = dict(grids=grids, mass=v.get('mass_total'), uuid=v['uuid'])
        if page == payload['meta']['last_page']:
            break
        page += 1
    assert len(ships)>200 and ships['orig_m80']['grids'] == [[2,1,1,2]]
    attach(ships)
    OUT.write_text(json.dumps(ships,sort_keys=True,separators=(",",":"))+'\n', encoding='utf8')
    print(len(ships), sum(bool(v.get('boxes')) for v in ships.values()))


if __name__ == '__main__':
    build()
