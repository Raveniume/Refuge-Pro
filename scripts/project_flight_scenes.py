"""Assemble review candidates for the optional in-app flight catalog.

A local StarBreaker export provides the geometry, paint palette and
authoring UVs. The studio views are always written beneath the QA directory.
This stage never approves a candidate or edits the reference gallery.
"""

import argparse
import gc
import gzip
import hashlib
import json
import re
import struct
import time
from collections import Counter
from pathlib import Path
from zipfile import ZipFile, ZipInfo

import numpy as np
from bake_flight_materials import ROOT, Scene, map_pieces, preview, yacht_paint
from PIL import Image


def read(path):
    return json.loads(path.read_bytes())


def texture_key(mat):
    src = (
        mat.get("extras", {})
        .get("diffuse_tex", "")
        .replace("\\", "/")
        .lower()
        .removeprefix("data/")
    )
    return str(Path(src).with_suffix("")).replace("\\", "/") if src else ""


def kind(mat):
    # The asset prefix is the material library, not the shader. For
    # example the Razor's "decals" library also contains its carbon wings.
    key = "_" + mat["name"].lower().rsplit("_mtl_", 1)[-1]
    # The Mk I Aurora wrap uses a separate paint projection. Its flat
    # fallback texture would stamp one oversized letter across a wing.
    if mat["name"].lower().startswith("rsi_aurora_") and key.startswith("_wrap_decal_"):
        return -1
    semantic = mat.get("extras", {}).get("semantic", {})
    if (
        semantic.get("is_glass") or re.search("glass|canopy_pane|glazing", key)
    ) and not re.search("grime|tape|decal|glow|broken|dirt", key):
        return 4
    if (
        semantic.get("is_decal")
        or "decal" in key
        or "_pom" in key
        or mat.get("alphaMode") == "BLEND"
    ):
        name = texture_key(mat)
        # Vanduul surface lights are red cutouts on a ship-specific UV
        # sheet, not the generic glow volume. Preserve the alpha edges.
        if name.endswith("/vncl/textures/lrg_ship_glow_diff"):
            return 2
        # Particle effects use independent RGB masks. They are neither
        # hull decals nor colors, even when they cover most of a bike.
        if name.rsplit("/", 1)[-1] == "alpha_text" or mat["name"].lower().startswith(
            "fx_transparent_material_mtl_"
        ):
            return -1
        if re.search(
            "glow|shield|warningtape|hologra|rtt|_tile|damage|nebula|_anim|glass_dirt",
            name + " " + key,
        ):
            return -1
        if "pom" in key or "pom" in name or "line_decal" in name:
            return 1
        if re.search(
            "brand|logo|manufacturer|vinplate|font|number|letter|text_",
            Path(name).name + " " + key,
        ):
            return 3
        return 2
    return 0


class Flight(Scene):
    def group(self):
        self.assemblies = set()
        geometry = super().group()
        required = {
            "rsi_aurora_mk2": {
                f"anim_wing_{orientation}_{side}"
                for side in ("left", "right")
                for orientation in ("top", "bottom")
            },
            "rsi_constellation_mk5_centaurus": {
                f"rsi_constellation_mk5_thruster_main_{orientation}_{side}"
                for side in ("left", "right")
                for orientation in ("top", "bottom")
            },
        }.get(self.name, set())
        missing = required - self.assemblies
        if missing:
            raise ValueError(f"Missing flight geometry {sorted(missing)}")
        return geometry

    def place(self, chain, index, values, triangles):
        for part in super().place(chain, index, values, triangles):
            if len(part[2]) >= 3:
                self.assemblies.update(chain.split("/"))
            yield part

    def image(self, path):
        if isinstance(path, int):
            return super().image(path)
        with Image.open(path) as pic:
            return pic.convert("RGBA")


