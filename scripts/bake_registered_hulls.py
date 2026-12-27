"""Measure flight-pose silhouette registration against gallery plates and bake visible pigments."""

# Requires Pillow, ModernGL, NumPy, SciPy and meshoptimizer.
# Input: ship_views.json "views" downloaded as <id>-<angle>.image.
# Run from the repo root. The StarBreaker meshes are geometry donors only.
from scipy.spatial import cKDTree
import meshoptimizer
from pathlib import Path
import sys, json, struct, gzip
import numpy as np
import moderngl as gl
from PIL import Image

root = Path(__file__).resolve().parents[1]
assets = root / "app/src/main/assets"
gallery = json.loads((assets / "data/ship_models.json").read_bytes())
ships = assets / "ships"
ids = (35, 174, 222, 265, 301, 244)
ctx = gl.create_standalone_context()
ctx.enable(gl.DEPTH_TEST)
prg = ctx.program(
    vertex_shader="""#version 330
in vec3 pos;
void main(){gl_Position=vec4(pos*2.-1.,1.);}
""",
    fragment_shader="""#version 330
out float mask; void main(){mask=1.;}
""",
)
size = 1024
depth = ctx.depth_texture((size, size))
fb = ctx.framebuffer(depth_attachment=depth)
fb.use()


def read_ship(i, star):
    path = (
        ships / "flight" / f"{i}.hull"
        if star
        else root / "model_data" / gallery[str(i)]["file"]
    )
    raw = gzip.decompress(path.read_bytes())
    n, length = struct.unpack_from("<II", raw)
    arr = np.frombuffer(
        raw,
        dtype=[("p", "<i2", 3), ("n", "i1", 3), ("c", "u1", (3 if star else 1,))],
        offset=8,
        count=n,
    )
    idx = np.frombuffer(raw, dtype="<u4", offset=8 + arr.nbytes)
    if star:
        idx = idx.cumsum(dtype="u4")
    pts = arr["p"].astype("f4")
    q = (pts - pts.min(0)) / np.ptp(pts, axis=0)
    return arr, idx, q


def projection(q, idx, angle):
    x, y, z = q.T
    uv = np.column_stack(
        {
            "top": (z, 1 - x, 1 - y),
            "side": (z, 1 - y, x),
            "front": (1 - x, 1 - y, z),
            "back": (x, 1 - y, 1 - z),
            "bottom": (z, 1 - x, y),
            "other": (z, 1 - y, 1 - x),
        }[angle]
    )
    vb = ctx.buffer(uv)
    ib = ctx.buffer(idx)
    va = ctx.vertex_array(prg, [(vb, "3f", "pos")], ib)
    fb.clear(depth=1.0)
    va.render()
    dep = np.frombuffer(depth.read(), dtype="f4").reshape(size, size)
    va.release()
    vb.release()
    ib.release()
    return uv, dep


def score(pic, d):
    alpha = np.array(pic.convert("RGBA").getchannel("A").resize((size, size))) > 120
    m = d < 1
    return round((m & alpha).sum() / (m | alpha).sum(), 3)


def ordered(arr, idx):
    xyz = np.ascontiguousarray(arr["p"], dtype="f4") / 64000
    if idx.size > 3 * 185000:
        out = np.empty_like(idx)
        n = meshoptimizer.simplify(
            out, idx, xyz, target_index_count=3 * 130000, target_error=0.00054
        )
        idx = out[:n]
    order = np.empty_like(idx)
    meshoptimizer.optimize_vertex_cache(order, idx, vertex_count=len(arr))
    unique, at, rank = np.unique(order, return_index=True, return_inverse=True)
    first = at.argsort()
    arr = arr[unique[first]]
    idx = first.argsort()[rank.ravel()].astype("u4")
    return arr, idx


def flight_plate(plate):
    # StarJump bakes a narrow transparent margin into the orthographic views.
    bounds = plate.getchannel("A").point(lambda a: 255 if a > 127 else 0).getbbox()
    return plate.crop(bounds)


