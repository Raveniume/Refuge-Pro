"""Generate per-vehicle, packed cargo geometry. All coordinates in SCU cells.

Use only the official (secured) compartments of the MIT-licensed sc-cargo.space
data. Check total capacity against Wiki and the box mixes against Fros D5.0.
"""
from collections import Counter
import itertools
from pathlib import Path
import json
import zipfile
import requests

REVISION = '1a09a8e32a105fe0ea65c24b8319a006b3b74ffe'
ROOT = Path(__file__).resolve().parents[1]
ALIASES = {
    'hammerhead_gs': 'hammerhead', 'c8_pisces': 'c8_pisces',
    'c8x_pisces_expedition': 'c8x_pisces', 'hornet_f7c_mk2': 'f7c_hornet_2',
    'csv_cargo': 'csv_sm', 'mpuv': 'mpuv_c', 'mpuv_1t': 'mpuv_t',
    'spirit_c1': 'c1_spirit', 'star_runner': 'msr', '890jump': '890',
    'starlifter_a2': 'a2_herc', 'starlifter_m2': 'm2_herc', 'starlifter_c2': 'c2_herc',
    'reliant': 'reliant_kore', 'aurora_mk2': 'aurora_2',
    'constellation_mk5_centaurus': 'centaurus',
    'galaxy': 'galaxy_base', 'galaxy_temp_medical': 'galaxy_medical',
    'galaxy_temp_cargo': 'galaxy_cargo', 'utv': 'utv',
}
# Ship-specific packing conventions in Cargo Grid Reference Guide 5.0.
# Each value is an expected count, never an input to the volume calculation.
REFERENCE = {
    'mpuv_c': {2:2}, 'mpuv_t': {16:1}, 'galaxy_cargo': {16:4, 32:19,24:2,4:18},
    'fortune': {4:3,2:2}, 'caterpillar': {24:16,16:3,4:4,2:56,1:16},
    'carrack': {16:24, 8:6, 2:12}, 'railen': {32:20}, 'c2_herc': {32:20, 2:28},
    'm2_herc': {32:10, 4:40, 2:21}, 'a2_herc': {32:6, 24:1},
    '600i': {2:20, 1:4}, '600i_touring': {2:8, 1:4}, '400i': {24:1, 2:8, 1:2},
    'm80': {2:1}, 'perseus': {32:3}, 'raft': {32:6}, 'moth': {24:8,16:2},
    'polaris': {32:12,24:8}, 'taurus': {32:2,24:2,4:14,2:3},
    'ironclad': {32:54,24:18,2:20}, 'ironclad_assault': {32:36,24:12},
    'hull_c': {32:144}, 'centaurus': {32:6,24:2}, 'idris_m': {16:80,2:22,1:2},
    'idris_p': {16:80,2:46,1:2}, 'reclaimer': {16:10,8:8,4:8,2:72,1:20},
    'starfarer': {24:4,16:4,8:2,4:10,2:35,1:5}, 'starlancer_max': {32:6,4:8},
    'msr': {24:3,4:9,2:2,1:2}, 'freelancer_max': {32:2,4:8,2:12},
    'andromeda': {32:2,4:8}, 'asgard': {32:4,2:24,1:4},
}
SIZES = [(2,8,2),(2,6,2),(2,4,2),(2,2,2),(2,2,1),(1,2,1),(1,1,1)]


def source():
    cache = ROOT / 'qa/current/coords480.zip'
    if not cache.is_file():
        r = requests.get(f'https://codeload.github.com/sccargospace/sc-cargo.space/zip/{REVISION}',timeout=60)
        r.raise_for_status()
        cache.parent.mkdir(parents=True, exist_ok=True)
        cache.write_bytes(r.content)
    with zipfile.ZipFile(cache) as data:
        assert data.comment.decode() == REVISION
        license_dir = ROOT / 'app/src/main/assets/notices'
        license_dir.mkdir(exist_ok=True)
        (license_dir/'sc-cargo.space.txt').write_bytes(data.read(next(n for n in data.namelist() if n.endswith('/LICENSE'))))
        return {Path(n).stem:json.loads(data.read(n))['official'] for n in data.namelist()
                if '/grids/' in n and n.endswith('.json')}


def layout_key(name, layouts):
    bare = name.split('_',1)[-1].replace('aurora_gs_', 'aurora_').replace('zeus_', 'zues_')
    if bare.startswith('constellation_') and 'centaurus' not in bare:
        bare = bare.split('_')[1]
    matches = [k for k in set(layouts) | set(ALIASES) if bare == k or bare.startswith(k+'_')]
    if not matches:
        return None
    key = max(matches,key=len)
    return ALIASES.get(key,key)