def coatings(scene, geometry, report, textures):
    vs, ix, _, _ = geometry
    textures = dict(textures)
    items = scene.doc["materials"]
    # Prefer detail sheets bound to the ship surface over repeating tiny
    # material groups attached to its weapons, relays or seats.
    votes = Counter()
    roles = {}
    for i in vs:
        mat = items[i]
        role = kind(mat)
        roles[i] = role
        if role not in (1, 2, 3):
            continue
        tex = texture_key(mat)
        atlas = (
            mat.get("pbrMetallicRoughness", {}).get("baseColorTexture", {}).get("index")
        )
        if atlas is not None and tex:
            textures[tex] = atlas
        if tex not in textures:
            continue
        tri = ix[i].reshape(-1, 3)
        pts = vs[i][:, :3][tri]
        area = np.linalg.norm(
            np.cross(pts[:, 1] - pts[:, 0], pts[:, 2] - pts[:, 0]), axis=1
        ).sum()
        votes[role, tex] += float(area)
    chosen = {}
    for role in [1, 2, 3]:
        options = [
            (v, n) for (r, n), v in votes.items() if r == role and n not in chosen
        ]
        if options:
            chosen[max(options)[1]] = role
    for _, tex in votes:
        if len(chosen) == 3:
            break
        if tex not in chosen:
            best = max((v, n) for (r, n), v in votes.items() if n not in chosen)
            chosen[best[1]] = min({1, 2, 3} - set(chosen.values()))

    # Assign a single pigment to each material. No image is projected onto
    # hidden geometry. Agreement with both visible orthographic silhouettes
    # gives the reference more influence over conflicting factory swatches.
    # Separate panels (doors, wing inserts, engine covers) can carry copies
    # of one paint. Use all its visible samples, including those on the
    # opposite wing. Never borrow across variants, tints or material layers.
    def pigment_key(i):
        m = items[i]
        info = m.get("extras", {})
        if roles[i] != 0 or not info.get("palette_tint"):
            return i
        palette = info.get("semantic", {}).get("palette") or {}
        return (
            m["name"],
            info.get("source_name"),
            info.get("palette_tint"),
            tuple(m["pbrMetallicRoughness"].get("baseColorFactor", [])),
            tuple(
                tuple(layer.get("resolved_color") or [])
                for layer in palette.get("layers", [])
            ),
        )

    samples_by_pigment = {}
    for i in vs:
        group = samples_by_pigment.setdefault(pigment_key(i), [])
        group.extend(report["palette"].get(str(i), {}).items())
    styles = {}
    for i in vs:
        mat = items[i]
        key = mat["name"].lower()
        role = roles[i]
        path = texture_key(mat)
        if role in (1, 2, 3) and path in chosen:
            styles[i] = (np.full(3, 0.84, "f4"), textures[path], 2, chosen[path])
            continue
        if role in (-1, 1, 2, 3):
            styles[i] = (None, None, 2, 0)
            continue
        if role == 4:
            tint = {
                130: (0.30, 0.09, 0.055),
                276: (0.66, 0.69, 0.12),
                35: (0.12, 0.15, 0.16),
                174: (0.42, 0.33, 0.15),
                222: (0.09, 0.21, 0.23),
                265: (0.17, 0.13, 0.21),
            }.get(scene.code, (0.09, 0.16, 0.21))
            styles[i] = (np.array(tint, "f4"), None, 1, 4)
            continue
        pbr = mat["pbrMetallicRoughness"]
        color = (
            np.power(
                np.clip(
                    np.asarray(pbr.get("baseColorFactor", [1.0, 1.0, 1.0]))[:3], 0, 1
                ),
                1 / 2.2,
            )
            * 255.0
        )
        gray = np.ptp(color) < 6
        technical = re.search(
            r"rubber|fabric|cable|steel|accent_light|transparent|_trim|_pom|leather|panel_base|metal|conduit|chassis|gunmetal|_bolt|pipe|_tire|_tread|hydraulic",
            key,
        )
        if ("glow" in key or "emissive" in key) and not re.search(
            "glow_trim|trim_glow|_tile|atlas", key
        ):
            if gray or color.max() < 42:
                color = np.array([70, 140, 184])
            styles[i] = (color.astype("f4") / 255.0, None, 3, 0)
            continue
        if color.mean() < 18:
            color = np.array([32, 37, 43])
        if gray and color.mean() > 228 and "white" not in key:
            color = np.array([64, 70, 77]) if technical else np.array([79, 84, 90])
        if technical:
            color = np.minimum(color, 130)
        actual = samples_by_pigment[pigment_key(i)]
        samples = []
        weights = []
        for angle, values in actual:
            ratio = report["plates"].get(angle, 0)
            if values[0] < 70 or ratio < 0.66:
                continue
            samples.append(values[1:])
            weights.append(
                values[0] ** 0.75 * ratio**3 * (1.45 if angle == "top" else 1)
            )
        # The Eclipse side photograph includes a strong reflected sky
        # that would wash out both charcoal tints and the red accents.
        # Use the authored paint factors for just those surfaces.
        if scene.name == "aegs_eclipse" and key.startswith("aegs_eclipse_mtl_paint_"):
            weights.clear()
        if weights:
            swatch = np.average(samples, axis=0, weights=weights)
            if swatch.mean() > 9:
                # The reference contains lighting. Preserve shadows and hard
                # highlights for the runtime BRDF, not the paint itself.
                scale = 0.55 if technical else 0.85
                if np.ptp(swatch) > 32 and not technical:
                    scale = 0.97
                if max(weights) < 90:
                    scale *= 0.60
                color = (1 - scale) * color + scale * (swatch * 1.15)
        # Broad swatches for the default liveries. Select by surface name,
        # never by face direction, so the finish wraps the actual geometry.
        if scene.name == "aegs_retaliator" and key.startswith(
            ("retaliator_mtl_base_dark_", "retaliator_mtl_blacks_")
        ):
            color = np.clip(color * 0.72, [26, 28, 31], [43, 45, 48])
        if (
            scene.name == "drak_caterpillar_pirate"
            and "caterpillar_exterior_mtl_" in key
        ):
            if "_painted_metal_c_" in key:
                color = np.array([145, 43, 36])
            elif "_painted_metal_a_" in key:
                color = np.array([68, 63, 57])
            elif "_painted_metal_b_" in key or "_raw_metal_a_" in key:
                color = np.array([55, 56, 58])
        if scene.name == "orig_m50":
            if "_mtl_paint_a_" in key:
                color = np.array([178, 42, 29])
            elif "_mtl_paint_b_" in key:
                color = np.array([221, 222, 223])
        if scene.name == "misc_starfarer" and "_mtl_metal_bare_" in key:
            color = np.maximum(color, [84, 91, 94])
        if scene.name == "xian_nox_kue":
            if "_mtl_hull_material_a_" in key:
                color = np.array([201, 205, 210])
            elif "_mtl_hull_material_b_" in key:
                color = np.array([124, 130, 137])
        if scene.name == "misc_prospector" and "_mtl_metal_bare_" in key:
            # Bare aluminium inherits studio reflections at runtime.
            # The reference has most of those panels in deep shadow.
            color = np.maximum(
                color, [121, 123, 126] if "_bare_a_" in key else [95, 97, 100]
            )
        if yacht_paint(scene.name, key):
            color = np.array([216, 217, 216])
        if scene.code in (211, 212) and "talon_mtl_metal_iridescent" in key:
            # Teal and purple are the two base wing finishes. Keep the
            # adjacent polymer and colder unpainted ribs independent.
            pigment = [31, 141, 102] if scene.code == 211 else [111, 62, 146]
            color = np.array(pigment) * (0.57 if "_dark_" in key else 1.0)
        if scene.code == 35 and ("hull_material_b" in key or "hull_metal_gloss" in key):
            color = color * (1.37, 0.90, 0.83)
        if scene.code == 174 and "_paint_primary_" in key:
            color = color * (1.04, 1.08, 0.87)
        if scene.code == 222:
            if "metal_secondary" in key:
                color = np.array([154, 99, 47])
            elif "panel_holographic" in key:
                color = np.array([26, 63, 69])
            elif "stone_primary" in key:
                color = np.array([46, 91, 98])
        if scene.code == 265:
            if "stone_primary" in key:
                color = np.array([41, 32, 50])
            elif "metal_secondary" in key:
                color = np.array([96, 77, 52])
            elif "paint_base" in key:
                color = np.array([29, 28, 37])
        if scene.code == 223 and "_panal_b_" in key:
            color = np.minimum(color, [190, 192, 196])
        if "rubber" in key:
            color = np.clip(color, 19, 45)
        if ("gold" in key or "bronze" in key) and np.ptp(color) < 18:
            color = np.array([150, 109, 65])
        layer_tex = pbr.get("baseColorTexture", {}).get("index")
        if layer_tex is not None and "trim" in key:
            surface = 4
        else:
            surface = 0
        styles[i] = (np.clip(color, 13, 245).astype("f4") / 255, layer_tex, surface, 0)
    return styles


