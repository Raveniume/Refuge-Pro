# Asset sources

## Launcher mark (2026-11-09)

User requested a deep navy background and the RSI mark shown in their reference.
The Android vector retains the paths and silver/orange colors of RSI's public
`robertsspaceindustries_multicolor_simplified-1200d799.svg`, with only a uniform
scale and translation into the adaptive-icon safe zone. Background: `#102439`.

Source: https://cdn.robertsspaceindustries.com/orion-v3/logotypes/robertsspaceindustries_multicolor_simplified-1200d799.svg

RSI / Roberts Space Industries is the source brand; this does not change the
application's RefugeNext name or make it an official RSI application.

## Erkul equipment glyphs

Added the public website's original `icons/power/missiles.png`, `mounts.png`,
and `bombs.png` from https://www.erkul.games/. They supplement the existing
weapons/shields/coolers/radar/power assets. Use the component's actual type for
the icon; do not reuse the gun glyph for missiles, or quantum for flight blades.
Source silhouettes are retained; Compose applies the Refuge semantic tint.

## Inventory image fallbacks

The bundled M80 image and the rasterized ship placeholder in `flutter_chrome/assets/hangar/` come from Refuge Pro’s existing Android drawable resources. The generic silhouette marks a missing image. The M80 photograph is used only for the corresponding ship. Android and Flutter use the same source artwork.

## Chinese type

Refuge registers the owner’s local PingFang files with Flutter at startup. The installer maps SC Regular, Medium, Bold and Heavy to weights 400, 500, 600 and 700. The supplied SC files contain different outlines but report the same weight; only the staged device copies receive corrected OpenType weight metadata. Traditional Chinese devices use the TC family. The Settings font importer supports user-owned PingFang SC, TC and HK OpenType faces via Android’s document picker. The supplied faces carry OS/2 fsType 4. The APK includes no font files from this pack and falls back to installed system fonts when the pack is absent. See [the build guide](BUILD.md).
