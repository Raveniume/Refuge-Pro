"""Rebuild the compact, offline LIVE loadout facts from Erkul's public calculator data.

Keep only vessel and component records. Skip descriptions, images and translated
prose. Raw payloads are checksum-verified before projecting and never bundled.
"""
import concurrent.futures
import hashlib
import json
from pathlib import Path
import re
import threading
import zipfile
import zlib
import requests
from requests.adapters import HTTPAdapter
from urllib3.util.retry import Retry

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'app/src/main/assets/data/stock_fittings.zip'
CACHE = ROOT / 'qa/current/fitting470/files'
BASE = 'https://cdn.erkul.games/LIVE/'
local = threading.local()


def fetch(path, digest=None):
    if not re.fullmatch(r'[a-zA-Z0-9_/.-]+\.bin', path) or '..' in path:
        raise ValueError(path)
    if not hasattr(local, "http"):
        local.http = requests.Session()
        local.http.mount("https://", HTTPAdapter(max_retries=Retry(
            total=3, backoff_factor=1, status_forcelist=[429, 500, 502, 503, 504])))
    if digest and (CACHE / digest).is_file():
        raw = (CACHE / digest).read_bytes()
    else:
        r = local.http.get(BASE + path, timeout=24)
        r.raise_for_status()
        raw = r.content
    decoded = zlib.decompress(raw, -15)
    if digest and not any(hashlib.sha256(buf).hexdigest() == digest for buf in (raw, decoded)):
        raise ValueError('Invalid digest ' + path)
    if digest:
        (CACHE / digest).write_bytes(raw)
    return json.loads(decoded)


def trim(d):
    if isinstance(d, dict):
        return {k: trim(v) for k, v in d.items() if k not in ('description', 'portPath', 'images', 'imageUrl', 'lore')}
    if isinstance(d, list):
        return [trim(v) for v in d]
    return d


def main():
    CACHE.mkdir(parents=True, exist_ok=True)
    m = fetch('catalog.bin')
    assert m['branch'] == 'LIVE' and m['schemaVersion'] == 8
    index = next(e for e in m['singles'] if e['kind'] == 'index')
    rows = fetch(index['path'], index['sha256'])
    assert rows['dataVersion'] == m['dataVersion']
    files = {'catalog': {k: m[k] for k in ('dataVersion', 'branch', 'schemaVersion', 'generatedAt', 'source')},
             'index': rows}
    jobs = [(e['kind'], e) for e in m['families']]
    files['catalog']['families'] = [k for k, e in jobs]
    # A small manifest lets the app confirm an exact built-in edition in a
    # single request. Any changed family, index or group ends this fast path.
    files['catalog']['catalogSource'] = m
    for group in m['groups']:
        directory = fetch(group['indexPath'], group['indexSha256'])
        assert len(directory['blobs']) == group['count']
        jobs.extend(('v/' + row['id'], row) for row in directory['blobs'])
    def load(pair):
        key, entry = pair
        data = fetch(entry['path'], entry['sha256'])
        if key.startswith('v/'):
            assert data['className'] == entry['id'] and data['ref'] == entry['ref']
        else:
            assert len(data) == entry['count']
        return key, data
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        for i, (key, data) in enumerate(pool.map(load, jobs)):
            files[key] = data
            if not i % 20:
                print(i, key, flush=True)
    assert all('v/' + row['className'] in files for row in rows['ships'])
    temp = OUT.with_suffix('.tmp')
    with zipfile.ZipFile(temp, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for key, body in sorted(files.items()):
            info = zipfile.ZipInfo(key + '.json')
            archive.writestr(info, json.dumps(trim(body), ensure_ascii=False, separators=(',', ':')),
                             compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    temp.replace(OUT)
    print(m['dataVersion'], len(rows['ships']), len(rows['reverseIndex']), OUT.stat().st_size)


if __name__ == '__main__':
    main()
