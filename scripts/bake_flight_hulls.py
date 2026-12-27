"""Build offline colored flight meshes from StarBreaker --materials colors --lod 1 GLBs.

Each stream contains two u32 counts, then int16 XYZ, snorm8 normal and
unorm8 RGB per vertex followed by uint32 indices. Bake only the exterior
visible from the surrounding sphere, keeping adjacent narrow bevels.
"""

import argparse, gzip, struct
import meshoptimizer
from pathlib import Path
import moderngl as gl
from bake_local_ship import ambient_visibility

import numpy as np, json, re

HULLS = {
    302: "krig_l21_wolf",
    305: "krig_l22_alphawolf",
    35: "xian_scout",
    174: "xnaa_santokyai",
    222: "gama_railen",
    265: "gama_syulen",
    301: "rsi_meteor",
    244: "rsi_galaxy",
}


def parts(file):
    raw = file.read_bytes()
    size = int.from_bytes(raw[12:16], "little")
    doc = json.loads(raw[20 : 20 + size])

    def data(i):
        a = doc["accessors"][i]
        view = doc["bufferViews"][a["bufferView"]]
        return np.frombuffer(
            raw,
            {5126: "f4", 5125: "u4", 5123: "u2", 5121: "u1"}[a["componentType"]],
            count=a["count"] * (3 if a["type"] == "VEC3" else 1),
            offset=size + 28 + a.get("byteOffset", 0) + view.get("byteOffset", 0),
        ).reshape(a["count"], -1)

    def walk(i, m, chain):
        t = doc["nodes"][i]
        nm = t.get("name", "").lower()
        chain = chain + "/" + nm
        m = m @ np.array(t.get("matrix", np.eye(4))).reshape(4, 4).T
        for j in t.get("children", []):
            yield from walk(j, m, chain)
        if not "mesh" in t:
            return
        for sub in doc["meshes"][t["mesh"]]["primitives"]:
            if "material" not in sub:
                continue
            mat = doc["materials"][sub["material"]]
            a = sub["attributes"]
            idx, dense = np.unique(data(sub["indices"]), return_inverse=True)
            pos = data(a["POSITION"])[idx] @ m[:3, :3].T + m[:3, 3]
            normals = data(a["NORMAL"])[idx] @ np.linalg.inv(m[:3, :3])
            yield (
                nm,
                chain,
                mat.get("name", "").lower(),
                pos,
                normals,
                dense.reshape(-1, 3),
                mat.get("pbrMetallicRoughness", {}).get("baseColorFactor", [0, 0, 0])[
                    :3
                ],
            )

    for i in doc["scenes"][0]["nodes"]:
        yield from walk(i, np.eye(4), "")


# StarBreaker's flat swatches include black/white shader masks. Resolve those
# by material name before conversion so hidden surfaces keep their own livery.
def paint(code, name, mat, rgb, gun):
    if name == "cargo_mesh":
        return (47, 41, 56)
    if gun:
        if "secondary" in mat:
            return (186, 42, 26)
        if "yellow" in mat:
            return (206, 153, 49)
        return (75, 81, 96) if "grey" in mat else (39, 42, 51)
    if "glass" in mat:
        return (23, 41, 54)
    if "rubber" in mat or "black" in mat:
        return (33, 37, 44)
    if "glow" in mat and "trim" not in mat:
        return (82, 155, 193)
    if "metal_raw" in mat:
        return (93, 94, 109)
    if "metal_secondary" in mat:
        return (50, 47, 65)
    if "bronze" in mat or "gold" in mat:
        return (151, 99, 47)
    if "white" in mat:
        return (182, 188, 193)
    if "dark" in mat:
        return (44, 49, 57)
    if code in (302, 305):
        if "paint_secondary" in mat or "red" in mat:
            return (125, 21, 28)
        if "primary" in mat:
            return (116, 131, 156) if code == 302 else (115, 117, 130)
        if "glow_trim" in mat:
            return (73, 81, 96)
    if code in (222, 265):
        if "stone" in mat:
            return (69, 37, 80) if code == 222 else (174, 174, 183)
        if "paint_base" in mat:
            return (63, 30, 78) if code == 222 else (48, 49, 68)
        if "purple" in mat or "violet" in mat:
            return (130, 65, 165)
    if code == 35:
        if "hull" in mat:
            return (30, 78, 70) if "_b_" in mat else (51, 38, 40)
        if "green" in mat:
            return (59, 126, 71)
    if code == 174:
        if "paint_primary" in mat:
            return (91, 142, 125)
        if "paint_secondary" in mat:
            return (153, 158, 142)
    if code == 301:
        if "hull" in mat or "paint" in mat:
            return (87, 101, 119)
    if code == 244:
        if "paint" in mat:
            return (63, 71, 82)
    if "paint" in mat and 0.006 < max(rgb) < 0.68:
        return tuple(np.clip(255 * np.array(rgb) ** 0.455, 25, 178))
    return (64, 69, 80) if "metal" in mat else (56, 61, 72)


