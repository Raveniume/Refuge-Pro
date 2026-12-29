"""Build the deployed L-21 and L-22 from StarBreaker --materials all --lod 0.
Uses default attachments. Keep the top and profile stills out of the material pass.
"""

import argparse
from pathlib import Path

import numpy as np
from bake_flight_materials import ROOT, Scene, map_pieces, material, preview

WOLVES = {302: "krig_l21_wolf", 305: "krig_l22_alphawolf"}


def deploy_bays(doc, clip):
    """Apply the authored final pose in GLB parent space, including both covers.

    Read only the rigid 48-bit rotation and quantized XYZ tracks used by the
    Wolf's cannons_deploy.caf. The clip is a local build input, never an asset.
    See StarBreaker's animation formats reference, sections 9, 11 and 12.
    """
    from flight_poses import deploy

    names = {
        f"anim_{stem}_{side}"
        for side in ("left", "right")
        for stem in (
            "cannon",
            "cannon_gimbal",
            "fairing_cannon_hood",
            "adjustment_fairing_cannon_hood",
            "fairing_cannon_top_large",
            "fairing_cannon_top_small",
        )
    }
    if deploy(doc, clip, names) != names:
        raise ValueError("Unexpected Wolf controller set")


def verify_deployment(doc, code):
    """Stop a closed, misaligned or incomplete bay from replacing either view."""
    emitters = []

    def collect(i, parent, cannon=False):
        node = doc["nodes"][i]
        name = node["name"].lower()
        world = parent @ np.array(node.get("matrix", np.eye(4))).reshape(4, 4).T
        cannon = cannon or name.startswith("anim_cannon_gimbal_")
        if cannon and name.startswith("barrel_") and name.endswith("_out"):
            if not np.allclose(world[:3, 1], (0, 0, -1), atol=0.0015):
                raise ValueError(f"{code}: {name} does not point forward")
            emitters.append(world[:3, 3])
        for child in node.get("children", []):
            collect(child, world, cannon)

    for root in doc["scenes"][0]["nodes"]:
        collect(root, np.eye(4))
    count = 1 if code == 302 else 2
    if len(emitters) != count * 2:
        raise ValueError(f"{code}: missing barrel socket")
    pos = np.asarray(sorted(emitters, key=lambda v: v[0]))
    if not np.allclose(pos[:count], pos[::-1][:count] * [-1, 1, 1], atol=0.002):
        raise ValueError(f"{code}: port and starboard barrels differ")
    if not np.allclose(pos[:, 2], -3.367, atol=0.01) or np.min(pos[:, 1]) < 0.17:
        raise ValueError(f"{code}: barrels have not cleared the forward panel")
    print(code, "deployed outlets", pos.round(4).tolist(), flush=True)


class Wolf(Scene):
    def __init__(self, root, code, clips):
        super().__init__(root, code, WOLVES[code])
        folder = self.name.removeprefix("krig_")
        path = clips / folder / "Exterior" / "cannons_deploy.caf"
        deploy_bays(self.doc, path.read_bytes())
        verify_deployment(self.doc, code)
        # The ship GLB shares the barrel and hull materials. Split those
        # draw groups before baking so copper never tints an airframe panel.
        self.weapon_materials = {}
        palette = {
            "metal_tilable_brown": (
                (218, 171, 144) if code == 305 else (166, 113, 85),
                0.86,
                0.26,
            ),
            "metal_tilable_blue_grey": ((64, 70, 79), 0.77, 0.32),
            "metal_tilable_grey_matte": ((127, 129, 134), 0.78, 0.29),
            "metal_tilable_black_matte": ((51, 53, 58), 0.74, 0.39),
            "metal_tilable_yellow": ((233, 171, 60), 0.56, 0.31),
            "metal_tilable_red": ((197, 61, 56), 0.44, 0.25),
            "paint_secondary": ((185, 191, 202), 0.88, 0.31),
        }
        materials = self.doc["materials"]
        for i, mat in enumerate(list(materials)):
            tag = next((tag for tag in palette if tag in mat["name"].lower()), None)
            if not tag:
                continue
            rgb, metal, rough = palette[tag]
            self.weapon_materials[i] = len(materials)
            materials.append(
                {
                    "name": "wolf_barrel_" + tag,
                    "swatch": np.array(rgb, dtype="f4") / 255.0,
                    "pbrMetallicRoughness": {
                        "metallicFactor": metal,
                        "roughnessFactor": rough,
                    },
                }
            )

    def place(self, chain, index, values, triangles):
        # In the current export every gimbal has its own complete, rigged gun.
        if "/anim_cannon_gimbal_" in chain:
            index = self.weapon_materials.get(index, index)
        yield index, values, triangles


