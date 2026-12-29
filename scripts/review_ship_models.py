"""Local geometry review. Requires NumPy, Pillow and ModernGL.
Run ModelReviewTest on the cached public CTMs first. Pass --personal to
inspect every baked mesh in the personal APK instead of the public models.
Only derived contact sheets and thumbnails under ignored QA are written.
"""
import argparse
import hashlib
import json
from pathlib import Path
import io
import struct
import tempfile
import gzip
from zipfile import ZipFile

import moderngl as gl
import numpy as np
from PIL import Image, ImageDraw
from bake_flight_materials import preview, studio

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / 'qa/current/meshcheck'
APK = ROOT / 'app/build/outputs/apk/personal/app-personal.apk'
# Port, starboard, oblique from below, underside, rear, upper rear.
ANGLES = [(1.5708, -.05), (-1.5708, -.05), (.84, -.86),
          (1.5708, -1.5708), (0, -.09), (.82, .82)]


def sources(models, personal):
    if personal:
        for path in sorted((ROOT/'model_data').glob('*.mesh.gz')):
            code=path.name.split('.')[0]
            model=next(m for m in models if m['id']==int(code))
            yield code,[model],gzip.decompress(path.read_bytes()),None,(path.parent/(code+'.panes')).read_bytes()
        with ZipFile(APK) as apk:
            for name in sorted(apk.namelist()):
                if not name.startswith('assets/ships/') or not name.endswith('.uvmesh'):
                    continue
                model_id = int(Path(name).stem)
                model = next(m for m in models if m['id'] == model_id)
                if name.endswith('.uvmesh'):
                    textures = [apk.read(f'assets/ships/hercules_{layer}.webp')
                                for layer in ('paint','normals','finish')]
                    from starlifter_mesh import restore
                    mesh = apk.read(name)
                    if model_id != 164:
                        mesh = restore(mesh, apk.read("assets/ships/164.uvmesh"))
                    yield str(model_id), [model], mesh, textures, None
                else:
                    panes = name[:-5] + '.panes'
                    faces = apk.read(panes) if panes in apk.namelist() else None
                    yield str(model_id), [model], apk.read(name), None, faces
        return
    groups = {}
    for m in models:
        key = hashlib.sha256(m['url'].encode()).hexdigest()[:18]
        groups.setdefault(key, []).append(m)
    for key, entries in groups.items():
        yield key, entries, (CACHE / (key + '.bin')).read_bytes(), None, None


def packed_sources(models):
    """Check the same quantized vertices, normals, occlusion and triangles sent to GLES."""
    directory = ROOT / 'model_data/fleet'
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
        for model in groups[path.stem]:
            code = str(model["id"])
            if not (directory.parent/(code+'.mesh.gz')).exists():
                yield code, [model], struct.pack('<I',count) + out.tobytes() + buf[8+count*10:], None, None


