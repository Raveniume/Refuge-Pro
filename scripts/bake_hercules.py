"""Build runtime Hercules assets with Blender's FBX importer, SciPy, Pillow and NumPy.

Use a dedicated Python process with bpy. Supply the folder containing hercules.fbx and
its three textures, then the bundled CRUS_Starlifter_A2 GLB exported with interiors,
--no-lights --materials colors --lod 1. Does not write into the source folder.
"""

from pathlib import Path
import argparse
import gzip
import json
import re
import struct

import numpy as np
from PIL import Image
from scipy import sparse

from bake_local_ship import ROOT
OUTPUT = ROOT / 'app/src/main/assets/ships'


def read_attachments(file):
    raw = file.read_bytes()
    (size,) = struct.unpack_from("<I", raw, 12)
    g = json.loads(raw[20 : 20 + size])

    def data(i):
        a = g["accessors"][i]
        v = g["bufferViews"][a["bufferView"]]
        off = 28 + size + a.get("byteOffset", 0) + v.get("byteOffset", 0)
        dim = {"VEC3": 3, "SCALAR": 1}[a["type"]]
        assert "byteStride" not in v
        return np.frombuffer(
            raw,
            {5126: "<f4", 5125: "<u4", 5123: "<u2", 5121: "u1"}[a["componentType"]],
            dim * a["count"],
            off,
        ).reshape(-1, dim)

    def visit(i, mat, path):
        node = g["nodes"][i]
        assert not {"translation", "rotation", "scale"}.intersection(node)
        if "matrix" in node:
            mat = mat @ np.array(node["matrix"]).reshape(4, 4).T
        path = path + [node.get("name", "")]
        for child in node.get("children", []):
            yield from visit(child, mat, path)
        if "mesh" not in node:
            return
        for part in g["meshes"][node["mesh"]]["primitives"]:
            a = part["attributes"]
            m = g["materials"][part["material"]].get("name", "")
            indices = data(part["indices"]).ravel()
            used, ix = np.unique(indices, return_inverse=True)
            pts = data(a["POSITION"])[used] @ mat[:3, :3].T + mat[:3, 3]
            n = data(a["NORMAL"])[used] @ np.linalg.inv(mat[:3, :3])
            yield i, path, m, pts, n, ix.reshape(-1, 3)

    for idx in g["scenes"][g.get("scene", 0)]["nodes"]:
        yield from visit(idx, np.eye(4), [])


def import_hull(h):
    import bpy

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=str(h / "hercules.fbx"), use_custom_normals=True)
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH":
            continue
        m = obj.data

        m.calc_loop_triangles()
        m.calc_tangents()

        p = np.empty(len(m.vertices) * 3, np.float32)
        m.vertices.foreach_get("co", p)
        uv = np.empty(len(m.loops) * 2, np.float32)
        m.uv_layers.active.data.foreach_get("uv", uv)
        uv = uv.reshape(-1, 2)
        ix = np.empty(len(m.loops), np.int32)
        m.loops.foreach_get("vertex_index", ix)
        verts = (p.reshape(-1, 3) @ np.array(obj.matrix_world)[:3, :3].T)[ix]
        normal = np.empty(len(m.loops) * 3, np.float32)
        m.loops.foreach_get("normal", normal)
        tangent = np.empty(len(m.loops) * 3, np.float32)
        m.loops.foreach_get("tangent", tangent)
        sign = np.empty(len(m.loops), np.float32)
        m.loops.foreach_get("bitangent_sign", sign)
        rot = np.array(obj.matrix_world)[:3, :3]
        tri = np.empty(len(m.loop_triangles) * 3, np.int32)
        m.loop_triangles.foreach_get("loops", tri)

        return (
            verts,
            uv,
            normal.reshape(-1, 3) @ np.linalg.inv(rot),
            tangent.reshape(-1, 3) @ rot.T,
            sign,
            tri.reshape(-1, 3),
        )
    raise ValueError("No hull mesh")


VERT = np.dtype(
    [
        ("p", "<f4", 3),
        ("n", "i1", 4),
        ("paint", "u1", 4),
        ("uv", "<u2", 2),
        ("t", "i1", 4),
    ]
)


