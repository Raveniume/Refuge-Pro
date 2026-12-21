"""Local geometry review. Requires NumPy, Pillow and ModernGL.
Run ModelReviewTest on the cached public CTMs first. Pass --personal to
inspect every baked mesh in the personal APK instead of the public models.
Only derived contact sheets and thumbnails under ignored QA are written.
"""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import gzip
from zipfile import ZipFile

import moderngl as gl
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / 'qa/current/meshcheck'
APK = ROOT / 'app/build/outputs/apk/personal/app-personal.apk'
# Port, starboard, oblique from below, underside, rear, upper rear.
ANGLES = [(1.5708, -.05), (-1.5708, -.05), (.84, -.86),
          (1.5708, -1.5708), (0, -.09), (.82, .82)]


def sources(models, personal):
    if personal:
        with ZipFile(APK) as apk:
            for name in sorted(apk.namelist()):
                if not name.startswith('assets/ships/') or not name.endswith('.mesh'):
                    continue
                model_id = int(Path(name).stem)
                model = next(m for m in models if m['id'] == model_id)
                yield str(model_id), [model], apk.read(name)
        return
    groups = {}
    for m in models:
        key = hashlib.sha256(m['url'].encode()).hexdigest()[:18]
        groups.setdefault(key, []).append(m)
    for key, entries in groups.items():
        yield key, entries, (CACHE / (key + '.bin')).read_bytes()


def packed_sources(models):
    """Check the same quantized vertices, normals, occlusion and triangles sent to GLES."""
    directory = ROOT / 'app/build/generated/personalAssets/ships/fleet'
    groups = {}
    for model in models:
        key = hashlib.sha256(model['url'].encode()).hexdigest()[:18]
        groups.setdefault(key, []).append(model)
    for path in sorted(directory.glob('*.pack')):
        buf = gzip.decompress(path.read_bytes())
        count, indices = struct.unpack_from('<II', buf)
        assert len(buf) == 8 + count * 10 + indices * 4
        verts = np.frombuffer(buf, dtype=[('pos','<i2',3),('norm','i1',3),('ao','u1')],count=count,offset=8)
        out = np.zeros(count, dtype=[('pos','<f4',3),('norm','i1',4),('color','u1',4)])
        out['pos'] = verts['pos'] / 64000.
        out['norm'][:,:3] = verts['norm']
        assert verts['ao'].min() >= 157
        out['color'][:,:3] = verts['ao'][:,None]
        yield path.stem, groups[path.stem], struct.pack('<I',count) + out.tobytes() + buf[8+count*10:]


def render(ctx, prog, fb, size, raw):
    count, = struct.unpack_from('<I', raw)
    end = 4 + count * 20
    # Public input allows 1.1M vertices before up to 480k hard-edge splits.
    assert 3 <= count <= 1580000 and end < len(raw) and (len(raw) - end) % 12 == 0
    verts = np.frombuffer(raw, dtype=[('pos', '<f4', 3), ('norm', 'i1', 4),
                                     ('color', 'u1', 4)], count=count, offset=4)
    pts = verts['pos']
    assert np.isfinite(pts).all() and np.max(abs(pts)) <= .501
    assert np.frombuffer(raw, '<u4', offset=end).max() < count
    normals = verts['norm'][:, :3].astype('f4') / 127
    lengths = np.linalg.norm(normals, axis=1)
    assert np.all((lengths > .98) & (lengths < 1.02)), 'Invalid shading normals'
    # Desktop GL and Android both need signed, normalized vertex normals.
    buf = np.column_stack((pts, normals, verts['color'][:, :3] / 255)).astype('f4')
    vb = ctx.buffer(buf)
    ib = ctx.buffer(raw[end:])
    va = ctx.vertex_array(prog, [(vb, '3f 3f 3f', 'position', 'normal', 'paint')], ib)
    prog['lower'].value = tuple(pts.min(0))
    prog['span'].value = tuple(np.maximum(.001, np.ptp(pts, axis=0)))
    fit = min(1, .52 / np.linalg.norm(pts, axis=1).max())
    sheet = Image.new('RGB', (size * 3, size * 2))
    for j, (yaw, pitch) in enumerate(ANGLES):
        prog['turn'].value = (yaw, pitch, float(fit))
        fb.clear(.056, .085, .14, 0)
        va.render()
        frame = Image.frombytes('RGBA', (size, size), fb.read(components=4))
        assert frame.getchannel('A').getbbox()
        sheet.paste(frame.transpose(Image.Transpose.FLIP_TOP_BOTTOM),
                    (j % 3 * size, j // 3 * size))
    va.release()
    ib.release()
    vb.release()
    return sheet, dict(triangles=(len(raw) - end)//12,
                       shortNormals=int(np.sum(lengths < .8)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--personal', action='store_true')
    mode.add_argument('--fleet', action='store_true')
    args = parser.parse_args()
    output = CACHE / ('personal' if args.personal else 'fleet' if args.fleet else 'public')
    output.mkdir(exist_ok=True, parents=True)
    models = json.loads((ROOT/'app/src/main/assets/data/holoviews.json').read_bytes())['models']
    ctx = gl.create_standalone_context()
    src = (ROOT/'app/src/main/java/com/refuge/next/flutter/ShipSurface.kt').read_text('utf8')
    shaders = src.replace('#version 300 es', '#version 330').replace('precision highp float;', '').split('"""')
    prog = ctx.program(vertex_shader=shaders[1], fragment_shader=shaders[3])
    ctx.enable(gl.DEPTH_TEST)
    size = 864 if args.personal else 360
    fb = ctx.simple_framebuffer((size, size), components=4)
    fb.use()
    # No color projection here. This makes geometry gaps visible.
    tex = ctx.texture((1, 1), 4, bytes(4))
    tex.use()
    prog['aspect'].value = 1.0
    prog['base'].value = (.79, .84, .9)
    prog['baked'].value = int(args.personal)
    results = []
    stream = packed_sources(models) if args.fleet else sources(models, args.personal)
    for key, entries, raw in stream:
        sheet, info = render(ctx, prog, fb, size, raw)
        file = output / (key + '.png')
        sheet.save(file)
        results.append(dict(key=key, models=[e['name'] for e in entries], **info))
    assert results
    (output/'review.json').write_text(json.dumps(results, indent=2), encoding='utf8')
    for offset in range(0, len(results), 24):
        page = Image.new('RGB', (1440, 6*264), '#0e1624')
        for n, row in enumerate(results[offset:offset+24]):
            with Image.open(output / (row['key']+'.png')) as im:
                x, y = (n%4)*360, (n//4)*264
                page.paste(im.resize((360, 240), Image.Resampling.LANCZOS), (x, y))
                ImageDraw.Draw(page).text((x+4, y+240), row['models'][0], fill='white')
        page.save(output / f'page{offset//24}.jpg', quality=91)
    print('Models', sum(len(r['models']) for r in results), 'unique', len(results),
          'short normals', sum(r['shortNormals'] for r in results))
    ctx.release()


if __name__ == '__main__':
    main()