def render(ctx, prog, fb, size, raw, textures, faces, belly=None, intrinsic=False, views=None):
    uploaded = []
    fields = [('pos','<f4',3), ('norm','i1',4), ('color','u1',4)]
    glass = 0
    if textures:
        magic, count, length, glass = struct.unpack_from('<4sIII',raw)
        assert magic==b'RUV1' and 0<glass<length and len(raw)==16+28*count+4*length
        start, end = 16, 16+28*count
        fields += [('uv','<u2',2),('tangent','i1',4)]
        for i,blob in enumerate(textures):
            image = Image.open(io.BytesIO(blob)).convert('RGB')
            layer = ctx.texture(image.size,3,image.tobytes())
            layer.build_mipmaps()
            layer.use(i)
            uploaded.append(layer)
    else:
        count, = struct.unpack_from('<I',raw)
        start, end = 4, 4 + count*20
    prog['uvSkin'].value = float(bool(textures))
    if belly and not textures:
        with Image.open(belly) as image:
            rgba = image.convert('RGBa')
            view = ctx.texture(rgba.size,4,rgba.tobytes())
            view.build_mipmaps()
            view.use(2)
            uploaded.append(view)
    prog['layers'].value = (1.,1.,1.) if textures else (float(not intrinsic),float(not intrinsic),float(bool(belly)))
    assert 3 <= count <= 1580000 and end < len(raw) and (len(raw) - end) % 12 == 0
    verts = np.frombuffer(raw, dtype=fields, count=count, offset=start)
    pts = verts['pos']
    assert np.isfinite(pts).all() and np.max(abs(pts)) <= .501
    assert np.frombuffer(raw, '<u4', offset=end).max() < count
    normals = verts['norm'][:, :3].astype('f4') / 127
    lengths = np.linalg.norm(normals, axis=1)
    assert np.all((lengths > .98) & (lengths < 1.02)), 'Invalid shading normals'
    # Desktop GL and Android both need signed, normalized vertex normals.
    buf = np.column_stack((pts, normals, verts['color'][:, :3] / 255)).astype('f4')
    vb = ctx.buffer(buf)
    indices = np.frombuffer(raw,'<u4',offset=end)
    if faces:
        ids = np.frombuffer(faces,'<u4')
        assert len(ids) and ids[-1]<len(indices)//3 and np.all(ids[1:]>ids[:-1])
        tri = indices.reshape(-1,3)
        mask = np.zeros(len(tri),bool)
        mask[ids]=True
        indices=np.concatenate((tri[~mask],tri[mask])).ravel()
        glass = len(ids)*3
    ib = ctx.buffer(indices)
    streams = [(vb, '3f 3f 3f', 'position', 'normal', 'paint')]
    if textures:
        extra = ctx.buffer(np.column_stack((verts['uv']/65535.,verts['tangent']/127.)).astype('f4'))
        streams.append((extra,'2f 4f','texcoord','tangent'))
    va = ctx.vertex_array(prog, streams, ib)
    prog['lower'].value = tuple(pts.min(0))
    prog['span'].value = tuple(np.maximum(.001, np.ptp(pts, axis=0)))
    offset = np.linalg.norm((pts.min(0) + pts.max(0)) * .5)
    fit = min(1, .52 / (np.linalg.norm(pts, axis=1).max() + offset))
    depth=ctx.depth_texture((1536,3072))
    depth.compare_func=''
    depth.filter=(gl.NEAREST,gl.NEAREST)
    blocker=ctx.framebuffer(depth_attachment=depth)
    blocker.use();blocker.clear(depth=1)
    ctx.viewport=(0,0,1536,1536)
    prog['depthPass'].value=1.
    va.render(vertices=len(indices)-glass)
    if not textures and not intrinsic:
        for tile in range(4):
            ctx.viewport=(tile%2*768,1536+tile//2*768,768,768)
            prog['depthPass'].value=2.+tile
            va.render(vertices=len(indices)-glass)
    prog['depthPass'].value=0.
    depth.use(3)
    prog['sunMap'].value=3
    prog['shadowPixel'].value=1/1536
    fb.use()
    sheet = Image.new('RGB', (size * 3, size * 2))
    poses = [(np.pi/2,0), (np.pi,0), (.75*np.pi,.54),
             (np.pi/2,-np.pi/2), (0,0), (np.pi/2,np.pi/2)] if views else ANGLES
    for j, (yaw, pitch) in enumerate(poses):
        prog['turn'].value = (yaw, pitch, float(fit))
        fb.clear(.056, .085, .14, 0)
        prog['windowPass'].value=0.
        va.render(vertices=len(indices)-glass)
        if glass:
            ctx.depth_func = '<='
            prog['windowPass'].value=1.
            va.render(first=len(indices)-glass, vertices=glass)
            ctx.depth_func = '<'
        frame = Image.frombytes('RGBA', (size, size), fb.read(components=4))
        assert frame.getchannel('A').getbbox()
        if views and j != 3:
            output,code = views
            label = ('side','front','oblique','bottom','back','top')[j]
            view = frame.transpose(Image.Transpose.FLIP_TOP_BOTTOM)
            view = view.crop(view.getchannel('A').getbbox())
            view.thumbnail((1280,1280), Image.Resampling.LANCZOS)
            view.save(output / f"{code}-{label}.webp", quality=90, method=5)
        sheet.paste(frame.transpose(Image.Transpose.FLIP_TOP_BOTTOM),
                    (j % 3 * size, j // 3 * size))
    blocker.release();depth.release()
    va.release()
    ib.release()
    if textures:
        extra.release()
    for layer in uploaded:
        layer.release()
    vb.release()
    return sheet, dict(triangles=(len(raw) - end)//12,
                       shortNormals=int(np.sum(lengths < .8)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ids", nargs="+", type=int)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--personal', action='store_true')
    mode.add_argument('--fleet', action='store_true')
    parser.add_argument('--views', type=Path, help='Export matched orthographic views of the local flight hulls')
    parser.add_argument('--size', type=int)
    parser.add_argument('--out', type=Path)
    args = parser.parse_args()
    for folder in (args.views, args.out):
        if folder and not any(folder.resolve().is_relative_to(ROOT / parent) for parent in ("qa", "build")):
            parser.error("Use a QA or build directory for review output")
    if args.views:
        args.fleet = True
        args.size = args.size or 2048
        args.views.mkdir(exist_ok=True,parents=True)
    output = args.out or CACHE / ('personal' if args.personal else 'fleet' if args.fleet else 'public')
    output.mkdir(exist_ok=True, parents=True)
    models = json.loads((ROOT/'app/src/main/assets/data/holoviews.json').read_bytes())['models']
    results = []
    size = args.size or (864 if args.personal else 360)
    layered = ROOT / 'app/src/main/assets/ships/flight'
    scenes = json.loads((ROOT/'app/src/main/assets/data/flight_scenes.json').read_bytes())['scenes']
    if args.fleet or args.personal:
        for code in sorted(map(int,scenes)):
            if args.ids and code not in args.ids:continue
            if args.views and code not in (302,305):continue
            angles = ('side','front','oblique','bottom','back','top')
            target = args.views or output
            with tempfile.TemporaryDirectory(dir=output) as staging:
                provider = layered
                entry = scenes[str(code)]
                if 'bytes' in entry:
                    source = ROOT / f'model_data/flight/{code}.flight'
                    assert hashlib.sha256(source.read_bytes()).hexdigest() == entry['sha256']
                    provider = Path(staging)
                    with ZipFile(source) as z:
                        for suffix in ('.hull', '-seams.webp', '-marks.webp', '-logo.webp'):
                            item = f'{code}{suffix}'
                            (provider/item).write_bytes(z.read(item))
                preview(code, provider, target, angles, size, 1)
                if args.views:continue
                raw = gzip.decompress((provider/f'{code}.hull').read_bytes())
            magic, count, *layers = struct.unpack_from('<4sI5I',raw)
            assert magic==b'RFU3' and sum(layers)*4+count*16+28==len(raw)
            normals = np.ndarray((count,3),dtype='i1',buffer=raw,offset=34,strides=(16,1))
            lengths = np.linalg.norm(normals.astype('f4')/127,axis=1)
            assert np.all((lengths>.98)&(lengths<1.02))
            sheet = Image.new('RGB',(size*3,size*2),'#101823')
            for i, angle in enumerate(angles):
                with Image.open(output/f'review-{code}-{angle}.webp') as tile:
                    im = tile.convert('RGBA')
                    im.thumbnail((size-8,size-8),Image.Resampling.LANCZOS)
                    sheet.paste(im,(i%3*size+(size-im.width)//2,i//3*size+(size-im.height)//2),im)
            key = f'flight-{code}'
            sheet.save(output / (key+'.png'))
            results.append(dict(key=key,models=[m['name'] for m in models if m['id']==code] or [entry['entity']],
                                triangles=sum(layers)//3,shortNormals=0))
    if args.views:return
    ctx = gl.create_standalone_context()
    src = (ROOT/'app/src/main/java/com/refuge/next/flutter/ShipSurface.kt').read_text('utf8')
    shaders = src.replace('#version 300 es', '#version 330').replace('precision highp float;', '').replace('highp ','').split('"""')
    prog = ctx.program(vertex_shader=shaders[1], fragment_shader=shaders[3])
    ctx.enable(gl.DEPTH_TEST)
    lighting = studio(ctx, prog)
    prog['materialPass'].value=0.0
    prog['matchedPaint'].value=0.0
    fb = ctx.simple_framebuffer((size, size), components=4)
    fb.use()
    # Start with a transparent texel for channels that have no projection.
    tex = ctx.texture((1, 1), 4, bytes(4))
    tex.use()
    prog['aspect'].value = 1.0
    prog['base'].value = (.79, .84, .9)
    prog['baked'].value = int(args.personal)
    stream = packed_sources(models) if args.fleet else sources(models, args.personal)
    for key, entries, raw, textures, faces in stream:
        if (args.fleet or args.personal) and str(entries[0]["id"]) in scenes:continue
        if args.ids and entries[0]["id"] not in args.ids:continue
        for i,keyName in enumerate(('plan','profile','finish')):
            prog[keyName].value=i
            tex.use(i)
        projected=[]
        intrinsic = key in ('flight-302', 'flight-305')
        prog['baked'].value = int(args.personal or key.startswith('flight-'))
        if not textures and not intrinsic:
            for unit,angle in enumerate(('top','side')):
                path=ROOT/'app/src/main/assets/ships/paint'/f"{entries[0]['id']}-{angle}.webp"
                if not path.exists():
                    path=ROOT/'flutter_chrome/assets/flight_views'/path.name
                if not path.exists():continue
                img=Image.open(path).convert("RGBa")
                layer=ctx.texture(img.size,4,img.tobytes())
                layer.repeat_x=layer.repeat_y=False
                layer.build_mipmaps()
                layer.use(unit)
                projected.append(layer)
        prog["variant"].value = {"164": 2., "163": 1.}.get(key, 0.)
        belly = ROOT/'app/src/main/assets/ships/underside'/f"{entries[0]['id']}.webp"
        sheet, info = render(ctx, prog, fb, size, raw, textures, faces, belly if belly.exists() and not key.startswith('flight-') else None, intrinsic,
                             (args.views, entries[0]['id']) if args.views else None)
        for layer in projected:layer.release()
        if args.views:continue
        file = output / (key + '.png')
        sheet.save(file)
        results.append(dict(key=key, models=[e['name'] for e in entries], **info))
    for texture in lighting:texture.release()
    assert results
    if args.ids:
        ctx.release()
        return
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