def material_lut(folder, i, plates):
    # The front/back cameras in the secondary set use another paint. Match
    # lacquer samples using registered top/profile correspondences. Leave
    # metal and glass highlights outside the measured gamut alone.
    src = []
    dst = []
    for name in ("top", "side"):
        ref = np.asarray(
            Image.open(folder / f"{i}-{name}.image").convert("RGBA").resize((384, 384))
        )
        target = np.asarray(plates[name].resize((384, 384)))
        valid = (ref[:, :, 3] > 245) & (target[:, :, 3] > 245)
        src.append(ref[valid, :3].astype("f4"))
        dst.append(target[valid, :3].astype("f4"))
    src = np.concatenate(src)
    dst = np.concatenate(dst)
    centers = np.indices((32, 32, 32)).reshape(3, -1).T * 8 + 4
    distance, near = cKDTree(src).query(centers, k=48)
    samples = dst[near]
    transfer = np.median(samples, axis=1)
    amount = np.clip(1 - distance[:, -1:] / 45, 0, 1)
    if i == 222:
        # The near-facing Railen panels in this edition are much brighter
        # than the wing edge. Match their red lacquer in chromaticity space.
        def chromaticity(rgb):
            return rgb / np.maximum(rgb.sum(axis=1, keepdims=True), 1)

        red = (
            (src[:, 0] > src[:, 1] * 1.35)
            & (src[:, 2] > src[:, 1] * 1.1)
            & (src[:, 0] > 55)
        )
        wings = red & (dst[:, 2] > dst[:, 0] * 1.1)
        if wings.sum() < 48:
            raise ValueError("Missing Railen wing material")
        _, nearest = cKDTree(chromaticity(src[wings])).query(
            chromaticity(centers), k=48
        )
        accent = np.median(dst[wings][nearest], axis=1)
        factor = np.clip((centers[:, 0] - centers[:, 1] - 16) / 34.0, 0, 1) * np.clip(
            (centers[:, 2] - centers[:, 1]) / 16.0, 0, 1
        )
        transfer = transfer * (1 - factor[:, None]) + accent * factor[:, None]
        amount = np.maximum(amount, factor[:, None])
    # Preserve the sculpted value detail on front and rear faces.
    transfer += (
        centers.mean(1, keepdims=True) - transfer.mean(1, keepdims=True)
    ) * 0.45
    return ((transfer - centers) * amount).reshape(32, 32, 32, 3)


def registered_end(im, lut):
    rgba = np.array(im)
    rgb = rgba[:, :, :3].astype("f4")
    coord = (rgb / 8 - 0.5).clip(0, 31).transpose(2, 0, 1)
    from scipy.ndimage import map_coordinates

    for axis in range(3):
        rgb[:, :, axis] += map_coordinates(
            lut[:, :, :, axis], coord, order=1, mode="nearest"
        )
    rgba[:, :, :3] = np.rint(rgb.clip(0, 255))
    return Image.fromarray(rgba)