def visible(ctx, xyz, tri):
    # Keep a one-ring extension of every directly visible triangle.
    pr = ctx.program(
        vertex_shader="""#version 330
 in vec3 p;uniform mat3 rot;void main(){gl_Position=vec4(rot*p,1.);}""",
        fragment_shader="""#version 330
 out uint id;void main(){id=uint(gl_PrimitiveID)+1u;}""",
    )
    tex = ctx.texture((1280, 1280), 1, dtype="u4")
    depth = ctx.depth_renderbuffer(tex.size)
    fb = ctx.framebuffer([tex], depth)
    vb = ctx.buffer(xyz.astype("f4"))
    ib = ctx.buffer(tri.astype("u4"))
    vao = ctx.vertex_array(pr, [(vb, "3f", "p")], ib)
    fb.use()
    ctx.enable(gl.DEPTH_TEST)
    mask = np.zeros(len(tri) + 1, bool)
    for i in range(32):
        y = 1.0 - 2.0 * (i + 0.5) / 32
        a = i * 2.399963
        r = np.sqrt(1.0 - y * y)
        x = np.array([np.cos(a), 0, np.sin(a)])
        z = np.array([-np.sin(a) * r, y, np.cos(a) * r])
        pr["rot"].write(
            (np.array([x, np.cross(z, x), z]).T * 1.53).astype("f4").tobytes()
        )
        fb.clear(depth=1)
        vao.render()
        mask[np.frombuffer(tex.read(), dtype="u4")] = True
    for obj in [vao, vb, ib, fb, depth, tex, pr]:
        obj.release()
    used = np.zeros(len(xyz), bool)
    used[tri[mask[1:]]] = True
    return used[tri].any(axis=1)


