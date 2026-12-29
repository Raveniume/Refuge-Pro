"""Apply rigid StarBreaker exterior clip endpoints before evaluating GLB nodes.
See StarBreaker docs/star-citizen-animation-formats-whitepaper.md, sections 9, 11, 12.
"""

import struct
import zlib

import numpy as np
from scipy.spatial.transform import Rotation


def read_dba(path, name):
    """Return the named clip after matching the DBA name and range tables."""
    data = path.read_bytes()
    if data[:4] != b"#ivo":
        raise ValueError("Not a StarBreaker animation container")
    sections = struct.unpack_from("<I", data, 8)[0]
    table = struct.unpack_from("<I", data, 12)[0]
    parts = {}
    for j in range(sections):
        tag, _version, offset = struct.unpack_from("<IIQ", data, table + 16 * j)
        parts[tag] = offset
    cursor = parts[0x194FBC50] + 4
    meta = parts[0xF7351608]
    count = struct.unpack_from("<I", data, meta)[0]
    labels = data[meta + 8 + 48 * count :].split(b"\0")
    for j, raw in enumerate(labels[:count]):
        signature, n, stamp, _size = struct.unpack_from("<4sHHI", data, cursor)
        expected = struct.unpack_from("<H", data, meta + 8 + 48 * j + 6)[0]
        if (
            signature not in (b"#dba", b"#caf")
            or stamp != 0xAA55
            or n != expected
            or cursor + 12 + 28 * n > len(data)
        ):
            raise ValueError(f"Damaged animation block {j}")
        if raw.decode().lower().rsplit("/", 1)[-1] == name.lower():
            # The database groups the controller tables before the shared
            # track data. Offsets are based on the matching controller entry.
            return data[cursor:]
        cursor += 12 + 28 * n
    raise KeyError(name)


def pose_matrices(doc, clip):
    if clip[:4] == b"#ivo":
        start = clip.index(b"#caf")
    elif clip[:4] in (b"#dba", b"#caf"):
        start = 0
    else:
        raise ValueError("Expected an exterior animation clip")
    count = struct.unpack_from("<H", clip, start + 4)[0]
    ids = struct.unpack_from(f"<{count}I", clip, start + 12)
    joints = {}
    for node in doc["nodes"]:
        if node.get("name"):
            key = zlib.crc32(node["name"].encode())
            if key in ids:
                if key in joints:
                    raise ValueError(f"Duplicate joint {node['name']}")
                joints[key] = node
    if len(joints) != count:
        raise ValueError(f"Found {len(joints)} of {count} joints")
    for j, key in enumerate(ids):
        node = joints[key]
        entry = start + 12 + 4 * count + 24 * j
        nr, fr, _, ro, nt, ft, _, to = struct.unpack_from("<2H2I2H2I", clip, entry)
        if (nr and fr >> 8 != 0x82) or (nt and ft >> 8 not in (0xC0, 0xC1, 0xC2)):
            raise ValueError(f"Unsupported track for {node['name']}")
        rest = np.array(node.get("matrix", np.eye(4))).reshape(4, 4).T
        ends = []
        for end in (0, 1):
            matrix = rest.copy()
            if nr:
                offset = entry + ro + (nr - 1) * 6 * end
                bits = int.from_bytes(
                    struct.unpack_from("6s", clip, offset)[0], "little"
                )
                xyz = np.array(
                    [(bits >> k) & 32767 for k in (0, 15, 30)]
                ) / 23170.0 - np.sqrt(0.5)
                quaternion = np.insert(xyz, bits >> 46, np.sqrt(1.0 - xyz @ xyz))
                matrix[:3, :3] = Rotation.from_quat(quaternion).as_matrix()
            if nt and ft >> 8 == 0xC0:
                matrix[:3, 3] = np.frombuffer(
                    clip, dtype="<f4", count=3, offset=entry + to + end * (nt - 1) * 12
                )
            elif nt:
                offset = entry + to
                scale, bias = np.frombuffer(
                    clip, dtype="<f4", count=6, offset=offset
                ).reshape(2, 3)
                point = bias.copy()
                if ft >> 8 == 0xC1:
                    point += (
                        np.frombuffer(
                            clip,
                            dtype="<u2",
                            count=3,
                            offset=offset + 24 + end * (nt - 1) * 6,
                        )
                        * scale
                    )
                else:
                    active = np.abs(scale) < 3e38
                    tracks = np.frombuffer(
                        clip,
                        dtype="<u2",
                        count=int(active.sum()) * nt,
                        offset=offset + 24,
                    )
                    point[active] += (
                        tracks.reshape(-1, nt)[:, end * (nt - 1)] * scale[active]
                    )
                matrix[:3, 3] = point
            ends.append(matrix)
        yield node, rest, *ends


