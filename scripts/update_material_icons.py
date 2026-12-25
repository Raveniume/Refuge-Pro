"""Warm commonly referenced material icons using SCM's actual item UUID and thumbnail fields."""
from pathlib import Path
import requests
from concurrent.futures import ThreadPoolExecutor
import json
from urllib.parse import urlparse
data = Path(__file__).resolve().parents[1]/'app/src/main/assets/data'
index = json.loads((data/'blueprints_live.json').read_bytes())
base = 'https://scm.flowcld.com/app-api/product/'
def get(path,identity):
    r = requests.get(base+path,params={'id':identity},timeout=22)
    r.raise_for_status()
    return r.json()['data']

def ingredients(row):
    try:
        result = get('blueprint/get-detail',row['id'])
        assert result['recordGuid']==row['recordGuid'] and result['dataVersion']==index['version']
        return [(item['materialGuid'],item['materialItemId']) for slot in result['slots']
                for item in slot['options'] if item.get('materialGuid') and item.get('materialItemId')]
    except (requests.RequestException, KeyError, TypeError, AssertionError):
        return []

def icon(pair):
    uuid,identity=pair
    try:
        result=get('items/get',identity)
        image=result['thumbnailUrl']
        if result['uuid']==uuid and urlparse(image).hostname in ('cdn2.flowcld.com','img.flowcld.com') and image.startswith('https://'):
            return (uuid,image)
    except (requests.RequestException,KeyError,TypeError):
        return None

if __name__=='__main__':
    selection={}
    for row in index['rows']:
        selection.setdefault(row.get('categoryName'),row)
    selected=list(selection.values())+index['rows'][::54]+[v for v in index['rows'] if v['id'] in [1521,1591,1010,1011,1012]]
    with ThreadPoolExecutor(3) as pool:
        ids = dict(pair for rows in pool.map(ingredients,selected) for pair in rows)
        icons = dict(v for v in pool.map(icon,ids.items()) if v)
    assert icons
    print(len(selected),len(ids),len(icons))
    (data/'material_icons.json').write_text(json.dumps({'version': index['version'], 'icons':icons},separators=(',',':'),sort_keys=True),encoding='utf8')
