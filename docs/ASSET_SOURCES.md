# Asset sources

## 5.6 field guide

- [Star Citizen Wiki API](https://api.star-citizen.wiki/) supplies the eight 5.0.0-LIVE.13486822 Wiki groups. The build includes 308 vehicle records, 178 ship weapons, 481 personal weapons, 106 attachments, 67 shields, 77 coolers, 84 power plants and 57 quantum drives. Filters hide event-only variants. Both page sizes returned the same 178 unique ship weapon IDs, including [the Banu CF-227](https://api.star-citizen.wiki/api/vehicle-weapons/dfe5aeb2-3b56-422b-ba88-f165e827facd). The server counted 177. The importer accepts this one mismatch only for the named build and record.
- The 7,505-entry search file is a generated lookup over the public data below. It contains localized terms, thumbnail references and identifiers for opening the correct detail page.
- [UEX public API](https://uexcorp.space/api/documentation) supplies terminals, commodity names and reports, equipment counters, purchase and rental quotes, and refinery process ratings. [Item price details](https://uexcorp.space/api/documentation/id/get_items_prices/) and [commodity price details](https://uexcorp.space/api/documentation/id/get_commodities_prices/) carry release tags unavailable on the bulk endpoints. The projection checks product, terminal, record, update time and release. The client requests updates with no RSI session. A reported price does not guarantee in-game availability.
- [SCMDB](https://scmdb.net/) supplies the 5.0.0-live.13486822 mission, ore, refinery, gear and blueprint tables. [SCMDB_zh_cn](https://github.com/Walkersifolia/SCMDB_zh_cn) supplies the matching language records. [SCM](https://scm.flowcld.com/) supplies the 5.0.0 recipe catalog. Joins use blueprint GUIDs. The same equipment build from [Erkul](https://www.erkul.games/) disambiguates conflicting vehicle and component IDs. Erkul remains the only source of editable ship loadouts.
- [Loot Verse](https://loot-verse.com/) supplies names and thumbnail links. A 5.0.0 illustration can use a matching UUID, or a unique title for a store-only product. The shopping browser reuses the local inventory photos for 76 personal weapons and finishes by UUID or unique full name. An illustration never establishes a statistics, inventory or loadout join. The 17 new Tripwire and Debonair inventory photos are unmodified 512 px WebP files from Loot Verse, matched by class name and game ID. They are distinct from the side-view diagrams. No player profiles are included. The 5.0.0-LIVE.13468618 drop table covers 1,891 public equipment records. It is a different build from the Wiki and remains location guidance. Weapon profiles and prices are checked separately.
- [Star Citizen Wiki ore quality](https://starcitizen.tools/Ore_quality) and the [Beryl (Raw) record](https://api.star-citizen.wiki/commodities/beryl-raw) were used to check the discrete ore qualities. Rock-type weight, ore percentage within one rock and material quality are separate fields.

## Store product descriptions

RSI's `StoreCatalogue` response supplies the SKU and its `excerpt`. The app uses that offer text before the optional `body` and applies the same versioned translation dictionary as RefugeNext. Cached entries without a description are eligible for a read of that specific SKU in the current catalog. [RefugeNext catalog translation](https://github.com/summerkirakira/RefugeNext/blob/aacadfdbe42c6746366d08649a1047228dec84f5/lib/src/repo/catalog.dart), [Upstream detail view](https://github.com/summerkirakira/RefugeNext/blob/aacadfdbe42c6746366d08649a1047228dec84f5/lib/src/widgets/shop/shop_page/catalog_detail_bottomsheet.dart).

The December 26 public catalog check covered 666 distinct offers. Each has a Chinese description. These use the SKU, trimmed title and hash of the normalized [RSI store](https://robertsspaceindustries.com/en/store/pledge) text. Original names and conditions are left unchanged in English mode. The ten previous offer-specific entries remain available for matching restricted offers. To replay, point REFUGE_PUBLIC_STORE_LISTING at a JSON array of public id, title, excerpt and body fields when running the Android unit tests. No session is required.

Wiki profiles use the exact vehicle model. Paints use the complete hull and finish, a paint class and an unambiguous Wiki item UUID. The four offline livery notes are summaries of the bilingual source items, bound to the corresponding RSI SKU and full title. Distinct RSI offer text is retained. [Hyun Hyaotan](https://api.star-citizen.wiki/api/v2/items/586ab8b3-755e-4731-8ea1-786683b0e167), [Marauder Aquamarine](https://api.star-citizen.wiki/api/v2/items/9d973c41-017c-41d0-87ff-5f867d29592b), [Galaxy Magnitude](https://api.star-citizen.wiki/api/v2/items/44fcb35f-86d3-4895-b67f-874dc5f959cb), [Sabre Blue Steel](https://api.star-citizen.wiki/api/v2/items/4bd11d40-f5e8-4cee-9e6e-1932f507cc00).

## Launcher mark (2026-11-09)

User requested a deep navy background and the RSI mark shown in their reference.
The Android vector retains the paths and silver/orange colors of RSI's public
`robertsspaceindustries_multicolor_simplified-1200d799.svg`, with only a uniform
scale and translation into the adaptive-icon safe zone. Background: `#102439`.

Source: https://cdn.robertsspaceindustries.com/orion-v3/logotypes/robertsspaceindustries_multicolor_simplified-1200d799.svg

RSI / Roberts Space Industries is the source brand; this does not change the
application's RefugeNext name or make it an official RSI application.

## Item translations

The bundled hangar dictionary is [RefugeNext translation 1.2.6](https://image.biaoju.site/starcitizen/translation/translation.1.2.6.json), version code 62 with 8,577 entries (SHA-256 `1f42453f64f61cf0f8475576351f5bdcb0f2d2ce4bf9694afac3e9d370c8b859`). The updater checks the same version manifest as RefugeNext. Direct dictionary entries take priority over derived event years and equipment finishes. The separate [game item table](https://github.com/summerkirakira/RefugeNext/blob/e9900901e291b9ad8c60124c8ddaa637f975c68f/assets/data/item_names.json) supplies class-name and commodity lookups.

## Offline ship fitting

The offline Wiki fitting directory in `app/src/main/assets/data/wiki_loadouts.json` comes from the public [Star Citizen Wiki API](https://api.star-citizen.wiki/). It contains ship UUIDs, editable hardpoints, stock component UUIDs, compatibility limits and performance measurements for Avenger Stalker, Gladius and Arrow. The component records come from `/api/vehicle-items/{uuid}` on the same game build as the ships. Run `python scripts/update_wiki_loadout_sample.py` with Requests installed to refresh the projection. The app uses the downloaded directory when available and keeps drafts separate by source, ship and game build.

## Erkul equipment glyphs

Added the public website's original `icons/power/missiles.png`, `mounts.png`,
and `bombs.png` from https://www.erkul.games/. They supplement the existing
weapons/shields/coolers/radar/power assets. Use the component's actual type for
the icon; do not reuse the gun glyph for missiles, or quantum for flight blades.
Source silhouettes are retained; Compose applies the Refuge semantic tint.

## Inventory image fallbacks

The bundled M80 image and the rasterized ship placeholder in `flutter_chrome/assets/hangar/` come from Refuge Pro’s existing Android drawable resources. The generic silhouette marks a missing image. The M80 photograph is used only for the corresponding ship. Android and Flutter use the same source artwork.

## Chinese type

Refuge registers the owner’s local PingFang files with Flutter at startup. The installer maps SC Regular, Medium, Bold and Heavy to weights 400, 500, 600 and 700. The supplied SC files contain different outlines but report the same weight; only the staged device copies receive corrected OpenType weight metadata. Traditional Chinese devices use the TC family. The desktop installer accepts the owner’s local PingFang files for a connected device. Existing private fonts survive app updates. The supplied SC Medium font identifies Apple as its copyright holder, carries OS/2 fsType 4, and marks distribution as prohibited in OpenType name record 13. The public APK includes no font files from this pack and falls back to installed system fonts when the pack is absent. See [the build guide](BUILD.md).

A local-only personal variant embeds seven locally supplied SC and TC faces. Its source set exists only when explicitly enabled by the personal build script. The regular release asset tree does not read these files.

## RSI store badges

The concierge eagle comes from the official [Orion ConciergeIcon](https://cdn.robertsspaceindustries.com/orion-v3/icons/concierge-a01fde4a.svg). The app renders the eagle on the store card’s gold diamond. RSI's public [store client](https://static.robertsspaceindustries.com/plt-client/assets/main-DIqxwyK7.js) declares `TySku.productId`, `isVip`, `isWarbond`, and `tags.name`. The catalog uses the parent product ID for category, the VIP flag for the concierge mark, and explicit promotion tags for captions. An old cache retains its category subtitle but lacks the VIP flag and tags until a successful catalog refresh.

## Ship illustrations

[SC Org.Tools](https://scorg.tools/ship-information) supplies ship identities, measurements and projections. The [Hangar Link fleet canvas](https://hangar.link/fleet/canvas) and its [public manifest](https://hangar.link/ships.json) provide the default oblique renders and available fallback angles. Rebuild the URL index with `python scripts/update_ship_views.py`. The builder checks public image headers. Variants without a reliable match omit the view.

The [vmxeo gallery](https://ko-fi.com/vmxeo/gallery) and [the artist’s RSI Community Hub profile](https://robertsspaceindustries.com/community-hub/user/vmxeo) are the artwork sources. The [Perseus post](https://ko-fi.com/i/IA0A11RIG9C) is linked to the artist’s corresponding Hub media. Run `python scripts/update_vmxeo_gallery.py` to refresh the index. The public Hub feed had five pages. The Ko-fi feed could not be fully enumerated. Its 480 px previews are separate from original files.

Only link metadata ships with the app. Artwork stays on the original hosts. Hold a gallery tile to open the source. Small previews are loaded as needed, and tapping a high-resolution item downloads the original to the local image cache. Large textures use a bounded base image and a region decoder for the current zoom viewport. Open images are protected from cache eviction until dismissal.

### Artwork matching and scale

The default official variant’s `scaleIso / scaleTop` on [Hangar Link](https://hangar.link/ships.json) sets the image span relative to the vessel length. The projection uses a 45° azimuth and 30° elevation. The result is a visual estimate. Wiki measurements form one complete triplet. When absent, all three dimensions come from SC Org.Tools. The index corrects specific transpositions by exact model and raw values.

The [600i Explorer pair](https://ko-fi.com/i/IA0A817HQ0K) is also available in [vmxeo’s two-image post](https://www.reddit.com/r/starcitizen/comments/1heybsw/). The index uses author-posted media in order. Credits and original post links are retained for each group. The browser entry remains available from the gallery.

[Best in Show artwork](https://starcitizen.tools/Ship_Showdown) is indexed by `scripts/update_bis_art.py`. The bundled `bis_art.json` records individual file pages, artists and licenses. The [2951 600i](https://starcitizen.tools/File:600i_BIS2951_in_space_-_Isometric.jpg) image is by Weehamster, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). A paint does not change the base hull's projection.

## Public ship models and factory loadouts

The [RSI 400i page](https://robertsspaceindustries.com/en/pledge/ships/400i/400i) is an example of an official holoviewer. The public catalog supplies the media.ctm links in `holoviews.json`. Run `python scripts/update_holoviews.py` to rebuild the link index. Reference plates and compressed fallback geometry remain separate from the versioned flight models. The Android runtime loads prepared meshes from the project cache or its pinned revision.

The Kotlin reader follows the OpenCTM v5 format. [js-openctm](https://github.com/jcmellado/js-openctm/blob/master/src/ctm.js) was consulted as a format reference. [XZ for Java](https://tukaani.org/xz/java.html) provides the LZMA reader in org.tukaani:xz 1.10.

The [Erkul LIVE catalog](https://cdn.erkul.games/LIVE/catalog.bin) supplies the offline ship and component snapshot. Run `python scripts/update_stock_fittings.py` to rebuild stock_fittings.zip. It contains ship records, mount hierarchies, components and their reverse index, with no account data. Dimensions use positive stock extents from matching ships where the older data is unreliable.

The upstream [RefugeNext account code](https://github.com/summerkirakira/RefugeNext/blob/85a08127457dec125c6837f120f44521a0a51780/lib/src/funcs/rsi_web_session.dart) and its promotion and Luminalia operations were reviewed for behavior. This app uses an optional local Android Keystore envelope and requires confirmation for each claim.

## Packed cargo and flight data

[Erec's original charts](https://robertsspaceindustries.com/community-hub/post/ship-cargo-grid-reference-sheets-fTX3VoNJNa2qQ) are retired. The [D5.0 community guide](https://github.com/frosty024/Cargo_Grid_Reference_Guide/releases/tag/5.0.0) is the carton-count reference for the named layouts in `scripts/cargo_layouts.py`. The app draws its own diagram. It includes no pages from the guide.

Run `python scripts/update_ship_charts.py` with requests to rebuild `ship_charts.json`. [Star Citizen Wiki vehicles](https://api.star-citizen.wiki/api/vehicles) supply UUIDs, total mass and validated grid dimensions. [sc-cargo.space secured grids](https://github.com/sccargospace/sc-cargo.space/tree/1a09a8e32a105fe0ea65c24b8319a006b3b74ffe/src/grids) provide relative bay locations. The MIT notice ships in `assets/notices/sc-cargo.space.txt`. The generator adapts bay orientation and loading limits and checks occupancy, capacity and reference mixes. MPUV Cargo and Galaxy Cargo use the updated capacities from the guide. The results describe one secured loading arrangement. They do not model free stacking, door clearance or a guaranteed loading sequence.

The [Erkul calculator](https://www.erkul.games/live/calculator) informed the power controls. Flight estimates use the stock controller and thrust data. The [upstream planner](https://github.com/summerkirakira/RefugeNext/blob/85a08127457dec125c6837f120f44521a0a51780/lib/src/services/ccu_planning_service.dart) was consulted for upgrade planning behavior.

`scripts/bake_local_ship.py` accepts a local [StarBreaker GLB export](https://starbreaker.app/wiki/exporting-ships/) for fallback geometry. It uses NumPy and ModernGL for transform, material and occlusion processing. Raw inputs stay local.

## Flight pose and measured bounds

The [RSI matrix](https://robertsspaceindustries.com/en/ship-matrix) identifies the gallery. `ship_frames.py` computes the displayed dimensions from the packed vertices used by the selected variant. In display space length follows Z, beam X and height Y. The source scale converts each span to metres, rounded to centimetres. The digest also binds the pivot and camera fit to that asset. Missing scale information falls back to one complete set of catalog figures.

StarBreaker 0.4.0 exports are checked for accidental mesh sharing between unrelated nodes. The scene keeps installed parts on their real parents, including both lower Centaurus engines on the gear housings, the four Aurora Mk II wings and the MISC freight decks. Standalone gun exports from the same build supply the complete assembly when the ship contains only a base. When measuring source CTMs for fallback meshes, use the first 18 hex digits of each URL’s SHA-256 plus `.ctm` under the input directory for `ship_frames.py --ctm`.

Run `python scripts/review_ship_models.py` on the decoded public models. Add `--personal` to read baked geometry back from the local APK. The tool uses NumPy, Pillow and ModernGL. It validates the index range and normal lengths and renders both sides, the lower oblique view, belly, stern and upper oblique view. Images cover the actual surface with no projected photographs. Thumbnail inspection and geometry validation are distinct from a device test.

The Hercules baking script reads an owner-supplied FBX and three textures from a user-selected folder. The cockpit and A2 wing mounts come from a local [StarBreaker entity export](https://starbreaker.app/reference/cli/). Only the derived meshes and three WebP material maps ship in the APK. The FBX, original textures and game extracts stay local. Variant names and external turret roles were checked against the [RSI ship matrix](https://robertsspaceindustries.com/en/ship-matrix) and the vehicle data.

## 5.0.0 weapon side views

Stock geometry comes from local Star Citizen 5.0.0-LIVE.13486822 data using [StarBreaker CLI 0.4.0](https://github.com/diogotr7/StarBreaker/releases/tag/v0.4.0). The portrait uses the original rig, including its bind matrices, rather than a flattened export. The renderer projects sight, barrel and underbarrel anchors with the same orthographic camera used for the gun. The annotations describe the measured bounding box of the assembled game model in centimetres, without camera tilt. The Wiki item table supplies the build-specific port sizes. Where the model has no matching attachment node only the slot label appears. Manufacturer marks are from the game UI. VOLT uses its text name and unknown makers have no mark.

Use `scripts/export_armory.py` for the input folder, `scripts/render_armory.py <folder>/fixed <folder>/render` and `scripts/bake_armory.py <folder>/render <weapons.json> app/src/main/assets/armory`. Artwork is deduplicated by its encoded bytes. The inventory and names stay separate per item even if a finish has no custom palette or material. No extracted source scene or executable is packaged. Display geometry is separate from DPS and distance data.

## 5.0.0 data and telemetry

The [RSI Telemetry API](https://developers.robertsspaceindustries.com/sc/sdk/5.0.0/telemetry/) defines the gRPC methods and field numbers used by the Android client. The [RefugeNext LAN dashboard](https://github.com/summerkirakira/RefugeNext/tree/1c1bf0580f19b308aa6a67fae0135583bd09ef47/lib/src/lan) provided a functional reference for controls and reconnect behaviour. Refuge Pro talks directly to the game in LAN mode using a Kotlin client. It does not use RefugeLAN pairing, desktop identity files or desktop credentials.

The [Loot Verse](https://loot-verse.com/) LIVE snapshot provides the loot contexts, ship and NPC associations, UEX shopping locations and weapon falloff breakpoints. The site's Simplified Chinese terms and game labels credit [SCToolBox](https://git.scbox.xkeyc.cn/SCToolBox/LocalizationData). `scripts/project_loot.py <workspace> --fetch` reads public data without executing site scripts. Only inventory classes relevant to this app are indexed. A container probability applies to a particular configuration. It is not the probability for the whole location.

The [SCM](https://scm.flowcld.com/) list and item detail records are associated with [SCMDB](https://scmdb.net/) by blueprint record GUID and matching release. A direct link uses a contract ID or one of its definition IDs. Mission strings are matched against the [SCMDB Simplified Chinese project](https://github.com/Walkersifolia/SCMDB_zh_cn). The compact release snapshot uses the public LIVE build. `scripts/project_references.py` produces the offline lookup tables from verified pages. Different full build numbers remain separate. SCM's release number has no build suffix.

## Flight scenes, v5.6

The [reviewed flight catalog](https://github.com/Raveniume/Refuge-Pro/tree/f1bbb70dcaf854fb7828e70d1dca5ce1e4832252/model_data/flight) uses the game class and LIVE build to identify each model. The Galaxy, Meteor and three Hercules variants have complete local geometry. The other 303 files each contain one packed mesh and three WebP layers. The transfer tries the original raw URL, jsDelivr and finally the unauthenticated [GitHub Contents API](https://docs.github.com/en/rest/repos/contents#get-repository-content) with the raw media type and the same revision. A transfer must match the published size and SHA-256 before use. The studio lighting is generated in linear light by `bake_studio_light.py` for desktop review and the Android renderer.

The 46 first-view models are reduced subsets of the verified full meshes. The offline reducer uses [meshoptimizer](https://github.com/zeux/meshoptimizer) 1.3.0. Each retained position, normal, finish and pigment is copied directly from a vertex in that model. Neither the reducer nor its Node.js dependencies are included in the APK. The renderer keeps the camera, framing and texture when switching detail. The [Nox Q&A](https://robertsspaceindustries.com/en/comm-link/engineering/15991-Q-A-Aopoa-Nox) distinguishes the silver Kue from the base finish.

The two Kruger rigs use the final local joint matrices of each craft’s own deployment clip from the matching game build. See the [StarBreaker animation format documentation](https://github.com/diogotr7/StarBreaker/blob/main/docs/star-citizen-animation-formats-whitepaper.md) for the rigid tracks. Compare the [L-21 rotary gun](https://media.starcitizen.tools/d/db/L-21_Wolf_gatling_gun_close_up.png) and [L-22 repeater](https://media.starcitizen.tools/f/f9/L-22_Alpha_Wolf_repeater_gun_close_up.jpg) with the corresponding deployed mounts. The reference photos, animation clips and original GLBs stay outside the app and repository.

The [Erkul LIVE calculator](https://www.erkul.games/live/calculator) is the reference for grouping mounts and calculating loadout statistics. The stock catalog retains the upstream build and per-file identifiers. The thrust and defense projections come from the corresponding local Star Citizen build. Location labels require evidence in the deployment records. Similar damage values alone do not identify a location.