def bake(i, folder, output):
    star = i in (35, 174, 265)
    arr, idx, q = read_ship(i, star)
    if not star:
        arr, idx = ordered(arr, idx)
        xyz = arr["p"].astype("f4")
        q = (xyz - xyz.min(0)) / np.ptp(xyz, axis=0)
    net = np.zeros((len(q), 3), "f4")
    weight = np.zeros(len(q), "f4")
    packed = np.zeros(len(q), dtype=[("p", "<i2", 3), ("n", "i1", 3), ("c", "u1", 3)])
    packed["p"] = arr["p"]
    packed["n"] = arr["n"]
    n = arr["n"].astype("f4") / 127.0
    previews = output / "flight_views"
    previews.mkdir(exist_ok=True, parents=True)
    # Preserve the fleet's approved paint for the two RSI ships. The online
    # plates currently show a different edition under the very same URL.
    plates = {}
    matched = i in (174, 222, 265)
    for view in ("oblique", "top", "side", "front", "back"):
        if i in (301, 244) and view in ("top", "side"):
            path = ships / "paint" / f"{i}-{view}.webp"
        else:
            path = folder / f"{i}-{view}.image"
        im = Image.open(path).convert("RGBA")
        if matched and view in ("top", "side"):
            im = flight_plate(
                Image.open(folder / "starjump" / f"{i}-{view}.image").convert("RGBA")
            )
        limit = 1400 if matched else 1536
        im.thumbnail((limit, limit), Image.Resampling.LANCZOS)
        if matched and view in ("front", "back"):
            if view == "front":
                lut = material_lut(folder, i, plates)
            im = registered_end(im, lut)
        if view in ("top", "side") and i not in (301, 244):
            im.save(output / "paint" / f"{i}-{view}.webp", quality=88, method=5)
        if i in (301, 244) and view in ("top", "side"):
            (previews / f"{i}-{view}.webp").write_bytes(path.read_bytes())
        else:
            im.save(previews / f"{i}-{view}.webp", quality=88, method=5)
        plates[view] = im
    # Compare camera-depth at the actual vertex. Do not sample through an
    # upper wing, cockpit, or engine on the far side of the ship.
    for angle, cosine in [
        ("side", -n[:, 0]),
        ("other", n[:, 0]),
        ("top", n[:, 1]),
        ("front", -n[:, 2]),
        ("back", n[:, 2]),
    ]:
        im = plates["side" if angle == "other" else angle]
        uv, depth_map = projection(q, idx, angle)
        match = score(im, depth_map)
        print(i, angle, match, flush=True)
        if match < 0.865:
            raise ValueError(f"Pose mismatch: {i} {angle}")
        x, y, z = uv.T
        pixel = depth_map[
            np.minimum((y * size).astype(int), size - 1),
            np.minimum((x * size).astype(int), size - 1),
        ]
        color = np.asarray(im)[
            (y * (im.height - 1)).round().astype(int),
            (x * (im.width - 1)).round().astype(int),
        ]
        visible = (pixel < 1) & (z <= pixel + 0.013) & (color[:, 3] > 160)
        w = np.maximum(cosine, 0) ** 2 * visible
        net += color[:, :3] * w[:, None]
        weight += w
    # For hidden recesses diffuse in object space only. Far from a
    # measured surface fade to the hull median, never trace a top-down decal.
    valid = weight > 0.045
    net[valid] /= weight[valid, None]
    xyz = arr["p"].astype("f4") / 64000
    distances, near = cKDTree(xyz[valid]).query(xyz[~valid], k=5)
    colors = net[valid]
    influence = 1 / (distances + 0.002)
    local = (colors[near] * influence[:, :, None]).sum(1) / influence.sum(1)[:, None]
    median = np.median(colors, axis=0)
    w = np.exp(-distances[:, :1] * 29)
    net[~valid] = local * w + median * (1 - w)
    if not star:
        net *= arr["c"] / 255
    packed["c"] = np.clip(np.rint(net), 0, 255)
    encoded = idx.copy()
    encoded[1:] = idx[1:] - idx[:-1]
    buf = struct.pack("<II", len(arr), len(idx)) + packed.tobytes() + encoded.tobytes()
    blob = gzip.compress(buf, 7, mtime=0)
    print(i, len(idx) // 3, len(blob), round(valid.mean(), 3), flush=True)
    (output / "flight" / f"{i}.hull").write_bytes(blob)


if __name__ == "__main__":
    folder, output = map(Path, sys.argv[1:3])
    for name in ("paint", "flight"):
        (output / name).mkdir(exist_ok=True, parents=True)
    for code in tuple(map(int, sys.argv[3:])) or ids:
        if code not in ids:
            raise ValueError(code)
        bake(code, folder, output)
