"""Create the personal weapon supplement and per-mode ballistics from StarBreaker query files.
Run sb4 dcb query EntityClassDefinition --filter '*_rifle_*' and the other personal
weapon classes into dcb-*.txt. Save sb4 dcb query AmmoParams to ammo.log.
Usage: python scripts/build_fps.py <work> <wiki weapons.json> <render workspace>
"""
from pathlib import Path
import sys,json,re,math
root=Path(__file__).resolve().parents[1]
w,table,render=map(Path,sys.argv[1:4])
assets=root/'app/src/main/assets'
d=assets/'data'
version='5.0.0-LIVE.13486822'
def read(file):
    return json.loads(file.read_bytes())
def save(file,value):
    file.write_text(json.dumps(value,ensure_ascii=False,separators=(',',':')),'utf8')
def records(file):
    decoder=json.JSONDecoder()
    s=file.read_text("utf8")
    i=0
    while i<len(s):
        row,i=decoder.raw_decode(s,i)
        i=re.compile(r'\s*').match(s,i).end()
        yield row['_RecordName_'].split('.')[-1].lower(),row

items={n:v for file in w.glob('dcb-*.txt') for n,v in records(file)}
ammo={n:v['_RecordValue_'] for n,v in records(w/'ammo.log')}
wiki=read(table)
links=read(render/'index.json')
def component(name,kind):
    return next((c for c in items.get(name,{}).get('_RecordValue_',{}).get('Components',[]) if c['_Type_']==kind),{})
def key(ref):
    return Path(ref or '').stem.lower()

# The public Wiki snapshot predates these families. Match the available
# LIVE recipe class to DataCore, never a substring of the localized title.
families={
 'asad_rifle_energy_01':('ASD','Associated Science and Development','Assault Rifle','K2 型步枪'),
 'ksar_lmg_energy_01':('KSAR','Kastak Arms','Light Machine Gun','裁决轻机枪'),
 'ksar_pistol_energy_01':('KSAR','Kastak Arms','Pistol','恶徒手枪')}
names={x['internalName']:x['blueprintName'] for x in read(d/'blueprints_live.json')['rows']}
paints={'Adder Camo':'蝰蛇迷彩','Copse Camo':'树林迷彩','Urban Camo':'城市迷彩','Dire Camo':'凛厉迷彩','Metallic Gray':'金属灰','Red and Black':'红与黑','Dark Gray':'深灰','Dark Matter':'暗物质','Derivation':'衍生','Memoir':'回忆','Rancor':'怨怒','Barricade':'路障','Esquire':'绅士','Goodnite':'晚安','Primetime':'黄金时段'}
extra=[]
for base,(brand,maker,kind,zh) in families.items():
    for name in sorted(items):
        if name!=base and not name.startswith(base+'_'):continue
        if not component(name,'SCItemWeaponComponentParams'):continue
        title=names.get(name)
        if not title:continue
        row=items[name]
        info=component(name,'SAttachableComponentParams')['AttachDef']
        ports=component(name,'SItemPortContainerComponentParams')['Ports']
        skin=re.search('"([^"]+)"',title)
        cn=zh if not skin else zh+'「'+paints.get(skin[1],skin[1])+'」'
        item=dict(uuid=row['_RecordId_'],name=title,cn=cn,class_name=name,size=info['Size'],sub_type=info['SubType'],
                  type='WeaponPersonal',manufacturer=dict(name=maker,code=brand),version=version,
                  personal_weapon=dict(type=kind),ports=[dict(name=v['Name'],size=v['MaxSize']) for v in ports])
        extra.append(item)
        wiki=[x for x in wiki if x['uuid']!=item['uuid']]
        wiki.append(item)
        links[name]=base
save(render/'index.json',links)
save(w/'enhanced.json',wiki)
save(assets/'armory/extra.json',extra)
print('Added families',len(extra))

def direct(data):
    # Distortion and stun aren't damage to the same health pool.
    return sum(data.get(t,0) for t in ['DamageEnergy','DamagePhysical','DamageThermal','DamageBiochemical'])

