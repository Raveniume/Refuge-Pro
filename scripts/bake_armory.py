"""Index StarBreaker side views. Pass the output of render_armory.py and the matching Wiki weapon JSON.
Model measurements are in centimetres. They describe the assembled GLB rather than its cargo box.
"""
from pathlib import Path
import hashlib,json,shutil,sys

folder,table,out=map(Path,sys.argv[1:4])
out.mkdir(exist_ok=True,parents=True)
manifest=json.loads((folder/'manifest.json').read_text())
parents=json.loads((folder.parent/'arms/index.json').read_text())
index={}
for item in json.loads(table.read_text('utf8')):
    name=item['class_name'].lower()
    if name not in parents or name.endswith(('_test_inf_ammo','_reference')):continue
    key='lbco_pistol_energy_01' if name=='lbco_pistol_energy_cen01' else name
    row=manifest.get(key)
    if not row:continue
    source=row.get('alias',key)
    src=folder/(source+'.webp')
    image=hashlib.sha256(src.read_bytes()).hexdigest()[:16]
    shutil.copyfile(src,out/(image+'.webp'))
    by_name={p['name']:p for p in item['ports']}
    labels={}
    for slot,bone in [('optics_attach','sight_attachment'),('barrel_attach','barrel_attachment'),('underbarrel_attach','underbarrel_attachment')]:
        size=by_name.get(slot,{}).get('size')
        if size and size>0:labels[slot]=[size]+row['ports'].get(bone,[])
    w,h,l=row['span']
    gun=item.get('personal_weapon') or {}
    modes=gun.get('modes') or []
    rate=max((m.get('damage_per_second') or 0 for m in modes),default=0)
    data={'class':name,'family':'behr_rifle_ballistic_02_civilian' if name.startswith('behr_rifle_ballistic_02_civilian_') else parents[key],'image':image,'brand':item['manufacturer']['code'],
          'ratio':round(row['ratio'],5),'cm':[round(v*100,1) for v in (l,h,w)],
          'version':item['version'],'type':gun.get('type',''),'ports':labels,
          'baseView':source!=name,'dps':rate}
    index[item['uuid']]=data
(out/'index.json').write_text(json.dumps(index,separators=(',',':')),'utf8')
print(len(index),'items,',len(set(r['image'] for r in index.values())),'images')
