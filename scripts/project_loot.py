"""Project public LIVE loot tables into small location and class indexes. No site code runs."""
from collections import defaultdict
import json
from pathlib import Path
import sys
import re

work = Path(sys.argv[1])
assets = Path(__file__).resolve().parents[1]/'app/src/main/assets/data'
if '--fetch' in sys.argv:
    import requests
    for target in ('','shops.json','i18n/zh-CN.js','i18n/game.zh-CN.js'):
        r=requests.get('https://loot-verse.com/'+target,timeout=75)
        r.raise_for_status()
        (work/(Path(target).name or 'loot.html')).write_bytes(r.content)
payload=(work/'loot.html').read_text('utf8').split('const PACK = ',1)[1]
p=json.JSONDecoder().raw_decode(payload)[0]
ch=next(row for row in p['channels'] if row['id']=='LIVE')
data=ch['data']
shops=json.loads((work/'shops.json').read_bytes())
dictionary={}
for file in ['zh-CN.js','game.zh-CN.js']:
    raw=(work/file).read_text('utf8').split('I18N.add(',1)[1].split(',',1)[1]
    dictionary.update(json.JSONDecoder().raw_decode(raw)[0])
lookup={}
def plain(text):
    if isinstance(text,dict):
        s=text.get('t',text.get('g',''))
        for token,val in text.get('v',{}).items():
            s=s.replace('{'+token+'}',plain(val))
        return s
    return str(text)
def word(text):
    s=plain(text)
    if s not in lookup:
        cn=dictionary.get(s) or dictionary.get('g\x04'+s)
        lookup[s]=[len(lookup),cn if isinstance(cn,str) and cn!=s else '']
    return lookup[s][0]
def path(parts):
    return [word(t) for t in parts if t]
wiki=json.loads((assets/'wiki_directory.json').read_bytes())
interest={r.get('class_name','').lower() for rows in wiki.values() for r in rows}
interest.update(k for k in p['guids'] if k in p['ships'][ch['ships']]['drops'] or k in p['compGrade'])
interest.update(r['internalName'].lower() for r in json.loads((assets/'blueprints_live.json').read_bytes())['rows'])
items=defaultdict(dict)
for cls in sorted(interest.intersection(p['guids'])):
    guid=p['guids'][cls]
    rows=shops['items'].get(guid,[])
    if rows:
        items[cls]['shops']=[[str(tid),price]for tid,price,*_ in rows if price>0 and str(tid) in shops['terminals']]
    stat=p['stats'][ch['stats']].get(cls)
    if stat is not None:
        for _,group in p['statBlocks'][stat].get('g',[]):
            for _,val,*_ in group:
                if isinstance(val,dict) and len(val.get('fo',[]))==4:
                    raw=val['fo']
                    if raw[0]>raw[2]>=0 and raw[3]>raw[1]>=0:
                        items[cls]['falloff']=raw
    for src in ['ships','npcs']:
        t=p[src][ch[src]]
        entries=[]
        for row in t['drops'].get(cls,[]):
            who,n,group=row[:3] if src=='ships' else (row[0],row[2],row[3])
            entries.append([path(t[src][i] for i in who),n,group])
        if entries:items[cls][src]=entries
    if cls in items:items[cls]['uuid']=guid
def sources(key):
    table=p[key][ch[key]]
    return [[path(c[0]) for c in table['places']],
        [[r[0],word(r[1]),word(r[2]) if r[0]=='contract' and len(r)>2 and r[2] else -1,
          r[2] if r[0]=='ambient' and len(r)>2 and isinstance(r[2],int) else -1,
          table['guids'][table['ctxGuid'][i]] if table['ctxGuid'][i]>=0 else ''] for i,r in enumerate(table['ctx'])],
        table['sets']]
# Only locations with a verified preset and a real placement are counted.
locations=defaultdict(set)
for soc in data['socpaks']:
    for pi,ci,n in soc['s']:
        if n>0:locations[pi,ci].update(soc['l'])
spawns=defaultdict(set)
for pi,pr in enumerate(data['presets']):
    for ci,config in enumerate(pr['c']):
        places=locations[pi,ci]
        if not places:continue
        for e in config['e']:
            dist=data['dists'][e[2]]
            for pos in range(0,len(dist),2):
                cls=data['items'][dist[pos]][1]
                if cls not in interest:continue
                odds=data['fills'][e[6]][pos//2]/1000000 if e[6]>=0 else None
                if odds==0:continue
                if dist[pos+1]<=0:continue
                spawns[cls].add((pi*1000+ci,word(config['n']),odds))
for cls,rows in spawns.items():
    items[cls]['locations']=sorted(rows,key=lambda t:(t[0],t[1],-(t[2] or 0)))
    items[cls]['uuid']=p['guids'].get(cls,'')
out={'version':ch['version']+'-LIVE.'+ch['change'],'items':items,'terminals':{k:path(reversed(v)) for k,v in shops['terminals'].items()},
     'groups':{str(a*1000+b):sorted(v) for (a,b),v in locations.items() if v},'places':[path(row)for row in data['locs']],'ships':sources('ships'),'npcs':sources('npcs')}
out['words']=[[s,v] for s,(_,v) in lookup.items()]
assert len(out['items']['amrs_scattergun_s3']['ships'])==3
# Many finishes use the exact same set of container drop probabilities.
# Keep arrays in a shared table, preserving the full order and probabilities.
groups = {}
bundles = []
for item in items.values():
    if 'locations' not in item:
        continue
    locations = item.pop('locations')
    key = json.dumps(locations, separators=(',', ':'))
    if key not in groups:
        groups[key] = len(bundles)
        bundles.append(locations)
    item['locationSet'] = groups[key]
    assert bundles[item['locationSet']] == locations
out['locationSets'] = bundles
destination = (Path(sys.argv[sys.argv.index('--dest')+1]) if '--dest' in sys.argv else assets/'acquisition.json')
destination.write_text(json.dumps(out,ensure_ascii=False,separators=(',',':')),'utf8')
print(out['version'],len(items),len(spawns),sum('falloff' in r for r in items.values()),len(lookup))
