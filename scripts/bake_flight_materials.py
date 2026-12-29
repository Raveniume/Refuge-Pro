"""Bake the two RSI flight meshes directly from local StarBreaker GLBs.

Use --lod 0 --materials all --no-lights --no-interior, including attachments.
The mobile renderer and local QA use the same vertex normals, tiling UVs,
opaque glazing and shader. The independent gallery stays untouched.
"""

import argparse
import gzip
import io
import json
import mmap
import re
import struct
from collections import defaultdict
from pathlib import Path

import moderngl as gl
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
HULLS = {301: "rsi_meteor", 244: "rsi_galaxy"}


class Scene:
    def __init__(self, root, code, name=None, *, standalone=False):
        self.code = code
        self.name = name or HULLS[code]
        self.file = (root / (self.name + ".glb")).open("rb")
        self.blob = mmap.mmap(self.file.fileno(), 0, access=mmap.ACCESS_READ)
        size = struct.unpack_from("<I", self.blob, 12)[0]
        self.doc = json.loads(self.blob[20 : 20 + size])
        self.base = 28 + size
        self.guns = {}
        self.extra_images = {}
        if not standalone:
            self._bind_guns()
            self._complete_guns(root)
        # Inventory components rooted on the vehicle are not installed
        # parts. Some share a placeholder buffer (Idris QDRV and LFSP).
        # Keep them out of both binding validation and the draw list.
        self.free_items = set()
        for node in self.doc["nodes"]:
            if node.get("extras", {}).get("entity_name"):
                self.free_items.update(
                    j
                    for j in node.get("children", [])
                    if re.match(
                        r"(?:lfsp|relay|fuse|cool|qdrv|jdrv|radr|powr|salvage_modifier|softlock_terminal)_",
                        self.doc["nodes"][j].get("name", "").lower(),
                    )
                )

    def _bind_guns(self):
        """Restore the four independent parts of each modular gun before posing."""
        if self.doc.get("asset", {}).get("generator") != "starbreaker-gltf":
            return
        nodes = self.doc["nodes"]
        entity = nodes[nodes[self.doc["scenes"][0]["nodes"][0]]["children"][0]]
        pieces = {
            "barrel": "bar",
            "firingmechanism": "mec",
            "powerarray": "pow",
            "ventilation": "ven",
        }
        parts = defaultdict(list)
        for i in entity.get("children", []):
            name = nodes[i].get("name", "").lower()
            match = re.fullmatch(
                r"(.+)_(barrel|firingmechanism|powerarray|ventilation)_(s\d+)", name
            )
            if match:
                model, part, size = match.groups()
                parts[model + "_" + size, pieces[part]].append(i)
        if not parts:
            return
        # The Firebird export includes a second clone of the same gun
        # inside each mount. Both clones occupy the left socket.
        for node in nodes:
            if (
                self.name.startswith("aegs_sabre_firebird")
                and node.get("name") == "GATS_BallisticGatling_S3"
            ):
                node["children"] = [
                    j
                    for j in node.get("children", [])
                    if nodes[j].get("name") != node["name"]
                ]
        poses = self._poses()
        parent = {
            j: i for i, node in enumerate(nodes) for j in node.get("children", [])
        }
        sockets = defaultdict(list)
        for i in poses:
            name = nodes[i].get("name", "").lower()
            if name.startswith("hardpoint_") and name[10:] in pieces.values():
                j = i
                while j in parent:
                    j = parent[j]
                    owner = nodes[j].get("name", "").lower().removesuffix("_collector")
                    label = owner, name[10:]
                    if label in parts:
                        sockets[label].append(i)
                        break

        def copy_node(index):
            # Reuse immutable mesh buffers. Each gun needs its own transforms.
            other = nodes[index].copy()
            if "children" in other:
                other["children"] = [copy_node(i) for i in other["children"]]
            nodes.append(other)
            return len(nodes) - 1

        for label, items in parts.items():
            mounts = sockets[label]
            rear_pair = (
                self.name == "aegs_redeemer"
                and label[0] == "behr_ballisticgatling_s4"
                and len(items) == 2
                and len(mounts) == 4
            )
            if len(items) != len(mounts) and not rear_pair:
                raise ValueError(
                    f"{self.name}: mismatched {label} {len(items)} vs {len(mounts)}"
                )
            for i in items:
                j = min(
                    mounts,
                    key=lambda u: np.linalg.norm(poses[u][:3, 3] - poses[i][:3, 3]),
                )
                delta = poses[i][:3, 3] - poses[j][:3, 3]
                # Firebird exports both modules at the left socket. Check
                # the mirrored offset before attaching the second module.
                duplicate = (
                    self.name.startswith("aegs_sabre_firebird")
                    and len(mounts) == 1
                    and np.allclose(
                        poses[i][:3, 3] * [-1, 1, 1], poses[j][:3, 3], atol=0.06
                    )
                )
                if np.linalg.norm(delta) > 0.0005 and not duplicate:
                    raise ValueError(f"{self.name}: detached {label}, offset {delta}")
                if nodes[j].get("children"):
                    raise ValueError(f"{self.name}: occupied {label} mount")
                mounts.remove(j)
                entity["children"].remove(i)
                nodes[j]["children"] = [i]
                # The flattened child transform loses roll and, on some
                # turrets, points backwards. Inherit the actual socket axes.
                for key in ("matrix", "rotation", "scale", "translation"):
                    nodes[i].pop(key, None)
            # The Redeemer carries four identical guns, but the exported
            # component list only includes modules for two of their bases.
            for j in mounts:
                if nodes[j].get("children"):
                    raise ValueError(f"{self.name}: occupied {label} mount")
                nodes[j]["children"] = [copy_node(items[0])]

    def read(self, key):
        a = self.doc["accessors"][key]
        v = self.doc["bufferViews"][a["bufferView"]]
        assert "byteStride" not in v
        d = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}[a["componentType"]]
        fields = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[a["type"]]
        off = self.base + v.get("byteOffset", 0) + a.get("byteOffset", 0)
        return np.frombuffer(self.blob, d, fields * a["count"], off).reshape(-1, fields)

    def _complete_guns(self, root):
        """Use same-build, standalone gun exports where a ship contains only the base."""
        if self.name == "rsi_ursa_rover_emerald":
            # Erkul and the game agree on two KLWE guns, but the export
            # stacks both under the left turret base and leaves the right bare.
            nodes = self.doc["nodes"]
            pair = [n for n in nodes if n.get("name") == "GATS_BallisticGatling_S1"]
            guns = [
                i
                for n in pair
                for i in n.get("children", [])
                if nodes[i]["name"] == "KLWE_LaserRepeater_S1"
            ]
            if len(pair) != 2 or len(guns) != 2:
                raise ValueError(
                    "Ursa Fortuna turret does not match the two KLWE sockets"
                )
            for mount, gun in zip(pair, guns):
                mount["children"] = [gun]
            return

        directory = root / "modules"
        nodes = self.doc["nodes"]
        parents = {j: i for i, n in enumerate(nodes) for j in n.get("children", [])}
        mounts = defaultdict(list)
        for i, node in enumerate(nodes):
            if node.get("name") != "hardpoint_bar" or node.get("children"):
                continue
            j = parents[i]
            while j in parents:
                label = nodes[j].get("name", "")
                if re.fullmatch(r"[A-Z]{4}_[a-zA-Z_]+_S\d+(?:_\w+)?", label):
                    mounts[label].append(j)
                    break
                j = parents[j]
        for name, slots in mounts.items():
            # Insist on exactly this weapon class. Mounted Gatlings and
            # bespoke guns have different barrel offsets from regular guns.
            if not (directory / (name + ".glb")).is_file():
                raise ValueError(f"{self.name}: export {name}.glb into {directory}")
            gun = Scene(directory, self.code, name, standalone=True)
            try:
                tree = gun.doc["nodes"]
                axis = tree[gun.doc["scenes"][0]["nodes"][0]]
                base = tree[axis["children"][0]]
                if base["extras"][
                    "entity_name"
                ] != "EntityClassDefinition." + name or not any(
                    "_Barrel_" in tree[i]["name"] for i in base.get("children", [])
                ):
                    raise ValueError(f"Incorrect or incomplete weapon {name}")
                # The ship's root already converts Z-up into Y-up.
                axis.pop("matrix", None)
                offset = len(self.doc["materials"])
                fragments = list(gun.primitives())
                layers = {i for i, _, _ in fragments}
                for i, material in enumerate(gun.doc["materials"]):
                    if i in layers:
                        for tables in (material, material["pbrMetallicRoughness"]):
                            for field, channel in tables.items():
                                if field.endswith("Texture") and "index" in channel:
                                    key = channel["index"]
                                    extra = len(self.doc["textures"]) + len(
                                        self.extra_images
                                    )
                                    self.extra_images[extra] = gun._image_bytes(key)
                                    channel["index"] = extra
                    self.doc["materials"].append(material)
                for i in slots:
                    self.guns[i] = (offset, fragments)
            finally:
                gun.blob.close()
                gun.file.close()

    def _image_bytes(self, idx):
        a = self.doc["images"][self.doc["textures"][idx]["source"]]
        v = self.doc["bufferViews"][a["bufferView"]]
        off = self.base + v.get("byteOffset", 0)
        return self.blob[off : off + v["byteLength"]]

    def image(self, idx):
        raw = self.extra_images.get(idx) or self._image_bytes(idx)
        return Image.open(io.BytesIO(raw)).convert("RGBA")

    def _check_bindings(self):
        if self.doc.get("asset", {}).get("generator") != "starbreaker-gltf":
            return
        # Older bundled exports assigned a missing primitive the next
        # attachment's index. A Polaris nozzle could end up on an inner
        # engine panel. Check the actual mesh references before any bake.
        nodes = self.doc["nodes"]
        owners = defaultdict(set)
        for i, node in enumerate(nodes):
            if "mesh" in node and i not in self.free_items:
                owners[node["mesh"]].add(node.get("name", "").lower())
        for index, names in owners.items():
            actual = self.doc["meshes"][index].get("name", "").lower()
            if len(names) < 2 or actual not in names:
                continue
            # Screen variants reuse the same control panel quad.
            if all(name.startswith("controlpanel_screen_") for name in names):
                continue
            raise ValueError(
                f"Mesh shared by different parts: {actual} / {sorted(names - {actual})}"
            )

    def _poses(self):
        from scipy.spatial.transform import Rotation

        def local(node):
            if "matrix" in node:
                return np.asarray(node["matrix"], dtype="f4").reshape(4, 4).T
            transform = np.eye(4, dtype="f4")
            if "rotation" in node:
                transform[:3, :3] = Rotation.from_quat(node["rotation"]).as_matrix()
            if "scale" in node:
                transform[:3, :3] *= node["scale"]
            transform[:3, 3] = node.get("translation", 0)
            return transform

        result = {}

        def visit(idx, parent):
            node = self.doc["nodes"][idx]
            result[idx] = parent @ local(node)
            for child in node.get("children", []):
                visit(child, result[idx])

        for idx in self.doc["scenes"][0]["nodes"]:
            visit(idx, np.eye(4, dtype="f4"))
        return result

    def _deform(self, rig, attr, used):
        # In glTF, the skin's joint transforms are already in world space.
        # A second application of the mount matrix displaces the entire part.
        xyz = self.read(attr["POSITION"])[used]
        normal = self.read(attr["NORMAL"])[used]
        local = np.zeros((len(used), 3, 4), dtype="f4")
        weights = np.zeros(len(used), dtype="f4")
        for index in (0, 1):
            if "JOINTS_" + str(index) not in attr:
                break
            bones = self.read(attr["JOINTS_" + str(index)])[used]
            weight = self.read(attr["WEIGHTS_" + str(index)])[used].astype("f4")
            local += np.einsum("ij,ijab->iab", weight, rig[bones, :, :])
            weights += weight.sum(axis=1)
        if np.min(weights) < 1e-5:
            raise ValueError("Unbound exterior skin")
        local /= weights[:, None, None]
        return (
            np.einsum("ijk,ik->ij", local[:, :, :3], xyz) + local[:, :, 3],
            np.einsum("ijk,ik->ij", local[:, :, :3], normal),
        )

    def primitives(self):
        self._check_bindings()
        poses = self._poses()
        rigs = {}

        def walk(i, chain):
            if i in self.free_items:
                return
            node = self.doc["nodes"][i]
            nm = node.get("name", "").lower()
            chain += "/" + nm
            # The Starlifter already contains its own exhausts. This
            # unattached Freelancer nozzle is reused as a thruster marker.
            if self.name.startswith("crus_starlifter_") and nm.startswith(
                "misc_freelancer_thruster_main_"
            ):
                return
            # The two Cutlass docking collars carry a second set of leaves
            # for the extended tunnel. In flight the matching connected
            # hatches are already seated on the two inner side mounts.
            if (
                self.name in ("drak_cutlass_red", "drak_cutlass_blue")
                and re.search(r"/hardpoint_sidedoor_(left|right)_ext/", chain)
                and nm.endswith("_cutlass_dockingcollar_noroomconnector")
            ):
                return
            if re.search(
                r"proxy|/lg_(?![^/]*(?:door|cover))|/bone_lg_(?![^/]*(?:door|cover))"
                # Doors, bays and support structures are part of the exterior.
                # Centaurus mounts the lower nacelles on the housings. Aurora
                # Mk II carries both lower wings on the landing gear bases.
                # Debris nodes are detachable but intact assemblies. They
                # parent the Hornet wingtips, Nova turret and Hull cargo pads.
                r"|/dmg_|/damage|landing_?gear(?![^/]*(?:door|cover|housing|base|bay))"
                r"|/(?:anim_)?ladder(?![^/]*(?:door|cover))|/destroyed",
                chain,
            ):
                return
            world = poses[i]
            if i in self.guns:
                offset, parts = self.guns[i]
                for material_id, data, triangles in parts:
                    values = data.copy()
                    values[:, :3] = data[:, :3] @ world[:3, :3].T + world[:3, 3]
                    values[:, 3:6] = data[:, 3:6] @ np.linalg.inv(world[:3, :3])
                    yield from self.place(
                        chain, material_id + offset, values, triangles
                    )
                return
            for child in node.get("children", []):
                yield from walk(child, chain)
            if "mesh" not in node:
                return
            for sub in self.doc["meshes"][node["mesh"]]["primitives"]:
                if "material" not in sub:
                    continue
                mat = self.doc["materials"][sub["material"]]
                key = mat.get("name", "").lower()
                if not key:
                    continue
                if mat.get("extras", {}).get("semantic", {}).get("is_hidden"):
                    continue
                if re.search(
                    r"proxy|damage|invisible|hologram|shield_fx|airshield|_anim_vfx|_holo_|glass_in|_rtt_|_internal_|collision|nodraw|helper|_decal_text_|_fx_|unseen",
                    key,
                ):
                    continue
                ix = self.read(sub["indices"]).ravel()
                if not len(ix):
                    continue
                used, reindex = np.unique(ix, return_inverse=True)
                attr = sub["attributes"]
                if "skin" in node:
                    skin = node["skin"]
                    if skin not in rigs:
                        bind = self.doc["skins"][skin]
                        joints = np.array([poses[idx] for idx in bind["joints"]])
                        inverse = (
                            self.read(bind["inverseBindMatrices"])
                            .reshape(-1, 4, 4)
                            .transpose(0, 2, 1)
                        )
                        rigs[skin] = (joints @ inverse)[:, :3, :]
                    xyz, nrm = self._deform(rigs[skin], attr, used)
                else:
                    xyz = (
                        self.read(attr["POSITION"])[used] @ world[:3, :3].T
                        + world[:3, 3]
                    )
                    nrm = self.read(attr["NORMAL"])[used] @ np.linalg.inv(world[:3, :3])
                st = (
                    self.read(attr["TEXCOORD_0"])[used]
                    if "TEXCOORD_0" in attr
                    else np.zeros((len(xyz), 2), "f4")
                )
                if not np.isfinite(xyz).all():
                    continue
                yield from self.place(
                    chain,
                    sub["material"],
                    np.column_stack((xyz, nrm, st)).astype("f4"),
                    reindex.ravel().astype("u4"),
                )

        for i in self.doc["scenes"][0]["nodes"]:
            yield from walk(i, "")

    def place(self, chain, index, values, triangles):
        # The 100 series exports two internal connector leaves at the cabin
        # origin in addition to the sculpted exterior door.
        if (
            self.code in (159, 160, 161)
            and "roomconnector_breachable_openclose_ip_100i" in chain
            and chain.endswith(("/box204", "/box205"))
        ):
            return
        if self.code in (140, 141):
            # The unbound left MAV spawns under the centerline. Keep a paired
            # assembly at the mirrored socket and the real central unit.
            if chain.endswith("/600i_thruster_mav_under_rear_left"):
                return
            if chain.endswith("/600i_thruster_mav_under_rear_right"):
                mirrored = values.copy()
                mirrored[:, (0, 3)] *= -1
                yield index, mirrored, triangles.reshape(-1, 3)[:, ::-1].ravel().copy()
        yield index, values, triangles

    def group(self):
        groups = defaultdict(list)
        for m, v, idx in self.primitives():
            groups[m].append((v, idx))
        vs = {}
        indices = {}
        for m, parts in groups.items():
            offsets = np.cumsum([0] + [len(v) for v, _ in parts][:-1])
            vs[m] = np.concatenate([v for v, _ in parts])
            indices[m] = np.concatenate(
                [idx + np.uint32(k) for k, (_, idx) in zip(offsets, parts)]
            )
        lo = np.min([v[:, :3].min(0) for v in vs.values()], axis=0)
        hi = np.max([v[:, :3].max(0) for v in vs.values()], axis=0)
        return vs, indices, lo, hi


