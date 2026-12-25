"""Build compact offline reference tables from public API pages (see docs/ASSET_SOURCES.md)."""
from pathlib import Path
import json
import re
import sys

root = Path(__file__).resolve().parents[1]
assets = root / 'app/src/main/assets/data'
cache = Path(sys.argv[1])


def read(name):
    return json.loads((cache / (name + '.json')).read_bytes())


def write(name,data):
    payload = json.dumps(data,ensure_ascii=False,separators=(',',':'))
    (assets / (name + '.json')).write_text(payload,encoding='utf8')
    print(name,len(payload))


def retain(row,keys):
    return {k: row[k] for k in keys if k in row and row[k] is not None}


source,lang,bps = read('missions'),read('language'),read('blueprints')
version = source['version']
(assets / 'reference_build.txt').write_text(version,encoding='ascii')
assert version.lower() == lang['version'].lower() and version.lower().split('-live.')[0] == bps['version']
reader = root / 'app/src/main/java/com/refuge/next/data/MissionSnapshotReader.kt'
keys = re.findall('"([A-Za-z]+)"', reader.read_text(encoding='utf8').split('contractFields = setOf(')[1].split(')')[0])
rows = [retain(row,keys) for row in source['contracts']]
assert len(rows) > 1000 and len(bps['rows']) > 1000
game = retain(source,['version','blueprintPools','locationPools'])
game['contracts'] = rows
texts = set(re.findall(r'"@?([^" ]+)"',json.dumps(game)))
translations = {k:v for k,v in lang['keys'].items() if k in texts}
write('missions_live',{'game':game,'language':{'version':lang['version'],'keys':translations}})
fields = 'id recordGuid internalName blueprintName blueprintNameCn categoryName isReward rewardMissionCount craftTimeSeconds thumbnailUrl thumbnailUrlHd'.split()
write('blueprints_live',{'version':bps['version'],'rows':[retain(row,fields) for row in bps['rows']]})
wiki = {}
groups = ['vehicles','vehicle-weapons','weapons','weapon-attachments','Shield','Cooler','PowerPlant','QuantumDrive']
for k in groups:
    records = [v for f in sorted(cache.glob('fleet480*.json')) for v in json.loads(f.read_bytes())['data']] if k=='vehicles' else read(k)
    # Do not embed port trees, expanded parts or raw image galleries in a list snapshot.
    allowed = ('uuid id name slug version class_name manufacturer manufacturer_name game_name type sub_type classification_label '
               'type_label class grade size size_class role career dimension mass mass_total cargo_capacity health shield_hp '
               'is_gravlev is_spaceship shield speed grade filter_attributes vehicle_weapon power_plant cooler quantum_drive '
               'personal_weapon msrp warbond_price').split()
    def project(row):
        item=retain(row,allowed)
        images=row.get('images') or {}
        if isinstance(images,dict):
            item['images']=images
        elif isinstance(images,list):
            item['images']=images[:2]
        if isinstance(row.get('uex_prices'),dict):
            item['uex_prices']={'purchase':[retain(offer,['price_buy','terminal_name','game_version','date_updated','starmap_location'])
                                            for offer in row['uex_prices'].get('purchase') or []]}
        return item
    wiki[k] = [project(row) for row in records]
    assert wiki[k] and len({row['version'] for row in wiki[k]})==1
write('wiki_directory',wiki)
