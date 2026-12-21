"""Bake a user's StarBreaker GLB into the private Android assets. Requires NumPy and ModernGL.
Run starbreaker entity export <name> out.glb --no-interior --no-lights --materials colors --lod 1
then python scripts/bake_local_ship.py <holoview id> out.glb. Never stage the generated mesh.
600i and 350r require the same model's decoded RSI flight hull under
qa/current/meshcheck (ModelReviewTest) and SciPy for material transfer.
"""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import re
import struct
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / 'app/build/generated/personalAssets/ships'
PAINTS = [
    ('glass|canopy', (24, 46, 68)), ('glow', (83, 201, 249)),
    ('accent', (51, 173, 211)), ('white', (227, 230, 235)),
    ('dark|black|heat|rubber', (40, 45, 53)), ('light|bare', (157, 164, 174)),
    ('grey|gray|metal', (99, 108, 122)), ('trim|greeble', (46, 54, 61)),
]


def repair_normals(p, triangles, authored):
    # Preserve the authored bevels. Use the incident surface to repair zero and
    # reversed normals, and weld nearly parallel normals on split UV boundaries.
    tri = triangles.reshape(-1, 3)
    a, b, c = (p[tri[:, i]] for i in range(3))
    face = np.cross(b-a, c-a)
    acc = np.zeros_like(p)
    for i in range(3):
        np.add.at(acc, tri[:, i], face)
    lengths = np.linalg.norm(acc, axis=1)
    acc /= np.maximum(1e-12, lengths[:, None])
    valid = np.linalg.norm(authored, axis=1) > .1
    normal = np.where(valid[:, None], authored, acc)
    aligned = np.sum(normal * acc, axis=1)
    reverse = aligned < -.8
    normal[reverse] *= -1
    # No smoothing between dissimilar face directions.
    _, ids = np.unique(np.concatenate((np.round(p*1e6), np.round(normal*5)), axis=1),
                       axis=0, return_inverse=True)
    ids = ids.ravel()
    total = np.stack([np.bincount(ids, w) for w in normal.T], axis=1)[ids]
    return total / np.maximum(1e-9, np.linalg.norm(total, axis=1, keepdims=True))


def ambient_visibility(p, normals, triangles):
    """Bake cosine-weighted ambient visibility from orthographic depth maps."""
    import moderngl
    size = 1536
    ctx = moderngl.create_standalone_context()
    ctx.enable(moderngl.DEPTH_TEST)
    prog = ctx.program(vertex_shader="""#version 330
        in vec3 point;
        uniform mat3 basis;
        void main(){gl_Position=vec4(basis*point,1.0);}
    """, fragment_shader="""#version 330
        out vec4 color;
        void main(){color=vec4(gl_FragCoord.zzz,1.);}
    """)
    fb = ctx.simple_framebuffer((size, size), components=1, dtype='f4')
    fb.use()
    va = ctx.vertex_array(prog, [(ctx.buffer(p.astype('f4')), '3f', 'point')], ctx.buffer(triangles))
    sky = np.zeros(len(p))
    total = np.zeros(len(p))
    for i in range(24):
        z = (i+.5)/12-1
        radius = (1-z*z)**.5
        sun = np.array([radius*np.cos(i*2.39996), radius*np.sin(i*2.39996), z])
        x = np.cross(sun, [0,0,1])
        x /= np.linalg.norm(x)
        matrix = 1.18*np.array([x,np.cross(x,sun),-sun])
        prog['basis'].write(matrix.T.astype('f4').tobytes())
        fb.clear(1,1,1,1)
        va.render()
        depth = np.frombuffer(fb.read(components=1,dtype='f4'),np.float32).reshape(size,size)
        light = np.maximum(normals@sun,0)
        total += light
        uv = p@matrix.T*.5+.5
        u,v = (uv[:, :2]*size).astype(int).clip(0,size-1).T
        sky += light * (uv[:,2] < depth[v,u]+.0014)
    ctx.release()
    return .62+.38*sky/np.maximum(.1,total)


def exterior_part(model, name, material):
    """Decide per mesh, keeping closed doors independent of deployed skeletons."""
    if re.search('dmg|damage|^lg_|^bone_lg_|landing[ _]?gear',name,re.I) and not re.search(
            'landing[ _]?gear_(?:door|bay|housing|internals)',name,re.I):
        return False
    if not material and model in (7, 8, 9, 10):
        # These detachable hull parts have no bound material in color-only exports.
        return bool(re.fullmatch(
            r'(?:300i|315p|325a|350r)_intake|300i_thruster_(?:main|retro_left|retro_right|mav_joint)'
            r'|300i_rear_cargo_cover|cargo_platform(?:_rear|_ramp)?|350r_(?:tail_winglets|wing_winglet)_(?:left|right)',
            name, re.I))
    return bool(re.search('_ext(erior)?_mtl_|^rsi_perseus_[a-z]_mtl_',material)
                and not re.search('damage|proxy|decal|_rtt_',material))