def normal(v):
    v = np.asarray(v, "f4")
    return v / np.maximum(1e-7, np.linalg.norm(v, axis=-1, keepdims=True))


def material(m, code):
    key = m.get("name", "").lower()
    p = m["pbrMetallicRoughness"]
    d = p.get("baseColorTexture", {}).get("index")
    sem = m.get("extras", {}).get("semantic", {})
    label = "_" + key.rsplit("_mtl_", 1)[-1]
    decal = sem.get("is_decal") or "_pom_" in label or "decal" in label
    color = np.asarray(p.get("baseColorFactor", [1, 1, 1])[:3]) ** (1 / 2.2) * 255
    # Swatches marked by the factory palette use the ship's panel coats.
    if "glass" in key or "tint_canopy" in key:
        tint = (27, 51, 71)
    elif decal:
        tint = (195, 207, 222)
    elif "glow" in key or "light_on" in key:
        tint = (84, 197, 240)
    elif (
        "primary" in key
        or "prim_hull" in key
        or "matte_dark" in key
        or "glossy_dark" in key
        or "paint_matte_front" in key
    ):
        tint = (67, 78, 91) if code == 301 else (61, 67, 77)
    elif "secondary" in key or "sec_hull" in key or "paint_matte_top" in key:
        tint = (112, 125, 140) if code == 301 else (100, 107, 117)
    elif "tertiary" in key or "ter_hull" in key:
        tint = (44, 101, 168) if code == 301 else (43, 91, 158)
    elif "atlas" in key or "trim" in key:
        tint = (67, 73, 83)
    elif "metal_dark" in key or "black" in key:
        tint = (36, 40, 47)
    elif "metal_mid" in key or "steel" in key:
        tint = (77, 84, 92)
    elif "white" in key:
        tint = (186, 197, 205)
    elif "red" in key:
        tint = (179, 48, 39)
    elif "yellow" in key or "warning" in key:
        tint = (194, 122, 47)
    elif np.ptp(color) > 12 and np.max(color) <= 212:
        tint = color * 0.96
    elif 12 < np.mean(color) < 187:
        tint = color * [1.0, 1.04, 1.09]
    elif "metal" in key:
        tint = (80, 87, 99)
    else:
        tint = (53, 60, 69)
    mode = (
        2
        if decal
        else 1
        if ("glass" in key or "tint_canopy" in key)
        else 3
        if "glow" in key
        else 0
    )
    if mode == 0 and ("trim" in key or "_grate_" in key):
        mode = 4
    return np.array(tint, "f4") / 255.0, d, mode


