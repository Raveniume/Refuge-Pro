"""Lossless subsets of the shared Starlifter UV stream.

Vertices and triangles keep the source order. The two selection maps never
infer a hardpoint from position or material. A rebuild with a different
source mesh fails if any vertex, normal, UV, triangle or pane does not match.
"""

import gzip
import hashlib
import struct
from array import array


def header(data):
    signature, n, length, glass = struct.unpack_from("<4sIII", data)
    if not (
        0 < n <= 1100000
        and 0 < glass <= length <= 5100000
        and not (length % 3 or glass % 3)
    ):
        raise ValueError("Invalid transport ranges")
    if signature == b"RUV1" and len(data) == 16 + n * 28 + length * 4:
        return n, length, glass
    raise ValueError("Unexpected base mesh")


def restore(subset, base):
    count, all_indices, _ = header(base)
    magic, target, length, glass = struct.unpack_from("<4sIII", subset)
    if (
        magic != b"RUV2"
        or len(subset) != 48 + (count + 7) // 8 + (all_indices // 3 + 7) // 8
    ):
        raise ValueError("Unexpected subset")
    data = bytearray(struct.pack("<4sIII", b"RUV1", target, length, glass))
    mapping = array("i", [-1]) * count
    j = 0
    for i in range(count):
        if subset[48 + (i >> 3)] & (1 << (i & 7)):
            data.extend(base[16 + i * 28 : 16 + (i + 1) * 28])
            mapping[i] = j
            j += 1
    start = 48 + (count + 7) // 8
    if j != target:
        raise ValueError("Bad vertex count")
    pos = 16 + 28 * count
    for i in range(all_indices // 3):
        if subset[start + (i >> 3)] & (1 << (i & 7)):
            a, b, c = struct.unpack_from("<3I", base, pos + 12 * i)
            data.extend(struct.pack("<3I", mapping[a], mapping[b], mapping[c]))
    header(data)
    if hashlib.sha256(data).digest() != subset[16:48]:
        raise ValueError("Transport bytes changed")
    return bytes(data)


def read_mesh(directory, code):
    def load(i):
        return gzip.decompress((directory / f"{i}.uvmesh.gz").read_bytes())

    return load(code) if int(code) == 164 else restore(load(code), load(164))


def pack_variants(directory):
    import numpy as np

    def unpack(data):
        count, length, _ = header(data)
        return (
            np.frombuffer(data, dtype="V28", count=count, offset=16),
            np.frombuffer(data, dtype="<u4", count=length, offset=16 + count * 28),
        )

    def mask(pool, part):
        enabled = np.zeros(len(pool), dtype="u1")
        rank = np.empty(len(part), dtype="<u4")
        j = 0
        for i, v in enumerate(pool):
            if v == part[j]:
                enabled[i] = 1
                rank[j] = i
                j += 1
                if j == len(part):
                    break
        if j != len(part):
            raise ValueError("Variant is not an ordered subset of the shared model")
        return rank, np.packbits(enabled, bitorder="little").tobytes()

    source = read_mesh(directory, 164)
    points, indices = unpack(source)
    pending = {}
    for code in (162, 163):
        file = directory / f"{code}.uvmesh.gz"
        original = gzip.decompress(file.read_bytes())
        vertices, faces = unpack(original)
        mapping, vertex_map = mask(points, vertices)
        _, tri_map = mask(indices.view("V12"), mapping[faces].view("V12"))
        compact = (
            b"RUV2"
            + original[4:16]
            + hashlib.sha256(original).digest()
            + vertex_map
            + tri_map
        )
        if restore(compact, source) != original:
            raise ValueError(f"Could not reconstruct {code}")
        pending[file] = gzip.compress(compact, compresslevel=9, mtime=0)
    for file, packed in pending.items():
        file.write_bytes(packed)