def shot(action,mag,charge=None):
    mode=action['_Type_'].removeprefix('SWeaponActionFire').removesuffix('Params')
    if mode=='Beam':
        amount=direct(action.get('damagePerSecond',{}))
        start=action.get('fullDamageRange',0)
        end=action.get('zeroDamageRange',0)
        if not amount or end<=0:return
        return dict(kind='beam',damage=amount,reach=end,heat=action.get('heatPerSecond',0),
                    curve=[amount,start,0,end] if start<end else [])
    if mode not in ['Single','Rapid','Burst']:return
    launch=action.get('launchParams') or {}
    projectile='secondaryAmmoParamsRecord' if launch.get('projectileType')=='Secondary' else 'ammoParamsRecord'
    bullet=ammo.get(key(mag.get(projectile)),{})
    params=bullet.get('projectileParams',{})
    damage=params.get('damage',{})
    if direct(damage)<=0 or not action.get('fireRate'):return
    mult=(charge or {}).get('maxChargeModifier',{})
    pellets=launch.get('pelletCount',1)
    scale=pellets*launch.get('damageMultiplier',1)*mult.get('damageMultiplier',1)
    amount=round(direct(damage)*scale,5)
    reach=bullet.get('speed',0)*mult.get('projectileSpeedMultiplier',1)*bullet.get('lifetime',0)
    entry=dict(kind=mode.lower(),damage=amount,rpm=action['fireRate'],
               cost=launch.get('ammoCost',1)*mult.get('ammoCostMultiplier',1),
               pellets=pellets,reach=round(reach,2),heat=action.get('heatPerShot',0),
               heatCost=launch.get('heatCost',0))
    if entry['heatCost']>0:entry['kind']='discharge'
    if action.get('shotCount',0)>1:entry.update(burst=action['shotCount'],pause=action.get('cooldownTime',0))
    if charge:entry.update(kind='charge',charge=charge.get('chargeTime',0))
    drop=params.get('damageDropParams',{})
    channels=[n for n in ('DamageEnergy','DamagePhysical','DamageThermal') if damage.get(n,0)>0]
    if len(channels)==1:
        field=channels[0]
        rate=drop.get('damageDropPerMeter',{}).get(field,0)
        minimum=drop.get('damageDropMinDamage',{}).get(field,0)
        start=drop.get('damageDropMinDistance',{}).get(field,0)
        if rate>0 and damage[field]>minimum>=0 and reach>start:
            end=min(reach,start+(damage[field]-minimum)/rate)
            floor=max(minimum,damage[field]-(end-start)*rate)
            entry['curve']=[amount,start,round(floor*scale,5),round(end,3)]
    return {k:v for k,v in entry.items() if v}