def layer(s, mat):
    key = mat.get("name", "").lower()
    if not key.startswith(s.name):
        return 0
    if "decal_pom_" in key or "_mtl_pom_" in key:
        return 1
    if "_decals_" in key or "decal_diffuse" in key:
        return 2
    if "decal_branding" in key:
        return 3
    if "glass" in key and ("cockpit" in key or "_mtl_glass_" in key):
        return 4
    return 0


def yacht_paint(name, key):
    # The old 600i material name describes the substrate under the white
    # paint. The 890 uses two meshes for the same painted outer panels.
    return (
        name in ("orig_600i", "orig_600i_touring")
        and "600i_exterior_mtl_white_metal_" in key
        and "damaged" not in key
    ) or (
        name == "orig_890jump"
        and re.search(r"890jump_ext_mtl_ext_paint_(?:mf|lf)_primary_", key) is not None
    )


def finish(scene, material, st, kind):
    """Bake metal and roughness into the spare two half-floats of body vertices."""
    pbr = material["pbrMetallicRoughness"]
    key = material["name"].lower()
    # A negative metal channel marks a powered light. Decals use this pair
    # for their original UVs and are handled in independent draw calls.
    if kind == 3:
        return np.broadcast_to(np.array([0.3, -1.0], "f4"), st.shape)
    metal = float(pbr.get("metallicFactor", 0))
    wet = bool(re.search("shiny|gloss|polished", key))
    metal_surface = bool(
        re.search("metal|machined|steel|titanium|alloy|gunmetal|chrome|bronze", key)
    )
    soft = bool(re.search("grip|fabric|rubber|plastic", key))
    param = pbr.get("metallicRoughnessTexture", {}).get("index")
    rough = float(pbr.get("roughnessFactor", 1))
    if param is not None:
        im = scene.image(param)
        im.thumbnail((96, 96))
        xx, yy = ((st % 1) * np.array(im.size)).astype("i4").T
        fields = (
            np.asarray(im)[
                np.minimum(yy, im.height - 1), np.minimum(xx, im.width - 1), 1:3
            ].astype("f4")
            / 255
        )
        rough = rough * fields[:, 0]
        # Several exported Cry materials use an all-zero blue plane. Keep
        # the authored factor for these and separate exposed metal from paint.
        if fields[:, 1].max() > 0.03:
            metal = metal * fields[:, 1]
    elif "metallicRoughnessTexture" not in pbr:
        # StarBreaker's Colors mode retains authored scalar parameters.
        rough = np.clip(rough, 0.25, 0.82)
        if not wet:
            rough = max(rough, 0.27)
    if metal_surface:
        metal = np.maximum(metal, 0.72)
    if soft:
        rough = np.maximum(rough, 0.67)
        metal = 0.0
    # Finite area emitters and the compressed mobile mesh need a roughness
    # floor to avoid single-pixel highlights during camera movement.
    result = np.empty_like(st)
    result[:, 0] = np.clip(0.23 + 0.68 * rough - (0.055 if wet else 0), 0.21, 0.87)
    result[:, 1] = np.clip(metal, 0, 0.95)
    if yacht_paint(scene.name, key):
        result[:, 0] = np.clip(0.355 + 0.085 * rough, 0.35, 0.45)
        result[:, 1] = 0.0
    if scene.name == "xian_nox_kue" and "_mtl_hull_material_" in key:
        result[:, 0] = np.clip(0.20 + 0.20 * rough, 0.24, 0.36)
        result[:, 1] = 0.81
    if scene.code in (302, 305) and "krig_l21_wolf_mtl_" in key:
        if "paint_primary" in key:
            result[:, 0] = np.clip(0.20 + result[:, 0] * 0.14, 0.225, 0.315)
            result[:, 1] = 0.88
        elif "paint_secondary" in key:
            result[:, 0] = 0.30
            result[:, 1] = 0.28
        elif "dark_glossy" in key:
            result[:, 0] = 0.24
            result[:, 1] = 0.66
    if scene.code in (211, 212) and "talon_mtl_metal_iridescent" in key:
        # RFU3 reserves values over one for angle-dependent clear finishes.
        result[:, 0] = 0.31
        result[:, 1] = 2.0
    return np.round(result * 32.0) / 32.0


