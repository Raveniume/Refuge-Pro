"""Sync the public star.lglrxg.com encyclopedia. Match one exact game class per record.

Use --cache to work from the last complete local download. The site doesn't
declare a game build, so never import prices, combat stats or loadouts.
"""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import re
import time
from urllib.parse import unquote
from urllib.request import urlopen
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / 'app/src/main/assets/data'
CACHE = ROOT / 'qa/current/star_guide'
ORIGIN = 'https://star.lglrxg.com'


def collect(endpoint, cache, offline):
    path = cache / (endpoint.split('/')[-1]+'.json')
    if offline:
        return json.loads(path.read_bytes())
    rows = []
    for page in range(1, 60):
        with urlopen(f'{ORIGIN}/api/{endpoint}?page={page}&per_page=100',timeout=30) as res:
            batch = json.load(res)
        if batch.get('code') != 200 or batch['page'] != page or not batch['data']:
            raise ValueError('Incomplete catalogue')
        rows.extend(batch['data'])
        if len(rows) >= batch['total']:
            break
        time.sleep(.25)
    if len(rows) != batch['total'] or len({r['id'] for r in rows}) != len(rows):
        raise ValueError('Inconsistent page snapshot')
    cache.mkdir(exist_ok=True, parents=True)
    path.write_text(json.dumps(rows,ensure_ascii=False),'utf8')
    return rows


def token(name):
    return re.sub('[^a-z0-9]', '', (name or '').lower())


def compile_index(rows):
    keys = set()
    names = defaultdict(set)
    def register(cls, name):
        if not cls:
            return
        keys.add(cls.lower())
        if token(name):
            names[token(name)].add(cls.lower())
    for section, group in json.loads((DATA/'wiki_directory.json').read_bytes()).items():
        if section == 'vehicles':
            continue
        for item in group:
            register(item.get('class_name'),item.get('name'))
    for item in json.loads((DATA.parent/'armory/extra.json').read_bytes()):
        register(item['class_name'],item['name'])
    with ZipFile(DATA/'stock_fittings.zip') as archive:
        for name in ['weapons','shields','powerplants','coolers','quantumdrives','radars','missiles','mininglasers']:
            for item in json.loads(archive.read(name+'.json')):
                register(item.get('className'),item.get('i18n',{}).get('name'))
    out = {}
    for row in rows:
        if row.get('is_public') is not True:
            continue
        icon = row.get('icon') or ''
        if not re.fullmatch(r'/uploads/[\w./-]+\.(webp|png|jpg)',icon) or '..' in icon:
            icon = ''
        stem = re.sub(r'^\d+_[a-f0-9]+_', '', unquote(Path(icon).stem).lower())
        # Match complete suffixes, not other finishes beginning with a shorter class.
        ids = names[token(row.get('english_name'))]
        matches = [key for key in ids if stem.startswith(key+'_')]
        if stem in keys:
            cls = stem
        elif matches:
            cls = max(matches,key=len)
        else:
            cls = next(iter(ids)) if len(ids)==1 else None
        if not cls or (stem in keys and ids and cls not in ids):
            continue
        if icon and stem != cls and not stem.startswith(cls+'_'):
            icon = ''
        info = out.setdefault(cls,{})
        if icon:
            info['icon'] = icon
        cn=(row.get('chinese_name') or '').strip()
        if re.search('[一-鿿]',cn):
            info['cn']=cn
        for line in (row.get('description') or '').splitlines():
            if '：' not in line or not re.search(r'Lv\.\d|^(斯坦顿|派罗|尼克斯)[- /]',line):
                continue
            origin, title = map(str.strip,line.split('：',1))
            if origin and title:
                label = title+'\n'+origin.replace('Lv.', ' Lv.').strip()
                if label not in info.setdefault('missions',[]):
                    info['missions'].append(label)
        where=(row.get('purchase_location') or '').strip()
        if where and where!='-':
            info['shop']=where.replace(' · ',' / ')
    return {k:v for k,v in sorted(out.items()) if v}


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--cache',type=Path)
    args=parser.parse_args()
    rows=[item for src in ('weapon/list','weapon/attachments','barter/components')
          for item in collect(src,args.cache or CACHE,bool(args.cache))]
    index=compile_index(rows)
    if len(index)<300:
        raise ValueError('Too few matching items')
    print('Matched',len(index),'images',sum('icon' in v for v in index.values()),
          'mission items',sum('missions' in v for v in index.values()),
          'mission links',sum(len(v.get('missions',[])) for v in index.values()))
    (DATA/'star_guide.json').write_text(json.dumps(index,ensure_ascii=False,separators=(',',':')),'utf8')