def deploy(doc, clip, required=(), *, tolerance=0.0004, offsets=None):
    updates = list(pose_matrices(doc, clip))
    names = {n["name"] for n, _, _, _ in updates}
    if not set(required).issubset(names):
        raise ValueError(f"Missing controllers {set(required) - names}")
    for node, rest, first, last in updates:
        # Empty emitter transforms do not drive a mesh or any descendants.
        if (
            (
                node["name"].startswith("contrail_")
                or node["name"].endswith("_light_emerge")
            )
            and not node.get("children")
            and "mesh" not in node
        ):
            continue
        # A few authored cargo slides have a preload travel in metres.
        # Translation allowances must not weaken the rotation check.
        travel = (offsets or {}).get(node["name"], tolerance)
        if not (
            np.allclose(first[:3, 3], rest[:3, 3], atol=travel)
            and np.allclose(first[:3, :3], rest[:3, :3], atol=tolerance)
        ):
            raise ValueError(f"Deployment start differs from {node['name']} bind pose")
        node["matrix"] = last.T.ravel().tolist()
    return names


def attach_hull_c_airlock(doc):
    """Bind fittings exported in root space to the telescoping engine room."""
    nodes = doc["nodes"]
    (entity,) = (n for n in nodes if n["name"].lower() == "misc_hull_c")
    (rear,) = (n for n in nodes if n["name"] == "Rear")

    def to_rear(node):
        if node is rear:
            return np.eye(4)
        for idx in node.get("children", []):
            child = nodes[idx]
            target = to_rear(child)
            if target is not None:
                return np.array(child.get("matrix", np.eye(4))).reshape(4, 4).T @ target
        return None

    mount = np.linalg.inv(to_rear(entity))
    names = {
        "Door_Ship_Exterior_Hull_C_Rear_Airlock",
        "MISC_Hull_C_Engineer_Console",
        "Gadget_Cabinet_kegr_fire_extinguisher_NG",
    }
    for index in list(entity["children"]):
        item = nodes[index]
        if item["name"] not in names:
            continue
        original = np.array(item["matrix"]).reshape(4, 4).T
        item["matrix"] = (mount @ original).T.ravel().tolist()
        entity["children"].remove(index)
        rear["children"].append(index)


def subtree(nodes, node):
    yield node
    for child in node.get("children", []):
        yield from subtree(nodes, nodes[child])


def set_clip_endpoint(nodes, parent, clip, reverse, tolerance):
    # A subassembly can have a compressed or neutral bind pose. Check
    # the first frame of its return clip before accepting its final pose.
    # Repeated struts and legs reuse controller names across instances.
    part = {"nodes": list(subtree(nodes, parent))}
    opened = {n["name"]: first for n, _, first, _ in pose_matrices(part, reverse)}
    motion = list(pose_matrices(part, clip))
    if not motion or len(motion) != len(opened):
        raise ValueError(f"Incomplete controller set: {parent['name']}")
    for node, _, _, last in motion:
        if not np.allclose(last, opened[node["name"]], atol=tolerance):
            raise ValueError(f"Endpoint mismatch: {node['name']}")
        node["matrix"] = last.T.ravel().tolist()


def retract_skylark_gear(doc, directory):
    for position in ("front", "left", "right"):
        name = "rsi_skylark_lg_" + position
        (root,) = (n for n in doc["nodes"] if n.get("name") == name + ".cga")
        set_clip_endpoint(
            doc["nodes"],
            root,
            (directory / (name + "_landing_gear_retract.caf")).read_bytes(),
            (directory / (name + "_landing_gear_deploy.caf")).read_bytes(),
            0.0001,
        )


def deploy_hull_modules(doc, library, *, small):
    groups = (
        [("MISC_Hull_A_Cargo_Plates", 4, "misc_hull_a_skinned_cargo_")]
        if small
        else [
            ("MISC_Hull_C_FoldingStrut_Inner", 8, "misc_hull_folding_strut_"),
            ("MISC_Hull_C_FoldingStrut_Outer", 8, "misc_hull_folding_strut_outer_"),
        ]
    )
    for name, count, prefix in groups:
        arms = [n for n in doc["nodes"] if n.get("name") == name]
        if len(arms) != count:
            raise ValueError(f"{name}: expected {count} assemblies, found {len(arms)}")
        clip = read_dba(library, prefix + "deploy.caf")
        if not small:
            reverse = read_dba(library, prefix + "retract.caf")
        for parent in arms:
            if small:
                part = {"nodes": list(subtree(doc["nodes"], parent))}
                deploy(part, clip, {"BONE_cargoplate_mount"}, tolerance=0.002)
            else:
                set_clip_endpoint(doc["nodes"], parent, clip, reverse, 0.01)