def package(folder, code, target):
    with ZipFile(target, "w") as archive:
        for suffix in (".hull", "-seams.webp", "-marks.webp", "-logo.webp"):
            name = f"{code}{suffix}"
            archive.writestr(ZipInfo(name), (folder / name).read_bytes())
    return hashlib.sha256(target.read_bytes()).hexdigest()


def flight_pose(scene, clips):
    if scene.name == "rsi_skylark":
        from flight_poses import retract_skylark_gear

        if clips is None:
            raise ValueError("Skylark needs --flight-clips")
        retract_skylark_gear(
            scene.doc,
            clips / "Data/Animations/Spaceships/Ships/RSI/LandingGear/skylark",
        )
    if scene.name.startswith(("krig_l21_wolf", "krig_l22_alphawolf")):
        from bake_wolves import WOLVES, deploy_bays, verify_deployment

        if clips is None:
            raise ValueError("Wolf weapon bays need --flight-clips")
        source = 302 if scene.name.startswith("krig_l21_wolf") else 305
        directory = (
            clips
            / "Data/Animations/Spaceships/Ships/krig"
            / WOLVES[source].removeprefix("krig_")
        )
        deploy_bays(scene.doc, (directory / "Exterior/cannons_deploy.caf").read_bytes())
        verify_deployment(scene.doc, source)
    if scene.name == "rsi_aurora_mk2":
        from flight_poses import deploy

        if clips is None:
            raise ValueError("Aurora Mk II needs --flight-clips")
        (path,) = clips.rglob("rsi_aurora_mk2_wings_deploy.caf")
        deploy(
            scene.doc,
            path.read_bytes(),
            {
                f"anim_wing_{level}_{side}"
                for side in ("left", "right")
                for level in ("top", "bottom")
            }
            | {"anim_wingmount_left", "anim_wingmount_right"},
        )
    if scene.name in (
        "misc_fury",
        "misc_fury_miru",
        "misc_fury_lx",
        "misc_hull_a",
        "misc_hull_b",
        "misc_hull_c",
    ):
        from flight_poses import deploy, read_dba

        if clips is None:
            raise ValueError("Missing --flight-clips for the flight pose")
        misc = clips / "Data/Animations/Spaceships/Ships/MISC"
        if scene.name.startswith("misc_fury"):
            path = (
                misc
                / "Fury"
                / (
                    "LX/misc_fury_lx_wings_deploy.caf"
                    if scene.name.endswith("_lx")
                    else "misc_fury_wings_deploy.caf"
                )
            )
            deploy(
                scene.doc,
                path.read_bytes(),
                {"ANIM_Hinge_Lower_Right", "ANIM_Hinge_Lower_Left"},
                tolerance=0.005,
            )
        elif scene.name == "misc_hull_b":
            deploy(
                scene.doc,
                (misc / "hull_b/cargo_deploy.caf").read_bytes(),
                {"anim_slide_01_left", "anim_spindle_mainbar_01"},
                tolerance=0.003,
                offsets={"anim_spindle_mainbar_01": 0.101, "anim_slide_01_left": 0.016},
            )
        else:
            small = scene.name.endswith("_a")
            if not small:
                from flight_poses import attach_hull_c_airlock

                attach_hull_c_airlock(scene.doc)
            deploy(
                scene.doc,
                read_dba(
                    misc / ("Hull_A.dba" if small else "Hull_C.dba"),
                    scene.name + "_cargo_deploy.caf",
                ),
                {"hydraulics_rail"} if small else {"Rear", "RearCenter"},
                tolerance=0.003,
            )
            from flight_poses import deploy_hull_modules

            deploy_hull_modules(
                scene.doc, misc / ("Hull_A.dba" if small else "Hull_C.dba"), small=small
            )
    databases = {
        "drak_corsair": (
            "DRAK/Corsair.dba",
            "drak_corsair_wings_deploy.caf",
            {"wing_top_hinge", "right_wing_rotator"},
        ),
        "rsi_scorpius": (
            "RSI/Scorpius.dba",
            "wings_deploy.caf",
            {"Wing_Swivel_Bottom_Left", "Wing_Swivel_Bottom_Right"},
        ),
        "espr_talon": (
            "ESPR/Talon.dba",
            "wings_deploy.caf",
            {"feather_4_right", "feather_2_left"},
        ),
    }
    selected = next(
        (r for key, r in databases.items() if scene.name.startswith(key)), None
    )
    if selected:
        from flight_poses import deploy, read_dba

        if clips is None:
            raise ValueError("Missing --flight-clips for the flight pose")
        library, name, required = selected
        data = read_dba(clips / "Data/Animations/Spaceships/Ships" / library, name)
        deploy(scene.doc, data, required, tolerance=0.0015)