def unit(n):
    return n / np.maximum(1e-8, np.linalg.norm(n, axis=1, keepdims=True))


def encode(p, n, c):
    v = np.zeros(len(p), VERT)
    v["p"] = p / 94.0
    v["n"][:, :3] = np.rint(unit(n) * 127)
    v["paint"][:, :3] = c
    v["paint"][:, 3] = 255
    return v


def chin_groups(p, tri):
    # Remove complete connected parts of the bridge gun on C2 only. Coordinate
    # welding is just for membership. Preserve UV seams and shading splits.
    points, inv = np.unique(p.round(3), axis=0, return_inverse=True)
    inv = inv.ravel()
    corners = inv[tri]
    graph = sparse.coo_matrix(
        (
            np.ones(corners.size, np.uint8),
            (corners.ravel(), corners[:, [1, 2, 0]].ravel()),
        ),
        shape=(len(points), len(points)),
    )
    count, group = sparse.csgraph.connected_components(graph, directed=False)
    lo = np.full((count, 3), np.inf)
    hi = -lo.copy()
    np.minimum.at(lo, group, points)
    np.maximum.at(hi, group, points)
    return ((hi[:, 2] < -37) & (lo[:, 1] < 0))[group[corners[:, 0]]]


def underside(tris, x, z):
    # Intersect the actual FBX skin at the exported hardpoint, along +Y.
    q = tris[
        (tris[:, :, 0].min(1) <= x)
        & (tris[:, :, 0].max(1) >= x)
        & (tris[:, :, 2].min(1) <= z)
        & (tris[:, :, 2].max(1) >= z)
    ]
    hits = []
    for a, b, c in q:
        basis = np.column_stack((b - a, c - a))[[0, 2]]
        if abs(np.linalg.det(basis)) < 1e-9:
            continue
        u, v = np.linalg.solve(basis, [x - a[0], z - a[2]])
        if min(u, v, 1 - u - v) >= -1e-5:
            hits.append((a + (b - a) * u + (c - a) * v)[1])
    return min(hits)


def attachments(file, hull):
    cabin = []
    sockets = {}
    caps = []
    for _, path, material, p, n, ix in read_attachments(file):
        route = "/".join(path).lower()
        name = material.lower()
        if any(
            k in name
            for k in ("damage", "decal", "pom_", "glass", "collision", "proxy")
        ):
            continue
        gun = re.search(r"hardpoint_(forward|rear)_(left|right)_remote_turret/", route)
        if gun:
            group = sockets.setdefault(gun.group(0), [])
        elif "bomb_bay_cap_geo" in route:
            group = caps
        elif any(
            k in route
            for k in (
                "animated_interior_bridge/",
                "hardpoint_seat_pilot/",
                "hardpoint_seat_copilot/",
                "hardpoint_dashboard_pilot/",
                "hardpoint_dashboard_copilot/",
            )
        ):
            # Register the interior to the actual windscreen, not the GLB's extended gear.
            p = p + np.array([0, 3.57, -5.38])
            keep = (
                (abs(p[:, 0]) < 2.68)
                & (p[:, 2] < -37.1)
                & (p[:, 1] < 5.4)
                & (p[:, 1] > 0.96)
            )
            ix = ix[keep[ix].all(1)]
            if not len(ix):
                continue
            group = cabin
        else:
            continue
        palette = [
            ("glow|emiss|screen|display", (64, 164, 201)),
            ("light|white|primary_a", (163, 170, 174)),
            ("red|accent", (143, 47, 36)),
            ("black|rubber|dark", (36, 41, 46)),
            ("metal|steel", (93, 100, 107)),
        ]
        color = next((v for k, v in palette if re.search(k, name)), (70, 80, 92))
        group.append((p, n, ix, color))
    assert len(sockets) == 4 and cabin
    arms = []
    for key, parts in sockets.items():
        front = "forward" in key
        x = (23.379 if front else 15.675) * (-1 if "left" in key else 1)
        z = (4.1 if front else 17.7) - 5.38
        y = underside(hull, x, z)
        # The FBX and the current game revision have different wing thicknesses.
        # Sink the top face slightly into the hull, moving the entire joint together.
        offset = [0, y - max(p[:, 1].max() for p, _, _, _ in parts) + 0.21, -5.38]
        print(key, "contact", round(y, 2), "offset", np.round(offset, 2))
        arms.extend((p + offset, n, ix, c) for p, n, ix, c in parts)
    for p, n, ix, c in caps:
        center = p.mean(0)
        y = underside(hull, center[0], center[2] - 5.38)
        arms.append((p + [0, y - p[:, 1].max() + 0.02, -5.38], n, ix, c))
    return cabin, arms