def bindings(s, geo):
    result = {}
    for i in geo[0]:
        mat = s.doc["materials"][i]
        key = mat["name"].lower()
        if "swatch" in mat:
            result[i] = (mat["swatch"], None, 0, 0)
            continue
        color, tex, kind = material(mat, s.code)
        layer = 0
        hull = key.startswith("krig_l21_wolf_mtl_")
        if hull and "decal_pom_a_" in key:
            layer = 1
        elif hull and "decal_diffuse_a_" in key:
            layer = 2
        elif hull and "decal_glow_unlinked_" in key:
            layer = 3
        elif hull and "glass" in key:
            layer = 4
        if layer in [1, 2, 3]:
            kind = 2
            color = np.array(
                [0.9, 0.94, 1.0] if layer == 3 else [0.78, 0.8, 0.83], "f4"
            )
        elif hull and "glow_trim" in key:
            # The black diffuse atlas includes the unlit nozzle casings. Do
            # not tint that entire assembly with the engine's emissive color.
            kind = 0
            color = np.array([73, 81, 100]) / 255.0
        elif hull and kind == 0:
            if "paint_primary" in key:
                color = (
                    np.array([179, 186, 196] if s.code == 302 else [187, 188, 194])
                    / 255.0
                )
                tex = None
            elif "paint_secondary" in key:
                color = np.array([184, 29, 37]) / 255.0
            elif "paint_tertiary" in key:
                color = np.array([131, 73, 32]) / 255.0
            elif "metal_a" in key:
                color = np.array([81, 86, 95]) / 255.0
            elif "dark_glossy" in key:
                color = np.array([29, 37, 48]) / 255.0
            elif "carbon_fibre" in key:
                color = np.array([38, 42, 49]) / 255.0
        elif not hull and "krig_" in key and kind == 0:
            if "paint_primary" in key or "grey" in key:
                color = np.array([94, 101, 116]) / 255.0
            elif "black" in key or "rubber" in key:
                color = np.array([32, 35, 41]) / 255.0
        result[i] = (color, tex, kind, layer)
    return result


def pack_detail(base, code, span):
    """Package just the verified runtime data. Keep the rig and clip local."""
    import json

    from project_flight_scenes import package

    target = base / "drafts" / f"{code}.flight"
    target.parent.mkdir(exist_ok=True)
    digest = package(base / "baked", code, target)
    manifest = base / "results" / f"{code}.json"
    manifest.parent.mkdir(exist_ok=True)
    manifest.write_text(
        json.dumps(
            {
                "id": code,
                "entity": WOLVES[code],
                "span": span,
                "hash": digest,
                "bytes": target.stat().st_size,
            },
            sort_keys=True,
        ),
        "utf8",
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--glbs", type=Path)
    parser.add_argument(
        "--clips",
        type=Path,
        help="Data/Animations/Spaceships/Ships/krig containing the two deployment clips",
    )
    parser.add_argument(
        "--ids", type=int, nargs="+", choices=WOLVES, default=list(WOLVES)
    )
    parser.add_argument("--resolution", type=int, default=1350)
    parser.add_argument("--samples", type=int, default=2)
    parser.add_argument(
        "--full-detail",
        action="store_true",
        help="Keep every exterior body triangle for the high detail scene",
    )
    args = parser.parse_args()
    if args.full_detail and not args.glbs:
        parser.error("High detail packages require the matching game export and clip")
    if args.glbs and not args.clips:
        parser.error("--glbs requires --clips")
    base = args.output.resolve()
    if not any(base.is_relative_to(ROOT / root) for root in ("qa", "build")):
        parser.error("Render into a QA or build directory")
    out = base / "baked"
    for folder in [out, base / "views"]:
        folder.mkdir(exist_ok=True, parents=True)
    for code in args.ids:
        if args.glbs:
            scene = Wolf(args.glbs, code, args.clips)
            geo = scene.group()
            print("bounds", code, geo[2], geo[3], flush=True)
            span = (geo[3] - geo[2]).astype(float).tolist()
            map_pieces(
                scene, geo, out, bindings(scene, geo), full_detail=args.full_detail
            )
            scene.blob.close()
            scene.file.close()
            del scene, geo
        preview(
            code,
            out,
            base / "views",
            ["oblique", "top", "side", "front", "back", "ventral", "bottom"],
            args.resolution,
            args.samples,
        )
        if args.full_detail:
            pack_detail(base, code, span)


if __name__ == "__main__":
    main()