def occupied(box):
    return itertools.product(*(range(a,a+b) for a,b in zip(box[:3],box[3:])))


def pack(grid, limit, cross):
    """Tile a single compartment with long axes horizontal, largest boxes first."""
    x,z,y,w,l,h = grid
    free = set(occupied(grid))
    for a,b,c in SIZES:
        volume = a*b*c
        if volume>limit:
            continue
        rotations = [(a,b),(b,a)]
        if cross:
            rotations.reverse()
        for u,v in dict.fromkeys(rotations):
            if w<u or l<v or h<c:
                continue
            for j in range(y,y+h-c+1):
                for k in range(z,z+l-v+1):
                    for i in range(x,x+w-u+1):
                        if (i,k,j) not in free:
                            continue
                        box = (i,k,j,u,v,c)
                        if all(point in free for point in occupied(box)):
                            free.difference_update(occupied(box))
                            yield box
    assert not free


def compartments(key, layout):
    if key=='mpuv_c':
        return [((0,0,0,1,2,2),2,False)]
    if key=='fortune':
        # The two outboard racks mount the thin four-unit crate on its side.
        return [((0,0,0,1,3,2),4,False),((5,0,0,1,3,2),4,False),((2,6,0,2,2,1),4,False)]
    bays = []
    for group in layout['groups']:
        for g in group['grids']:
            x,z,y = g['x']+group['x'], g['z']+group['z'], g['y']
            w,l,h = g['width'], g['length'], g['height']
            limit = g.get('maxSize',32)
            cross = g.get('preferHorizontal',False)
            if key in ('c2_herc','m2_herc'):
                z = 25-z-l
            if key in ('railen','starlancer_max'):
                z = 18-z-l if key=='railen' else 27-z-l
            if key=='caterpillar' and w==5 and l==6:
                limit, cross = 16, True
            if key in ('moth','salvation','vulture'):
                limit = 32
            if key in ('c8_pisces','c8x_pisces','cutter','syulen'):
                limit = 1
            if key=='ironclad' and w==2:
                if x < 15:
                    continue
                limit = 2
            if key=='vulture' and w==1:
                continue
            if key in ('perseus','raft'):
                cross = True
            if key=='a2_herc' and l==18:
                bays.append(((x,z,y,w,16,h),32,False))
                z,l,cross=z+16,2,True
            bays.append(((round(x),round(z),round(y),w,l,h),limit,cross))
    return bays


def attach(vehicles):
    layouts = source()
    reviewed = {}
    for name,row in vehicles.items():
        key = layout_key(name,layouts)
        raw = row.pop('grids')
        capacity = sum(l*w*h for l,w,h,_ in raw)
        if not capacity:
            continue
        if key in ('mpuv_c','galaxy_cargo'):
            # These two legacy Wiki capacities predate 5.0. Use the reviewed live layout.
            capacity = {'mpuv_c':4,'galaxy_cargo':792}[key]
        if key and key in layouts:
            bays = compartments(key,layouts[key])
        elif len(raw)==1:
            l,w,h,limit = raw[0]
            bays = [((0,0,0,w,l,h),limit or 32,False)]
        else:
            raise ValueError(f'No coordinates for {name}')
        allowed = set()
        boxes = []
        for grid,limit,cross in bays:
            assert all(int(x)==x for x in grid), (key,grid)
            grid = tuple(map(int,grid))
            assert allowed.isdisjoint(occupied(grid)),(key,grid)
            allowed.update(occupied(grid))
            if key=='fortune' and grid[3]==1:
                x,z,y=grid[:3]
                boxes.extend([(x,z,y,1,2,2),(x,z+2,y,1,1,2)])
            else:
                for x,z,y,w,l,h in pack(grid,limit,cross):
                    if key in ('c2_herc','m2_herc'):
                        z = grid[1]+grid[4]-(z-grid[1])-l
                    boxes.append((x,z,y,w,l,h))
        mix = Counter(w*l*h for _,_,_,w,l,h in boxes)
        if len(allowed)!=capacity:
            raise ValueError((name,capacity,len(allowed)))
        for box in boxes:
            for cell in occupied(box):
                allowed.remove(cell)
        assert not allowed
        row.update(boxes=boxes,capacity=capacity)
        reviewed[key]=mix
    for key,expected in REFERENCE.items():
        if reviewed.get(key)!=expected:
            raise ValueError((key,reviewed.get(key),expected))
    return reviewed
