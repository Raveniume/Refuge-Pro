"""Build the compact studio light probe and GGX split-sum BRDF used in ship previews.

Requires NumPy. The environment is authored in linear light. All integration is
offline so an orbit gesture only needs a cube lookup and one two-channel lookup.
"""

import gzip
from pathlib import Path

import numpy as np

OUTPUT = Path(__file__).resolve().parents[1] / "app/src/main/assets/lighting/studio.bin"
WIDTH = 128
LUT = 64


def unit(v):
    return v / np.maximum(1.0e-7, np.linalg.norm(v, axis=-1, keepdims=True))


def panels(direction):
    y = direction[:, 1]
    sky = (y * 0.5 + 0.5)[:, None]
    value = np.array([0.009, 0.013, 0.021]) + sky**3.4 * np.array([0.15, 0.184, 0.25])
    value += np.maximum(0, -y - 0.54)[:, None] * np.array([0.086, 0.105, 0.122])
    for axis, hw, hh, color, feather in [
        ((-0.26, 0.96, -0.35), 1.23, 0.29, (4.4, 4.75, 5.3), 0.235),
        ((-0.32, 0.74, 0.60), 1.7, 0.029, (5.75, 5.77, 5.82), 0.032),
        ((0.65, 0.27, -0.87), 0.66, 0.15, (5.2, 6.4, 7.4), 0.096),
        ((-0.889, 0.24, -0.68), 0.14, 0.6, (1.4, 1.64, 1.9), 0.065),
        ((-0.66, 0.225, 0.7), 0.175, 0.55, (1.12, 1.18, 1.32), 0.17),
        ((0.98, 0.14, 0.11), 0.081, 0.94, (3.8, 3.6, 3.3), 0.048),
        ((0.79, 0.13, 0.42), 0.03, 0.92, (2.76, 2.46, 2.2), 0.021),
        ((0.02, -0.64, -0.73), 1.5, 0.14, (1.3, 1.45, 1.85), 0.145),
        ((-0.15, -0.65, 0.85), 1.05, 0.09, (0.64, 0.69, 0.78), 0.074),
    ]:
        n = unit(np.asarray(axis))
        tangent = unit(np.cross([0, 1, 0], n))
        binormal = np.cross(n, tangent)
        depth = direction @ n
        d = np.maximum(
            np.abs(direction @ tangent) / hw, np.abs(direction @ binormal) / hh
        )
        edge = np.clip((depth - d) / feather + 0.5, 0, 1)
        value += (edge * edge * (3 - 2 * edge))[:, None] * color
    return value


def half_vectors(count, rough):
    # Stratify azimuth and sample the GGX normal distribution by its inverse CDF.
    a = np.arange(count, dtype=np.uint32)
    u = np.zeros(count)
    for i in range(int(np.log2(count))):
        u += ((a >> i) & 1) * (0.5 ** (i + 1))
    u += 0.5 / count
    phi = 2 * np.pi * (a + 0.5) / count
    cosine = np.sqrt((1 - u) / (1 + (rough**4 - 1) * u))
    radial = np.sqrt(1 - cosine**2)
    return np.column_stack((np.cos(phi) * radial, np.sin(phi) * radial, cosine))


def faces(dim):
    u, v = np.meshgrid(
        (np.arange(dim) + 0.5) * 2 / dim - 1, (np.arange(dim) + 0.5) * 2 / dim - 1
    )
    p = np.ones_like(u)
    # GL_TEXTURE_CUBE_MAP face order and v conventions.
    return unit(
        np.stack(
            [
                np.stack(axes, axis=-1)
                for axes in (
                    (p, -v, -u),
                    (-p, -v, u),
                    (u, p, v),
                    (u, -p, -v),
                    (u, -v, p),
                    (-u, -v, -p),
                )
            ]
        ).reshape(-1, 3)
    )


def convolve(level):
    rays = faces(WIDTH >> level)
    if level == 0:
        return panels(rays)
    rough = level / np.log2(WIDTH)
    h = half_vectors(2 ** min(12, 4 + level * 2), rough)
    light = 2 * h * h[:, 2:3] - np.array([0.0, 0.0, 1.0])
    light = light[light[:, 2] > 0]
    x = unit(np.cross(np.where(abs(rays[:, 1:2]) < 0.97, [0, 1, 0], [0, 0, 1]), rays))
    basis = np.stack([x, np.cross(rays, x), rays], axis=1)
    result = []
    for start in range(0, len(rays), 64):
        ds = light @ basis[start : start + 64]
        hdr = panels(ds.reshape(-1, 3)).reshape(ds.shape)
        result.append(np.sum(hdr * light[:, 2:3], axis=1) / light[:, 2].sum())
    return np.concatenate(result)


def brdf():
    cos_v = (np.arange(LUT) + 0.5) / LUT
    v = np.column_stack((np.sqrt(1 - cos_v**2), np.zeros(LUT), cos_v))
    result = []
    for rough in cos_v:
        h = half_vectors(2048, rough)
        vdh = np.maximum(0, v @ h.T)
        ndl = np.maximum(0, 2 * vdh * h[:, 2] - cos_v[:, None])
        a2 = rough**4
        v_term = ndl * np.sqrt((1 - a2) * cos_v[:, None] ** 2 + a2)
        l_term = cos_v[:, None] * np.sqrt((1 - a2) * ndl**2 + a2)
        weight = 2 * ndl * vdh / np.maximum((v_term + l_term) * h[:, 2], 1.0e-9)
        f = (1 - vdh) ** 5
        result.append(
            np.column_stack(((weight * (1 - f)).mean(1), (weight * f).mean(1)))
        )
    return np.stack(result)


def generate():
    # Square-root encoding keeps broad dark gradients smooth in RGBA8 storage.
    probe = []
    for level in range(8):
        hdr = convolve(level)
        rgb = np.rint(np.sqrt(np.clip(hdr / 8, 0, 1)) * 255).astype("u1")
        probe.append(np.column_stack((rgb, np.full(len(rgb), 255, "u1"))).tobytes())
    rg = np.rint(brdf().clip(0, 1) * 255).astype("u1")
    data = b"".join(probe) + rg.tobytes()
    OUTPUT.parent.mkdir(exist_ok=True)
    OUTPUT.write_bytes(gzip.compress(data, compresslevel=9, mtime=0))
    print(len(data), OUTPUT.stat().st_size)


if __name__ == "__main__":
    generate()