def write_model(code, body, indices, glass, extra):
    vertices = [body]
    triangles = [indices]
    start = len(body)
    for pos, n, ix, color in extra:
        used, remap = np.unique(ix.ravel(), return_inverse=True)
        vertices.append(encode(pos[used], n[used], color))
        triangles.append(remap.reshape(-1, 3) + start)
        start += len(used)
    triangles.append(glass)
    stream = np.concatenate(vertices)
    used, index = np.unique(np.concatenate(triangles).ravel(), return_inverse=True)
    out = stream[used]
    assert out.dtype.itemsize == 28 and np.isfinite(out["p"]).all() and len(glass)
    header = struct.pack("<4sIII", b"RUV1", len(out), len(index), glass.size)
    data = header + out.tobytes() + index.astype("<u4").tobytes()
    (OUTPUT / f"{code}.uvmesh.gz").write_bytes(gzip.compress(data, 4, mtime=0))
    print(code, len(out), len(index) // 3, len(glass), "window triangles")


def main(folder, glb):
    OUTPUT.mkdir(parents=True, exist_ok=True)
    pos, uv, n, t, sign, tri = import_hull(folder)
    p = (pos - (pos.min(0) + pos.max(0)) / 2) * 94 / np.ptp(pos, axis=0).max()
    for value in (p, n, t):
        value[:, :2] *= -1
    uv[:, 1] = 1 - uv[:, 1]
    assert uv.min() >= 0 and uv.max() <= 1
    color = Image.open(folder / "hercules_BaseColor.png").convert("RGB")
    normal = Image.open(folder / "hercules_Normal.png").convert("RGB")
    mask = Image.open(folder / "hercules_MaskMap.png")
    r, g, _, a = mask.split()
    surface = Image.merge("RGB", (r, g, a))

    def sample(img, uvs):
        xy = (uvs * np.array(img.size)).astype(int)
        return np.asarray(img)[xy[:, 1], xy[:, 0]]

    skin = encode(p, n, sample(color, uv))
    skin["uv"] = np.rint(uv * 65535)
    skin["t"][:, :3] = np.rint(unit(t) * 127)
    skin["t"][:, 3] = np.rint(sign * 127)
    panel = sample(surface, uv[tri].mean(1))
    mid = p[tri].mean(1)
    glass = (
        (mid[:, 2] < -40) & (mid[:, 1] > 0) & (panel[:, 0] < 25) & (panel[:, 2] > 205)
    )
    chin = chin_groups(p, tri)
    assert chin.any() and glass.any() and not (glass & chin).any()
    # Compact identical corners after quantization, never across a UV or normal seam.
    verts, inv = np.unique(skin, return_inverse=True)
    cabin, arms = attachments(glb, p[tri])
    faces = inv.ravel()[tri]
    for code in (162, 163, 164):
        selected = ~glass if code != 162 else ~(glass | chin)
        write_model(
            code,
            verts,
            faces[selected],
            faces[glass],
            cabin + arms if code == 164 else cabin,
        )
    from starlifter_mesh import pack_variants
    pack_variants(OUTPUT)
    for name, img, size in [
        ("paint", color, 3072),
        ("normals", normal, 2048),
        ("finish", surface, 2048),
    ]:
        img.resize((size, size), Image.Resampling.LANCZOS).save(
            OUTPUT / f"hercules_{name}.webp", quality=94, method=3
        )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("glb", type=Path)
    args = parser.parse_args()
    main(args.folder, args.glb)