def map_pieces(s, geom, dest, bindings=None, *, full_detail=False, limit=None):
    """Retain each hull decal shell and its tiling coordinates."""
    import meshoptimizer as meshopt
    from bake_flight_hulls import visible
    from bake_local_ship import ambient_visibility

    vs, ix, lo, hi = geom
    sizes = np.ptp(np.array([hi, lo]), axis=0)
    center = (hi + lo) * 0.5
    unit = np.max(sizes)
    chunks = defaultdict(list)
    plates = {}
    for m in vs:
        mat = s.doc["materials"][m]
        if bindings is None:
            value, texture, kind = material(mat, s.code)
            group = layer(s, mat)
        else:
            value, texture, kind, group = bindings[m]
        if kind == 2 and group == 0:
            continue
        if 0 < group < 4:
            if group in plates:
                assert plates[group] == texture
            plates[group] = texture
        chunks[group].append((m, value, kind, texture))
    layers = ["hull", "seams", "marks", "logo", "glass"]
    for n in [1, 2, 3]:
        pic = s.image(plates[n]) if n in plates else Image.new("RGBA", (2, 2))
        src = pic.convert("RGBA")
        src.thumbnail((1024, 1024), Image.Resampling.LANCZOS)
        src.save(dest / f"{s.code}-{layers[n]}.webp", quality=92, method=6)
    encoded = []
    faces = []
    offset = 0
    for layer_id in range(len(layers)):
        if not chunks[layer_id]:
            assert layer_id != 0
            faces.append(np.empty(0, "u4"))
            continue
        verts = []
        tris = []
        base = 0
        for m, c, kind, tex in chunks[layer_id]:
            src = vs[m]
            xyz = (src[:, :3] - center) / unit
            n = normal(src[:, 3:6])
            st = src[:, 6:8]
            paint = np.broadcast_to(c, (len(src), 3)).copy()
            if layer_id == 0 and tex is not None:
                if kind in (0, 4):
                    im = s.image(tex)
                    im.thumbnail((256, 256))
                    raw = np.array(im)
                    x, y = ((st % 1) * np.asarray(im.size)).astype("i4").T
                    rgb = (
                        raw[
                            y.clip(0, im.height - 1), x.clip(0, im.width - 1), :3
                        ].astype("f4")
                        / 255
                    )
                    if kind == 4:
                        paint = paint * 0.5 + rgb.clip(0.05, 0.57) * 0.5
                    else:
                        paint *= 0.85 + 0.32 * rgb.mean(axis=1)[:, None]
                if kind == 3:
                    paint *= 1.04
            if layer_id == 0:
                st = finish(s, s.doc["materials"][m], st, kind)
            elif layer_id == 4:
                st = np.zeros_like(st)
            verts.append(np.column_stack((xyz, n, paint, st)))
            tris.append(ix[m] + np.uint32(base))
            base += len(src)
        v = np.concatenate(verts)
        tri = np.concatenate(tris).reshape(-1, 3)
        del verts, tris
        if not full_detail and layer_id == 1 and s.code in (302, 305):
            # Discard occluded panel relief and sub-pixel rivets from the
            # handheld copy. Retain the true UVs of all remaining strips.
            pos = np.ascontiguousarray(v[:, :3])
            a, b, c = pos[tri].transpose(1, 0, 2)
            area = np.linalg.norm(np.cross(b - a, c - a), axis=1)
            tri = tri[area >= 2.8e-7]
        if not layer_id or (layer_id == 1 and s.code in (302, 305)):
            ctx = gl.create_standalone_context()
            view = visible(ctx, np.ascontiguousarray(v[:, :3]), tri)
            ctx.release()
            tri = tri[view]
        used, order = np.unique(tri.ravel(), return_inverse=True)
        v = v[used]
        tri = order.reshape(-1, 3).astype("u4")
        colors = v[:, 6:9]
        if not layer_id:
            ao = ambient_visibility(v[:, :3], v[:, 3:6], tri.ravel())
            colors *= ao[:, None] ** 1.24
        packed = np.zeros(
            len(v),
            dtype=[("p", "<i2", 3), ("n", "i1", 3), ("c", "u1", 3), ("uv", "<f2", 2)],
        )
        packed["p"] = np.rint(v[:, :3] * 64000)
        packed["n"] = np.rint(v[:, 3:6].clip(-1, 1) * 127)
        packed["c"] = np.rint(colors.clip(0, 1) * 255)
        packed["uv"] = v[:, 9:]
        packed, remap = np.unique(packed, return_inverse=True)
        tri = remap.ravel()[tri].astype("u4")
        tri = tri[
            (tri[:, 0] != tri[:, 1])
            & (tri[:, 0] != tri[:, 2])
            & (tri[:, 1] != tri[:, 2])
        ]
        original = len(tri)
        # Keep small-radius highlights on curved skins at the source tessellation.
        # On large ships the cap still leaves an independent budget for overlays.
        if not layer_id and (not full_detail or (limit and len(tri) > limit)):
            # The geometry optimizer respects split normals and color seams.
            xyz = np.ascontiguousarray(packed["p"], dtype="f4") / 64000
            dst = np.empty(tri.size, "u4")
            count = meshopt.simplify(
                dst,
                tri.ravel(),
                xyz,
                target_index_count=(limit or (119000 if s.code == 244 else 94000)) * 3,
                target_error=0.00047,
            )
            tri = dst[:count].reshape(-1, 3)
        optimized = np.empty(tri.size, "u4")
        meshopt.optimize_vertex_cache(optimized, tri.ravel(), vertex_count=len(packed))
        unique, at, rank = np.unique(optimized, return_index=True, return_inverse=True)
        first = at.argsort()
        active = packed[unique[first]]
        indices = first.argsort()[rank.ravel()].astype("u4") + np.uint32(offset)
        encoded.append(active.tobytes())
        faces.append(indices)
        print(
            s.code, layers[layer_id], len(active), len(tri), "of", original, flush=True
        )
        offset += len(active)
    spans = [len(a) for a in faces]
    idx = np.concatenate(faces)
    idx[1:] = idx[1:] - idx[:-1]
    blob = (
        struct.pack("<4sI5I", b"RFU3", offset, *spans)
        + b"".join(encoded)
        + idx.tobytes()
    )
    stream = gzip.compress(blob, compresslevel=8, mtime=0)
    (dest / f"{s.code}.hull").write_bytes(stream)
    print(s.code, "packed bytes", len(stream), flush=True)


