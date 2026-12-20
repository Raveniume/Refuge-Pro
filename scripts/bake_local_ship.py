"""Bake a user's StarBreaker GLB into the private Android assets. Requires NumPy and ModernGL.
Run starbreaker entity export <name> out.glb --no-interior --no-lights --materials colors --lod 1
then python scripts/bake_local_ship.py <holoview id> out.glb. Never stage the generated mesh.
"""
import argparse
import gzip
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
        assert not {'translation', 'rotation', 'scale'}.intersection(node)
        if 'matrix' in node:
            transform = transform @ np.array(node['matrix']).reshape(4, 4).T
        for child in node.get('children', []):
            visit(child, transform)
        if 'mesh' not in node or re.search('dmg|damage|^LG_|landing.gear', node.get('name', ''), re.I):
            return
        for part in g['meshes'][node['mesh']]['primitives']:
            material = g['materials'][part['material']].get('name', '').lower()
            if not re.search('_ext(erior)?_mtl_|^rsi_perseus_[a-z]_mtl_', material) or re.search('damage|proxy|decal|_rtt_', material):
                continue
            attr = part['attributes']
            idx, compact = np.unique(data(part['indices']).ravel(), return_inverse=True)
            pos = data(attr['POSITION'])[idx] @ transform[:3, :3].T + transform[:3, 3]
            normals = data(attr['NORMAL'])[idx] @ np.linalg.inv(transform[:3, :3])
            normals /= np.maximum(1e-8, np.linalg.norm(normals, axis=1, keepdims=True))
            color = next((color for key, color in PAINTS if re.search(key, material)), (67, 76, 87))
            if model in (7,8,9,10) and ('paint' in material or 'primary' in material):
                color = (210, 219, 230)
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
    ao = ambient_visibility(packed['pos'], normals, ix)
    packed['color'][:, :3] = np.rint(packed['color'][:, :3] * ao[:,None])
    blob = gzip.compress(struct.pack('<I', count) + packed.tobytes() + ix.tobytes(), 6, mtime=0)
    OUTPUT.mkdir(parents=True, exist_ok=True)
    (OUTPUT / f'{model}.mesh.gz').write_bytes(blob)
    print(file.name, count, len(ix)//3, span.round(2), len(blob))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('model', type=int)
    parser.add_argument('file', type=Path)
    args = parser.parse_args()
    bake(args.model, args.file)