def process(
    folder, code, images, force=False, detail_limit=None, destination=None, clips=None
):
    report = read(folder / "compare" / f"{code}.json")
    destination = destination or folder
    entry = destination / "results" / f"{code}.json"
    out = destination / "baked"
    if entry.is_file() and not force:
        return
    scene = Flight(folder, code, report["name"])
    root = scene.doc["nodes"][scene.doc["scenes"][0]["nodes"][0]]
    child = scene.doc["nodes"][root["children"][0]]
    assert (
        child["extras"]["entity_name"].lower() == "entityclassdefinition." + scene.name
    )
    flight_pose(scene, clips)
    geo = scene.group()
    span = geo[3] - geo[2]
    palette = coatings(scene, geo, report, images)
    map_pieces(
        scene,
        geo,
        out,
        bindings=palette,
        full_detail=bool(detail_limit),
        limit=detail_limit,
    )
    scene.blob.close()
    scene.file.close()
    del geo, scene
    gc.collect()
    target = destination / "drafts" / f"{code}.flight"
    h = package(out, code, target)
    body = gzip.decompress((out / f"{code}.hull").read_bytes())
    magic, verts, *length = struct.unpack_from("<4sI5I", body)
    assert magic == b"RFU3" and len(body) == 28 + verts * 16 + sum(length) * 4
    item = {
        "id": code,
        "entity": report["name"],
        "hash": h,
        "bytes": target.stat().st_size,
        "vertices": verts,
        "layers": length,
        "angles": report["plates"],
        "span": [round(float(v), 5) for v in span],
    }
    entry.write_text(json.dumps(item, sort_keys=True), "utf8")
    return item


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder", type=Path)
    p.add_argument("--ids", type=int, nargs="+")
    p.add_argument("--force", action="store_true")
    p.add_argument(
        "--flight-clips", type=Path, help="Root of the extracted exterior CAF files"
    )
    p.add_argument(
        "--out", type=Path, help="Write a separate review run without copying the GLBs"
    )
    p.add_argument("--review", action="store_true")
    p.add_argument(
        "--detail-limit",
        type=int,
        help="Preserve source hull faces up to this visible triangle count",
    )
    args = p.parse_args()
    folder = args.folder.resolve()
    assert folder.is_relative_to(ROOT / "qa") or folder.is_relative_to(ROOT / "build")
    destination = (args.out or folder).resolve()
    if not (
        destination.is_relative_to(ROOT / "qa")
        or destination.is_relative_to(ROOT / "build")
    ):
        p.error("Use a QA or build directory for candidate output")
    for s in ("baked", "results", "drafts", "renders"):
        (destination / s).mkdir(exist_ok=True, parents=True)
    tex = folder / "tex/Data"
    images = {
        str(path.relative_to(tex).with_suffix("")).replace("\\", "/").lower(): path
        for path in tex.rglob("*.png")
    }
    failed = []
    for code in args.ids or sorted(
        int(path.stem) for path in (folder / "compare").glob("*.json")
    ):
        if code in (301, 244, 162, 163, 164, 302, 305):
            continue
        start = time.monotonic()
        try:
            info = process(
                folder,
                code,
                images,
                args.force,
                args.detail_limit,
                destination,
                args.flight_clips,
            )
            if args.review:
                preview(
                    code,
                    destination / "baked",
                    destination / "renders",
                    ["oblique", "top", "side", "front", "back", "ventral"],
                    524,
                    1,
                )
            print(
                "OK",
                code,
                round(time.monotonic() - start, 1),
                str(info)[:160] if info else "saved",
                flush=True,
            )
        except Exception as error:  # noqa: BLE001 - finish the batch and report every failed ID
            failed.append(code)
            print("failed", code, type(error).__name__, str(error)[:125], flush=True)
        gc.collect()
    if failed:
        raise RuntimeError(f"Could not build {failed}")


if __name__ == "__main__":
    main()