def basis_for(angle):
    r = np.sqrt(0.5)
    matrices = {
        "side": [[0, 0, 1], [0, 1, 0], [-1, 0, 0]],
        "front": [[-1, 0, 0], [0, 1, 0], [0, 0, -1]],
        "back": [[1, 0, 0], [0, 1, 0], [0, 0, 1]],
        "top": [[0, 0, 1], [1, 0, 0], [0, 1, 0]],
        "bottom": [[0, 0, 1], [-1, 0, 0], [0, -1, 0]],
        "oblique": [
            [-r, 0, r],
            [r * 0.5, 0.8660254, r * 0.5],
            [-0.61237244, 0.5, -0.61237244],
        ],
    }
    if angle in matrices:
        return np.array(matrices[angle], dtype="f4")
    yaw, pitch = 2.29, (-0.95 if angle == "ventral" else 0.57)
    x, y = np.cos([yaw, pitch])
    a, b = np.sin([yaw, pitch])
    return np.array([[x, 0, a], [a * b, y, -x * b], [-a * y, b, x * y]], "f4")


def studio(ctx, program):
    """Read the same prefiltered probe and response table as the Android scene."""
    from OpenGL import GL

    data = gzip.decompress(
        (ROOT / "app/src/main/assets/lighting/studio.bin").read_bytes()
    )
    cube = ctx.texture_cube((128, 128), 4)
    cube.build_mipmaps()
    cube.use(4)
    offset = 0
    for level in range(8):
        size = 128 >> level
        for face in range(6):
            end = offset + size * size * 4
            GL.glTexSubImage2D(
                GL.GL_TEXTURE_CUBE_MAP_POSITIVE_X + face,
                level,
                0,
                0,
                size,
                size,
                GL.GL_RGBA,
                GL.GL_UNSIGNED_BYTE,
                data[offset:end],
            )
            offset = end
    lut = ctx.texture((64, 64), 2, data[offset:])
    lut.repeat_x = lut.repeat_y = False
    lut.use(5)
    program["studio"].value = 4
    program["splitSum"].value = 5
    return cube, lut