def bake(folder, dest, code):
    import gc

    src = folder / (HULLS[code] + ".glb")
    blocks = []
    indices = []
    base = 0
    wolf = code in (302, 305)
    for name, chain, mat, pos, norm, tri, rgb in parts(src):
        if not len(tri) or not np.isfinite(pos).all():
            continue
        if re.search(
            "proxy|/lg_|/bone_lg_|/dmg_|debris|landing_?gear(?!_door)|/damage|/dec_|/ladder|/anim_ladder",
            chain,
        ):
            continue
        if re.search(
            "proxy|damage|invisible|hologram|decal|shield_fx|airshield|_anim_vfx|_holo_|glass_in|_rtt_|_internal_|collision|nodraw|helper",
            mat,
        ):
            continue
        gun = wolf and "/anim_cannon_gimbal_" in chain
        if wolf and "fairing_cannon_top_" in name:
            continue
        if wolf and (gun or "fairing_cannon_hood_" in name):
            # Rotate each assembly around its own longitudinal hinge; lift the
            # cradle to the flight detent and straighten the axis of the barrels.
            side = np.sign(pos[:, 0].mean())
            pivot = np.array([side * 1.9, 0.056, 2.33])
            axis = np.array([0.0, 0.075, 1.0])
            axis /= np.linalg.norm(axis)
            rotation = 2 * np.outer(axis, axis) - np.eye(3)
            pos = (pos - pivot) @ rotation + pivot
            norm = norm @ rotation
            pos[:, 1] += 0.43 - 0.085 * (pos[:, 2] - 2.33)
            if "fairing_cannon_hood" in name:
                pos[:, 1] -= 0.58
        if wolf and "barrel_rotation" in name and len(tri) < 100:
            continue
        tint = paint(code, name, mat, rgb, gun)
        blocks.append(
            np.column_stack((pos, norm, np.broadcast_to(tint, pos.shape))).astype("f4")
        )
        indices.append(tri + base)
        base += len(pos)
    verts = np.concatenate(blocks)
    tri = np.concatenate(indices).astype("u4")
    del indices, blocks
    # L21 export has a detailed right barrel but a socket-only left barrel.
    if code == 302:
        extra = []
        extra_ix = []
        base = len(verts)
        for name, chain, mat, pos, norm, faces, rgb in parts(src):
            if (
                name != "anim_barrel_rotation"
                or len(faces) < 100
                or np.mean(pos[:, 0]) < 0
            ):
                continue
            pivot = np.array([1.9, 0.056, 2.33])
            axis = np.array([0.0, 0.075, 1.0])
            axis /= np.linalg.norm(axis)
            rot = 2 * np.outer(axis, axis) - np.eye(3)
            pos = (pos - pivot) @ rot + pivot
            norm = norm @ rot
            pos[:, 1] += 0.43 - 0.085 * (pos[:, 2] - 2.33)
            pos[:, 0] *= -1
            norm[:, 0] *= -1
            extra.append(
                np.column_stack(
                    (
                        pos,
                        norm,
                        np.broadcast_to(paint(code, name, mat, rgb, True), pos.shape),
                    )
                ).astype("f4")
            )
            extra_ix.append(faces[:, ::-1] + base)
            base += len(pos)
        if extra:
            verts = np.concatenate([verts, *extra])
            tri = np.concatenate([tri, *extra_ix]).astype("u4")
    xyz = verts[:, :3]
    print(
        code, "bounds", xyz.min(0).round(2), xyz.max(0).round(2), len(tri), flush=True
    )
    xyz -= 0.5 * (xyz.min(0) + xyz.max(0))
    xyz /= np.ptp(xyz, axis=0).max()
    ctx = gl.create_standalone_context()
    active = visible(ctx, xyz, tri)
    ctx.release()
    used, idx = np.unique(tri[active], return_inverse=True)
    verts = verts[used]
    idx = idx.reshape(-1, 3).astype("u4")
    del tri, xyz
    xyz = verts[:, :3].copy()
    norm = verts[:, 3:6].copy()
    lengths = np.linalg.norm(norm, axis=1)
    norm /= np.maximum(lengths[:, None], 0.00001)
    norm[lengths < 0.01] = [0, 1, 0]
    ao = ambient_visibility(xyz, norm, idx.ravel())
    packed = np.empty(
        len(xyz), dtype=[("p", "<i2", 3), ("n", "i1", 3), ("rgb", "u1", 3)]
    )
    packed["p"] = np.rint(xyz * 64000)
    packed["n"] = np.rint(norm * 127)
    packed["rgb"] = np.rint(verts[:, 6:] * ao[:, None])
    # Weld exact material/normal peers only, preserving hard edges.
    packed, remap = np.unique(packed, return_inverse=True)
    idx = remap.ravel()[idx].astype("u4")
    idx = idx[
        (idx[:, 0] != idx[:, 1]) & (idx[:, 0] != idx[:, 2]) & (idx[:, 1] != idx[:, 2])
    ]
    # Reorder by first use to keep offsets and adjacent positions local.
    positions = np.ascontiguousarray(packed["p"], dtype="f4") / 64000
    simplified = np.empty(idx.size, dtype="u4")
    count = meshoptimizer.simplify(
        simplified,
        idx.ravel(),
        positions,
        target_index_count=min(105000, round(len(idx) * 0.62)) * 3,
        target_error=0.00053,
    )
    order = np.empty(count, dtype="u4")
    meshoptimizer.optimize_vertex_cache(
        order, simplified[:count], vertex_count=len(packed)
    )
    unique, at, rank = np.unique(order, return_index=True, return_inverse=True)
    first = at.argsort()
    packed = packed[unique[first]]
    idx = first.argsort()[rank.ravel()].astype("u4").reshape(-1, 3)
    # Store index differences as signed small integers for the gzip stream.
    encoded = idx.ravel().copy()
    encoded[1:] = encoded[1:] - encoded[:-1]
    raw = (
        struct.pack("<II", len(packed), idx.size) + packed.tobytes() + encoded.tobytes()
    )
    blob = gzip.compress(raw, 6, mtime=0)
    print(code, len(packed), len(idx), len(blob), flush=True)
    (dest / f"{code}.hull").write_bytes(blob)
    gc.collect()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("dest", type=Path)
    parser.add_argument("--ids", nargs="+", type=int, default=list(HULLS))
    args = parser.parse_args()
    args.dest.mkdir(exist_ok=True, parents=True)
    for code in args.ids:
        bake(args.folder, args.dest, code)