def modes(name):
    weapon=component(name,'SCItemWeaponComponentParams')
    mag=component(key(weapon.get('ammoContainerRecord')),'SAmmoContainerComponentParams')
    found=[]
    def visit(act,threshold=None):
        if not act:return
        if act.get('weaponActions') and act['_Type_']=='SWeaponActionParallelParams':
            # Tripledown fires three identical barrels in the same frame.
            shots=[shot(a,mag) for a in act['weaponActions']]
            if shots[0] and all(a==shots[0] for a in shots):
                unit=shots[0]
                for field in ('damage','cost','pellets'):
                    unit[field]*=len(shots)
                if 'curve' in unit:
                    unit['curve'][0]*=len(shots)
                    unit['curve'][2]*=len(shots)
                unit.update(capacity=mag.get('maxAmmoCount',0))
                found.append(unit)
            return
        if 'sequenceEntries' in act:
            entries=act['sequenceEntries']
            if not entries:return
            stages=[shot(e['weaponAction'],mag) for e in entries]
            # Killshot cycles between a ballistic and a laser round. Its
            # sequence clock overrides both individual launcher fire rates.
            if (len(entries)==2 and all(stages) and stages[0]!=stages[1]
                    and act.get('mode')=='Looping' and all(e['unit']=='RPM'
                    and e['delay']==entries[0]['delay'] and e['repetitions']==1 for e in entries)):
                first,second=stages
                first.update(kind='alternating',alternate=second,rpm=entries[0]['delay'],
                             capacity=mag.get('maxAmmoCount',0))
                found.append(first)
            elif all(s==stages[0] for s in stages):
                # Alternating muzzles can share one ballistic profile.
                prev=len(found)
                visit(entries[0]['weaponAction'],threshold)
                if len(entries)>1 and len(found)>prev:
                    found[-1]['sequence']=len(entries)
                    if act.get('name')=='Burst':found[-1]['kind']='burst'
                    if act.get('name')=='Burst' and not found[-1].get('burst'):
                        found[-1]['burst']=len(entries)
            return
        if 'defaultWeaponAction' in act:
            prev=len(found)
            visit(act['defaultWeaponAction'])
            for sub in act['conditionalWeaponActions']:
                condition=sub.get('condition') or {}
                cmp=condition.get('comparer',{})
                if condition.get('_Type_')!='SWeaponConditionHeatLevel':continue
                heat=cmp.get('value',0)*100
                if len(found)>prev and found[-1].get('heat') and not found[-1].get('heatCost') and heat>0:
                    shots=heat/found[-1]['heat']
                    found[-1].update(switch=math.floor(shots)+1 if cmp['mode']=='Greater' else math.ceil(shots))
                visit(sub.get('weaponAction'),heat)
            return
        charge=act if 'maxChargeModifier' in act else None
        mode=shot(act['weaponAction'] if charge else act,mag,charge)
        if not mode:return
        if threshold:mode['threshold']=round(threshold,3)
        if mag.get('maxAmmoCount',0)>0:mode['capacity']=mag['maxAmmoCount']
        if mode not in found:found.append(mode)
    for act in weapon.get('fireActions',[]):visit(act)
    return found

groups={}
for item in wiki:
    name=item['class_name'].lower()
    if name not in links or name.endswith(('_reference','_test_inf_ammo')):continue
    if items.get(name,{}).get('_RecordId_')!=item['uuid']:continue
    rows=modes(name)
    if rows:groups[item['uuid']]=rows
save(assets/'armory/modes.json',dict(build=version,weapons=groups))
print('Weapon modes',len(groups),sum(map(len,groups.values())))
for item in wiki:
    name=item['class_name'].lower()
    if links.get(name)==name and item['uuid'] not in groups:print('no reliable direct damage:',name)

# Preserve the photographed item identity. An alias used for the dimension
# render must never double as another paint's gallery photo.
if len(sys.argv)>4:
    import hashlib
    from PIL import Image
    inv=Path(sys.argv[4])
    target=root/'flutter_chrome/assets/inventory'
    target.mkdir(parents=True,exist_ok=True)
    photos={}
    outputs=[]
    for plan in read(d/'blueprints_live.json')['rows']:
        # The image path is the crafted item's UUID, not the blueprint GUID.
        uuid=Path((plan.get('thumbnailUrlHd') or '').split('?')[0]).stem.lower()
        if re.fullmatch(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}',uuid):
            outputs.append(dict(uuid=uuid,class_name=plan['internalName']))
    for item in wiki+outputs:
        if item['uuid'] in photos:continue
        name=item['class_name'].lower()
        path=inv/(name+'.webp')
        if not path.is_file():continue
        stamp=hashlib.sha256(path.read_bytes()).hexdigest()[:16]
        output=target/(stamp+'.webp')
        pic=Image.open(path).convert('RGBA')
        pic.thumbnail((512,512),Image.Resampling.LANCZOS)
        pic.save(output,quality=84,method=5)
        photos[item['uuid']]=stamp
    save(assets/'armory/photos.json',photos)
    print(len(photos),'items',len(set(photos.values())),'images')