def graphics(ctx):
    driver = (
        ROOT / "app/src/main/java/com/refuge/next/flutter/ShipSurface.kt"
    ).read_text(encoding="utf8")

    def shader(label):
        code = driver.split("private const val " + label + ' = """', 1)[1].split(
            '"""', 1
        )[0]
        return (
            code.replace("#version 300 es", "#version 330")
            .replace("precision highp float;", "")
            .replace("highp ", "")
        )

    # Use the shipping material and shadow functions with a tight orthographic
    # camera. This comparison never reads or replaces the static gallery.
    src = shader("VERT")
    src = (
        src[: src.index("vec3 orbit(")]
        + """uniform mat3 basis;
uniform vec2 bounds;
vec3 orbit(vec3 p){return basis*p;}
"""
        + src[src.index("void main()") :]
    )
    src = (
        src[: src.index("    vec2 pointOnScreen")]
        + "    gl_Position=vec4(p.xy/bounds,-p.z,1.);\n"
        + src[src.index("    n=normal;") :]
    )
    return ctx.program(vertex_shader=src, fragment_shader=shader("FRAG"))


def preview(code, folder, out, angles, res=1300, samples=2):
    data = gzip.decompress((folder / f"{code}.hull").read_bytes())
    magic, num, *spans = struct.unpack_from("<4sI5I", data)
    assert magic == b"RFU3" and len(data) == 28 + num * 16 + sum(spans) * 4
    v = np.frombuffer(
        data,
        dtype=[("p", "<i2", 3), ("n", "i1", 3), ("c", "u1", 3), ("st", "<f2", 2)],
        offset=28,
        count=num,
    )
    pts = v["p"].astype("f4") / 64000
    vertices = np.column_stack(
        (pts, v["n"].astype("f4") / 127, v["c"].astype("f4") / 255, v["st"])
    ).astype("f4")
    idx = np.frombuffer(data, dtype="<u4", offset=28 + num * 16).cumsum(dtype="u4")
    ctx = gl.create_standalone_context()
    ctx.enable(gl.DEPTH_TEST)
    pr = graphics(ctx)
    lighting = studio(ctx, pr)
    pr["lower"].value = tuple(pts.min(0))
    pr["span"].value = tuple(np.ptp(pts, axis=0))
    pr["packedMesh"].value = 0.0
    pr["baked"].value = 1.0
    pr["matchedPaint"].value = 2.0 if code in (302, 305) else float(code not in HULLS)
    pr["materialPass"].value = 1.0
    vao = ctx.vertex_array(
        pr,
        [
            (
                ctx.buffer(vertices),
                "3f 3f 3f 2f",
                "position",
                "normal",
                "paint",
                "texcoord",
            )
        ],
        ctx.buffer(idx),
    )
    textures = []
    for j, (key, sampler) in enumerate(
        zip(["seams", "marks", "logo"], ["plan", "profile", "finish"])
    ):
        im = np.array(Image.open(folder / f"{code}-{key}.webp").convert("RGBA"))
        im[:, :, :3] = np.rint(im[:, :, :3].astype("f4") * (im[:, :, 3:] / 255.0))
        tex = ctx.texture((im.shape[1], im.shape[0]), 4, im.tobytes())
        tex.build_mipmaps()
        tex.use(j)
        pr[sampler].value = j
        textures.append(tex)
    size = 1536
    depth = ctx.depth_texture((size, size * 2))
    depth.compare_func = ""
    depth.repeat_x = depth.repeat_y = False
    depth.filter = (gl.NEAREST, gl.NEAREST)
    shadow = ctx.framebuffer(depth_attachment=depth)
    shadow.use()
    shadow.clear(depth=1.0)
    ctx.viewport = (0, 0, size, size)
    pr["depthPass"].value = 1.0
    vao.render(vertices=spans[0])
    pr["depthPass"].value = 0.0
    depth.use(3)
    pr["sunMap"].value = 3
    pr["shadowPixel"].value = 1.0 / size
    for angle in angles:
        basis = basis_for(angle)
        extent = np.max(np.abs(pts @ basis.T), axis=0)[:2]
        if angle == "oblique":
            # Retain the empty corners of the full dimensional box.
            extent = (np.abs(basis) @ np.ptp(pts, axis=0))[:2] * 0.5
        pr["basis"].write(np.ascontiguousarray(basis.T))
        pr["bounds"].value = tuple(extent * 1.004)
        dims = (res, round(res * extent[1] / extent[0]))
        fb = ctx.simple_framebuffer(tuple(n * samples for n in dims), components=4)
        fb.use()
        fb.clear()
        pr["materialPass"].value = 1.0
        pr["windowPass"].value = 0.0
        ctx.disable(gl.BLEND)
        vao.render(vertices=spans[0])
        ctx.enable(gl.BLEND)
        ctx.blend_func = (
            gl.SRC_ALPHA,
            gl.ONE_MINUS_SRC_ALPHA,
            gl.ONE,
            gl.ONE_MINUS_SRC_ALPHA,
        )
        ctx.polygon_offset = (-0.65, -3.0)
        fb.depth_mask = False
        start = spans[0]
        for j in [1, 2, 3]:
            pr["materialPass"].value = 1.0 + j
            if spans[j]:
                vao.render(vertices=spans[j], first=start)
            start += spans[j]
        fb.depth_mask = True
        ctx.polygon_offset = (0.0, 0.0)
        pr["materialPass"].value = 1.0
        pr["windowPass"].value = 1.0
        ctx.disable(gl.BLEND)
        ctx.depth_func = "<="
        if spans[4]:
            vao.render(vertices=spans[4], first=start)
        ctx.depth_func = "<"
        pic = (
            Image.frombytes("RGBa", fb.size, fb.read(components=4))
            .convert("RGBA")
            .transpose(Image.Transpose.FLIP_TOP_BOTTOM)
        )
        if samples > 1:
            pic = pic.resize(dims, Image.Resampling.LANCZOS)
        path = out / f"review-{code}-{angle}.webp"
        pic.save(path, quality=91, method=6)
        fb.release()
        print(code, angle, dims, flush=True)
    for part in lighting:
        part.release()
    ctx.release()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--glbs", type=Path, help="omit to render already packed hulls")
    parser.add_argument("--detail-limit", type=int, help="Body triangle budget")
    parser.add_argument("--resolution", type=int, default=1632)
    parser.add_argument(
        "--ids", type=int, nargs="+", choices=HULLS, default=list(HULLS)
    )
    args = parser.parse_args()
    base = args.output.resolve()
    if not any(base.is_relative_to(ROOT / root) for root in ("qa", "build")):
        parser.error("Generate into a local QA or build folder")
    hulls = base / "flight"
    views = base / "renders"
    for folder in [hulls, views]:
        folder.mkdir(exist_ok=True, parents=True)
    for code in args.ids:
        if args.glbs is not None:
            scene = Scene(args.glbs, code)
            if not any(
                node.get("name", "").lower().startswith("hardpoint_")
                and node.get("children")
                for node in scene.doc["nodes"]
            ):
                raise ValueError(f"{code}: attachments required")
            geometry = scene.group()
            print("extent", code, (geometry[3] - geometry[2]).tolist(), flush=True)
            map_pieces(
                scene,
                geometry,
                hulls,
                full_detail=bool(args.detail_limit),
                limit=args.detail_limit,
            )
            del geometry
            scene.blob.close()
            scene.file.close()
        preview(
            code,
            hulls,
            views,
            ["oblique", "top", "side", "front", "back", "ventral", "bottom"],
            args.resolution,
            2,
        )


if __name__ == "__main__":
    main()
