"""Cross-check the game rig, packaged hull and gallery silhouettes off-device."""

import argparse
import gzip
import json
import struct
from pathlib import Path

import moderngl as gl
import numpy as np
from bake_flight_materials import ROOT, Scene, basis_for
from PIL import Image

ASSET = ROOT / "app/src/main/assets"


def read(file):
    return json.loads(file.read_bytes())


def loaded(code):
    directory = ASSET / "ships"
    flight = directory / "flight" / f"{code}.hull"
    transport = directory / f"{code}.uvmesh.gz"
    delta = False
    if flight.exists():
        raw = gzip.decompress(flight.read_bytes())
        if raw[:4] == b"RFU3":
            _, count, *_ = struct.unpack_from("<4sI5I", raw)
            start, stride = 28, 16
        else:
            count = struct.unpack_from("<I", raw)[0]
            start, stride = 8, 12
        kind = "<i2"
        delta = True
    elif transport.exists():
        from starlifter_mesh import read_mesh

        raw = read_mesh(directory, code)
        start, stride, kind = 16, 28, "<f4"
        count = struct.unpack_from("<I", raw, 4)[0]
    else:
        f = (
            ROOT
            / "model_data"
            / read(ASSET / "data/ship_models.json")[str(code)]["file"]
        )
        raw = gzip.decompress(f.read_bytes())
        count = struct.unpack_from("<I", raw)[0]
        start, stride, kind = (
            (8, 10, "<i2") if f.name.endswith(".pack") else (4, 20, "<f4")
        )
    pts = np.ndarray(
        (count, 3),
        dtype=kind,
        buffer=raw,
        offset=start,
        strides=(stride, np.dtype(kind).itemsize),
    ).astype("f4")
    idx = np.frombuffer(raw, dtype="<u4", offset=start + count * stride)
    if delta:
        idx = idx.cumsum(dtype="u4")
    assert idx.max() < count and idx.size % 3 == 0
    return pts, idx


def capture(scene):
    # The public geometry node can be shared by distinct variants.
    j = scene.doc
    root = j["nodes"][j["scenes"][0]["nodes"][0]]
    child = j["nodes"][root["children"][0]]
    assert (
        child["extras"]["entity_name"].lower() == "entityclassdefinition." + scene.name
    )
    vs = []
    pieces = []
    labels = []
    base = 0
    for m, v, ix in scene.primitives():
        vs.append(v[:, :3])
        pieces.append(ix + np.uint32(base))
        labels.append(np.full(len(v), m + 1, "f4"))
        base += len(v)
    return np.concatenate(vs), np.concatenate(pieces), np.concatenate(labels)


class Silhouette:
    def __init__(self, size=480):
        self.size = size
        self.ctx = gl.create_standalone_context()
        self.ctx.enable(gl.DEPTH_TEST)
        self.prog = self.ctx.program(
            vertex_shader="""#version 330
        in vec3 pos;in float mid;uniform mat3 rot;flat out float m;
        void main(){m=mid;gl_Position=vec4(rot*pos*1.992,1.);}""",
            fragment_shader="""#version 330
        flat in float m; out float val; void main(){val=m;}""",
        )
        self.fb = self.ctx.simple_framebuffer((size, size), components=1, dtype="f4")

    def surfaces(self, points, index, mids=None):
        if mids is None:
            mids = np.ones(len(points), "f4")
        q = (points - points.min(0)) / np.ptp(points, axis=0) - 0.5
        buf = self.ctx.buffer(np.column_stack([q, mids]).astype("f4"))
        ib = self.ctx.buffer(index)
        vao = self.ctx.vertex_array(self.prog, [(buf, "3f 1f", "pos", "mid")], ib)
        self.fb.use()
        masks = {}
        for name in ("top", "side", "front", "bottom"):
            orient = basis_for(name)
            orient[1:] *= -1
            if name == "bottom":
                orient[1] *= -1
            self.prog["rot"].write(np.ascontiguousarray(orient.T))
            self.fb.clear()
            vao.render()
            masks[name] = (
                np.frombuffer(self.fb.read(components=1, dtype="f4"), dtype="<f4")
                .reshape(self.size, self.size)
                .astype("u2")
            )
        for obj in (vao, buf, ib):
            obj.release()
        return masks


def score(a, b):
    a = a > 0
    b = b > 0
    return round(float((a & b).sum() / max(1, (a | b).sum())), 4)