def flight_shell(model, source, source_indices):
    # The 600i gear doors are bound to the deployed skeleton. The 350r's
    # nozzles are in bind pose too. Use the assembled in-flight surface, never
    # delete random geometry below a height or borrow a sibling's mesh.
    from scipy.spatial import cKDTree
    index = json.loads((ROOT/'app/src/main/assets/data/holoviews.json').read_bytes())
    uri = next(m['url'] for m in index['models'] if m['id'] == model)
    key = hashlib.sha256(uri.encode()).hexdigest()[:18]
    raw = (ROOT/f'qa/current/meshcheck/{key}.bin').read_bytes()
    count, = struct.unpack_from('<I', raw)
    hull = np.frombuffer(raw, source.dtype, count, 4).copy()
    ix = np.frombuffer(raw, '<u4', offset=4+20*count)
    assert len(ix)%3 == 0 and ix.max() < count and np.isfinite(hull['pos']).all()
    # Match in hull coordinates. Reject distant and opposing surfaces at
    # bay closures, so an internal material cannot bleed through an outer skin.
    ref = source['pos'].astype(float)
    dst = hull['pos'].astype(float)
    delta = .5*(np.ptp(ref,axis=0)-np.ptp(dst,axis=0))
    assert np.max(np.abs(delta)) < .01
    # Register rig origins from the shared exterior. A small deployed part can
    # shift the bounds, so the centres need not be identical.
    control = dst[::12].copy()
    tree = cKDTree(ref)
    candidates = (np.zeros(3), [0,delta[1],0], [0,-delta[1],0])
    offset = min(candidates, key=lambda v: np.median(tree.query(control+v,workers=4)[0]))
    offset = np.array(offset)
    for _ in range(8):
        err, ids = tree.query(control+offset,workers=4)
        inliers = err <= np.quantile(err,.6)
        offset = np.median((ref[ids]-control)[inliers],axis=0)
    dst += offset
    # Sample large, sparsely tessellated panels over their areas. Looking
    # only at vertices would leave stripes in the middle of glass and paint.
    tri = source_indices.reshape(-1,3)
    a,b,c = (ref[tri[:,k]] for k in range(3))
    areas = np.linalg.norm(np.cross(b-a,c-a),axis=1)
    rng = np.random.default_rng(42)
    sample = tri[rng.choice(len(tri),size=290000,p=areas/areas.sum())]
    weights = rng.dirichlet(np.ones(3),size=len(sample))
    def sample_points(values):
        return np.einsum('ij,ijk->ik',weights,values[sample])
    tree = cKDTree(np.vstack((ref,sample_points(ref))))
    n = source['normal'][:,:3].astype(float)
    normal = np.vstack((n,sample_points(n)))
    color = np.vstack((source['color'][:,:3],source['color'][sample[:,0],:3])).astype(float)
    base = np.array([210,218,227] if model in (140,141) else [89,99,113])
    for start in range(0,count,50000):
        block = slice(start,start+50000)
        dist, near = tree.query(dst[block], k=5,workers=4)
        align = np.sum(hull['normal'][block,None,:3]*normal[near],axis=2)/(127**2)
        score = dist+.004*(1-np.clip(np.abs(align),0,1))
        weights = 1/(.0004+score)**2
        tint = np.einsum('ij,ijk->ik',weights,color[near])/weights.sum(axis=1,keepdims=True)
        fade = np.clip((.016-score.min(axis=1))/.009,0,1)
        if model in (140,141):
            # The flight shell has closed gear panels where the posed donor
            # contains dark internals. Do not paint their silhouette through
            # the underside. Bake occlusion from the closed geometry below.
            height = hull['pos'][block,1]
            fade *= np.clip((height+.055)/.055,0,1)
        hull['color'][block,:3] = np.rint(base + fade[:,None]*(tint-base))
    hull['color'][:,3] = 255
    print('flight shell',model,len(ix)//3,'alignment',offset.round(5))
    return hull, ix


def glass_faces(raw):
    """Match the reserved glass paint after AO only. Unmarked dark grey stays opaque."""
    count, = struct.unpack_from('<I', raw)
    color = np.frombuffer(raw, 'u1', 20 * count, offset=4).reshape(-1, 20)[:, 16:19].astype(float)
    pane = (np.abs(color - color[:, 2:3] * np.array([24, 46, 68]) / 68) < 2.1).all(axis=1)
    pane &= (color[:, 2] > 40) & (color[:, 2] < 71)
    tris = np.frombuffer(raw, '<u4', offset=4 + count * 20).reshape(-1, 3)
    return np.flatnonzero(pane[tris].all(axis=1)).astype('<u4')


def bake(model, file):
    raw = file.read_bytes()
    assert raw[:4] == b'glTF'
    size, = struct.unpack_from('<I', raw, 12)
    g = json.loads(raw[20:20 + size])
    blocks = []
    indices = []
    count = 0

    def data(index):
        a = g['accessors'][index]
        view = g['bufferViews'][a['bufferView']]
        fmt = {5126: '<f4', 5123: '<u2', 5125: '<u4', 5121: 'u1'}[a['componentType']]
        stride = {'SCALAR': 1, 'VEC3': 3}[a['type']]
        offset = size + 28 + view.get('byteOffset', 0) + a.get('byteOffset', 0)
        assert 'byteStride' not in view
        return np.frombuffer(raw, fmt, a['count'] * stride, offset).reshape(-1, stride)

    def visit(index, transform):
        nonlocal count
        node = g['nodes'][index]
        # Some barrel children inherit a hull material from the gimbal.
        # Skip the complete detachable weapon, including such children.
        if node.get('name', '').lower().startswith('klwe_laserrepeater_'):
            return
        assert not {'translation', 'rotation', 'scale'}.intersection(node)
        if 'matrix' in node:
            transform = transform @ np.array(node['matrix']).reshape(4, 4).T
        for child in node.get('children', []):
            visit(child, transform)
        if 'mesh' not in node:
            return
        for part in g['meshes'][node['mesh']]['primitives']:
            material = g['materials'][part['material']].get('name', '').lower()
            if not exterior_part(model, node.get('name', ''), material):
                continue
            attr = part['attributes']
            idx, compact = np.unique(data(part['indices']).ravel(), return_inverse=True)
            pos = data(attr['POSITION'])[idx] @ transform[:3, :3].T + transform[:3, 3]
            normals = data(attr['NORMAL'])[idx] @ np.linalg.inv(transform[:3, :3])
            normals /= np.maximum(1e-8, np.linalg.norm(normals, axis=1, keepdims=True))
            color = next((color for key, color in PAINTS if re.search(key, material)), (67, 76, 87))
            if model in (7,8,9,10) and ('paint' in material or 'primary' in material):
                color = (210, 219, 230)
            if not material and model in (7,8,9,10) and 'thruster' not in node['name'].lower():
                color = (122,137,153) if model != 9 else (75,84,99)
            if model == 315 and 'tertiary' in material:
                color = (232, 112, 24)
            blocks.append((pos, normals, color))
            indices.append(compact.ravel() + count)
            count += len(idx)

    for node in g['scenes'][g.get('scene', 0)]['nodes']:
        visit(node, np.eye(4))
    assert 3 <= count <= 850000
    points = np.concatenate([v for v, _, _ in blocks])
    span = np.ptp(points, axis=0)
    assert np.isfinite(span).all() and min(span) > 0
    packed = np.zeros(count, dtype=[('pos', '<f4', 3), ('normal', 'i1', 4), ('color', 'u1', 4)])
    packed['pos'] = (points - points.min(axis=0) - span/2) / span.max()
    ix = np.concatenate(indices).astype('<u4')
    normals = repair_normals(packed['pos'].astype(float),ix,np.concatenate([n for _,n,_ in blocks]))
    packed['normal'][:, :3] = np.rint(normals * 127)
    start = 0
    for v, _, color in blocks:
        packed['color'][start:start+len(v)] = (*color, 255)
        start += len(v)
    if model in (10,140,141):
        packed, ix = flight_shell(model, packed, ix)
        count = len(packed)
        normals = packed['normal'][:,:3].astype(float) / 127.0
    ao = ambient_visibility(packed['pos'], normals, ix)
    packed['color'][:, :3] = np.rint(packed['color'][:, :3] * ao[:,None])
    blob = gzip.compress(struct.pack('<I', count) + packed.tobytes() + ix.tobytes(), 6, mtime=0)
    OUTPUT.mkdir(parents=True, exist_ok=True)
    (OUTPUT / f'{model}.mesh.gz').write_bytes(blob)
    (OUTPUT / f'{model}.panes').write_bytes(glass_faces(gzip.decompress(blob)).tobytes())
    print(file.name, count, len(ix)//3, span.round(2), len(blob))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('model', type=int)
    parser.add_argument('file', type=Path)
    args = parser.parse_args()
    bake(args.model, args.file)