def photo(i, angle):
    if i in (35, 174, 222, 244, 265, 301, 302, 305):
        return ROOT / "flutter_chrome/assets/flight_views" / f"{i}-{angle}.webp"
    return ASSET / "ships/paint" / f"{i}-{angle}.webp"


def measure(directory, code, name, probe, out):
    scene = Scene(directory, code, name)
    xyz, tri, mats = capture(scene)
    masks = probe.surfaces(xyz, tri, mats)
    spans = np.ptp(xyz, axis=0)
    del xyz, tri, mats
    gallery = code
    if code >= 500000:
        vehicles = read(ASSET / "data/wiki_directory.json")["vehicles"]
        (gallery,) = (
            v.get("id") for v in vehicles if v.get("class_name", "").lower() == name
        )
    if gallery is None or str(gallery) not in read(ASSET / "data/ship_models.json"):
        # A distinct playable variant can have no comparison plates at all.
        # Preserve its own colour bindings and check the six game views.
        report = {
            "id": code,
            "name": name,
            "span": spans.astype(float).round(5).tolist(),
            "plates": {},
            "palette": {},
            "silhouette": {},
        }
        (out / f"{code}.json").write_text(json.dumps(report, sort_keys=True), "utf8")
        scene.blob.close()
        scene.file.close()
        return report
    active, idx = loaded(gallery)
    live = probe.surfaces(active, idx)
    ratio = np.ptp(active, axis=0)
    confidence = {k: score(m, live[k]) for k, m in masks.items()}
    photos = {}
    colors = {}
    for angle in ("top", "side"):
        if not photo(gallery, angle).is_file():
            continue
        im = Image.open(photo(gallery, angle)).convert("RGBA")
        if min(im.size) < 12:
            continue
        pix = np.array(im.resize((probe.size, probe.size), Image.Resampling.LANCZOS))
        ids = masks[angle]
        photos[angle] = score(ids, pix[:, :, 3] > 119)
        ok = (ids > 0) & (pix[:, :, 3] > 226)
        for m in np.unique(ids[ok]):
            sample = pix[(ids == m) & ok, :3]
            if len(sample) < 50:
                continue
            colors.setdefault(str(m - 1), {})[angle] = [
                len(sample),
                *np.median(sample, axis=0).astype(int).tolist(),
            ]
    sc = probe.size
    view = Image.new("RGB", (4 * sc, sc))
    for a, k in enumerate(("top", "side", "front", "bottom")):
        x = masks[k] > 0
        y = live[k] > 0
        rgb = np.where(
            (x & y)[:, :, None],
            [110, 131, 153],
            np.where(
                x[:, :, None],
                [68, 220, 190],
                np.where(y[:, :, None], [248, 132, 70], [25, 29, 37]),
            ),
        )
        view.paste(Image.fromarray(rgb.astype("u1")), (a * sc, 0))
    view.resize((768, 192), Image.Resampling.LANCZOS).save(out / f"{code}.png")
    report = {
        "id": code,
        "name": name,
        "span": spans.astype(float).round(3).tolist(),
        "relative": (ratio / ratio[2]).astype(float).round(4).tolist(),
        "silhouette": confidence,
        "plates": photos,
        "palette": colors,
    }
    (out / f"{code}.json").write_text(json.dumps(report, sort_keys=True), "utf8")
    scene.blob.close()
    scene.file.close()
    return report


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder", type=Path)
    p.add_argument("--ids", nargs="+", type=int)
    args = p.parse_args()
    folder = args.folder.resolve()
    if not any(folder.is_relative_to(ROOT / parent) for parent in ("qa", "build")):
        p.error("Select a working directory below qa or build")
    out = folder / "compare"
    out.mkdir(exist_ok=True)
    probe = Silhouette()
    failed = []
    for c, n in read(Path(__file__).with_name("flight_sources.json")).items():
        k = int(c)
        if not n or (args.ids and k not in args.ids):
            continue
        if not (folder / (n + ".glb")).exists():
            continue
        try:
            stat = measure(folder, k, n, probe, out)
            print(k, n, stat["silhouette"], flush=True)
        except Exception as exc:  # noqa: BLE001 - finish the batch and report every failed ID
            failed.append(k)
            print("issue", k, n, type(exc).__name__, str(exc)[:80], flush=True)
    probe.ctx.release()
    if failed:
        raise RuntimeError(f"Could not measure {failed}")


if __name__ == "__main__":
    main()
