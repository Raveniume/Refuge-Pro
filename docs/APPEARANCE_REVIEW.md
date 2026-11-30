# Appearance review

## Settings, outfitting and CCU review

Compare the switch and slider at device resolution, including a held press. The 64 × 28 switch track and the 40 × 24 thumb follow the Kyant examples. The resting thumb is opaque white. Pressing fades its white surface and increases refraction. The resting thumb and track draw a one-physical-pixel coverage ramp at the device pixel ratio. Inspect their curve at native screenshot scale over both the track and the background. The store upgrade count is a non-interactive overlay above the whole action group. Keep it outside both the individual button's press clip and the group's glass surface. Check the entire orange perimeter in native pixels and tap the number to open the same upgrade selector. In the planner, read each ship, its incoming upgrade and the amount still payable in order. [Kyant toggle](https://github.com/Kyant0/AndroidLiquidGlass/blob/kmp/app/src/commonMain/kotlin/com/kyant/backdrop/catalog/components/LiquidToggle.kt) · [Kyant slider](https://github.com/Kyant0/AndroidLiquidGlass/blob/kmp/app/src/commonMain/kotlin/com/kyant/backdrop/catalog/components/LiquidSlider.kt) · [WB route planner](https://sc-wb.wanleshe.com/)

## 4.1.0 full-screen Flutter candidate

Use the user's November 29 iOS 26 references for current review. At rest each bottom tab places its label below its icon. In hangar detail the outer actions are circular and the middle three share one capsule. Inspect pressed text fields, switches and sheet controls at native scale. Test a second accent in both the controls and their navigation context.

For the Mustang Alpha screenshot, compare the price and title at the same left edge. The baseline at `383290b` allocates 44 dp to an ordinary price, then 8 dp before the date. The normal footer is centered 18 dp above the thumbnail bottom. Compare the 18 dp glyphs at their visible centers and separately verify independent gift/reclaim hit areas. Allow enlarged text and long prices to reflow.

- Compare with the session-opening four-tab layout at `383290b` and the November 9 device captures in `qa/current/reference`. The original upstream five-tab app is a feature reference. The opening worktree's local changes affected glass, drag behavior and secondary equipment/upgrade pages. Its root header definitions matched Git.
- Keep the avatar, presence mark, 16 dp title gap and 22/28 title. The four tabs use the original outlined house, bag, four-cell grid and person contours. Hangar groups the document and magnifier in that order. Its added overflow stays separate. Store groups upgrade, bag and search. Terminal has a single search action. Profile has the account action. The category lens, filter and sort controls sit below the header.
- The November 29 revision reduces the fleet card from 136 to 124 dp and its square photo from 120 to 108 dp. The gap before inventory controls is 6 dp. Compare the two-line title, 88 dp inventory photo, bottom-aligned price/date and gift/reclaim marks at native scale and with increased font size.
- Inspect the production Flutter tree on the shared AVD in both appearances. Use the same account data, screen dimensions and text scale for matched captures. Keep personal account details in private local evidence.
- Check the four root tabs, their selected lens, icon meanings, search entry and dismissal, existing menus, sheet dragging and cancellation. Check the static and moving boundaries of the five hangar detail actions in their 1 + 3 + 1 groups.
- Compare glass on and off and repeat with reduced motion. Check the same state, contrast, accessible name and actual touch region in both appearances. The restored 4.0 top capsule has 44 dp action centers. A row disclosure opens from the full row. Give adjacent gift and reclaim actions independent targets.
- Compare the category lens, product list, prices and cart rows with iOS grouped surfaces. Keep inventory and account amounts in primary text. Store and Terminal place the catalog asking price in the accent color at the trailing edge. FlClash guides motion. The app’s iOS design governs appearance.
- In Store, confirm that local save and adding to the RSI cart have distinct controls. Confirm the live price, quantity, checkout entry and offline retry from the user's actual navigation path. Exercise writes with fixtures.
- Record actual presentation intervals and tail latency for search and list scrolling with the review AOT build. The baseline and intermediate measurements belong to the earlier mixed-renderer implementation. Current evidence and outstanding gates are in [the audit](CURRENT_AUDIT.md).

## Earlier design reviews

The remaining entries describe earlier builds and retain their reference values for comparison.

## Native sheet motion, November 23

The page and sheet now follow a single interactive presentation. During entry the page moves down and the sheet rises from the bottom edge. During a drag the page responds immediately, including when the finger reverses direction or Android cancels the gesture. Light and dark backgrounds receive different contrast overlays. With motion reduced, the page keeps its position and size. The Android and Flutter source revisions and license details are in [the source audit](LIQUID_GLASS_SOURCES.md).

## 2026-11-09: shared controls and real equipment editor

See `LIQUID_GLASS_SOURCES.md` for the BiliPai/FlClash source audit and `CURRENT_AUDIT.md` for device results. Settings/filter/comparison switches use the shared Kyant toggle; navigation/search have opt-in sibling-captured double glass. Sheets have interrupted spring settling and gesture cancellation. Content groups remain opaque semantic surfaces. The original 2026-10-24 sustained-DPS mismatch below is historical: the later Avenger Stalker reference now matches 1,459; arbitrary advanced loadouts are not certified as full Erkul parity.


## 2026-10-24: information groups and native reference dashboard

- Use `RefugeInfoGroup` for distinct concepts inside one reading card, with an outside caption, a secondary semantic surface, and 12dp inner padding. `RefugeInfoRows` pairs labels with right-aligned values and quiet separators; above 130% text scaling it stacks labels and values. Avoid adding optical effects to these reading surfaces.
- Blueprint cards separate material/quantity, quality controls, and attribute results. Mission metadata separates commission details from acceptance/execution requirements. Inline mission placeholders retain their literal text in accessibility and gain a subtle accent background.
- The outfitting dashboard follows the supplied Erkul reference's metric tiles, source table, resistance/absorption chips, armor/signature groups, hull distribution, and flight section. Small screens stack panels; wide layouts use two columns. Switches use the existing AndroidLiquidGlass port. Values come from current public game data and the active local draft, not numbers copied from a screenshot.
- Root navigation must capture the opaque page canvas as well as content. A transparent capture let sharp Profile utility text show through the blurred sample. The canvas is now inside the root backdrop capture; no extra full-screen offscreen layer is retained.
- Source-table classification distinguishes pilot, manned turret, remote turret, and PDS using the live slot/container metadata. Flight figures show base and rated afterburner values from the selected real blade; this is not a complete simulation of power-dependent flight dynamics.

## 2026-10-24: online Erkul dashboard and terminal data

- Treat the public Erkul LIVE catalog as the source of truth for ship and component values. The app reads `https://cdn.erkul.games/LIVE/catalog.bin`, keeps a local cache for fast first render/offline fallback, and surfaces the branch/version in the dashboard.
- Keep the Damage, Defense, Hull, and Flight groups compact and data-driven. Read damage rows from actual weapon slot/container metadata; do not infer turret class from display labels or hard-code a ship's values.
- The live Avenger Stalker reference was verified against Erkul LIVE `4.10.2-LIVE.12913470`: burst DPS 2,360; shield HP 4,488; shield regeneration 852; armor HP 1,232; hull 11,900; hull mass 48,986.3 kg; and the published stock flight/quantum values. The client-computed sustained DPS remains an approximation and currently differs from the Erkul reference, so it must be corrected before claiming full parity or publishing a release.
- SCM blueprints and SCMDB missions are live independent services. A mission's item reward name is not necessarily a crafting-blueprint name; linked search may legitimately have no matching recipe. Keep that distinction visible and do not imply a product/recipe identity without a shared source identifier.
- Current authenticated ADB checks passed for live mission list/detail, live blueprint list/material detail, and the outfitting dashboard in both themes. Android rejected the Compose test process's direct targeted drag injection, but a physical-device `adb shell input swipe` from Profile to Terminal selected Terminal correctly and produced a fresh capture.

Design basis: Apple HIG materials (reading content separated from functional glass), layout (proximity communicates grouping), typography/accessibility (scalable labels and values). Optical behavior remains mapped in `BOTTOM_TABS_REFERENCE_DIFF.md`.

2026-10-23 · Android / Jetpack Compose · light appearance and grouped settings

## Assessment

The previous light palette separated page and cards, but full-white cards, strong dividers, and repeated shadows competed with the content. The user's iPad Settings reference calls for a quiet page, brighter grouped content, and functional controls that remain distinguishable from both.

## Applied changes

- Page canvas: `#ECEEF3`; content groups: `#FAFBFD`; secondary/modal surface: `#F4F5F9`. Avoid large areas of display white. Keep these semantic roles in `RefugePalette` across login, the four root routes, settings, missions, blueprints, and outfitting.
- Settings group labels align with row text, use secondary text styling, and sit outside each continuous-corner content group.
- Shared list dividers use 0.5 dp and a quieter light-mode tint. Elevated content shadows use 3.5% black. Ordinary groups remain flat.
- Light action blue is `#0066D6`; warning amber is `#906000`; error red is `#C53228`, preserving readable text on the softer surfaces. Main, secondary, muted, action, warning, success, and error text all exceed 4.5:1 against the three solid light surfaces.
- Keep optical blur/refraction on floating navigation and functional controls. Reading surfaces use solid semantic fills, so a busy image cannot obscure their text.
- Preserve existing Refuge typography, continuous corners, native inputs, dark theme, and scalable text.
- Continuous controls use the adapted AndroidLiquidGlass `LiquidSlider`, including its transformed track capture, pressed chromatic lens, velocity deformation and spring release. Category strips retain the user's fixed central lens while sharing the reference optical/press parameters. A generic Material Slider is no longer used for blueprint quality.

## Review guidance

Use the installed `apple-design` skill for future UI work. Its color, materials, accessibility, layout, and typography references informed this review. The relevant public design principles are semantic background hierarchy, sufficient text contrast, and using materials to distinguish controls from content:

- https://developer.apple.com/design/human-interface-guidelines/color
- https://developer.apple.com/design/human-interface-guidelines/materials
- https://developer.apple.com/design/human-interface-guidelines/accessibility

Visual acceptance requires current light/dark captures of all four root routes, settings, login, and the new terminal pages on the shared AVD. Test fixtures establish rendering and interaction behavior, not successful RSI authentication. See `CURRENT_AUDIT.md` for execution results and remaining gates.

Current evidence: `qa/current/qa/settings-light.png`, `settings-dark.png`, `root-light-*.png`, `root-dark-*.png`, `slider-light-pressed.png`, `slider-dark-pressed.png`, and the corresponding dragged/resting captures. The slider test checks physical tap/drag, both themes, its 48dp tap region, range changes, dragging after a range change, and accessible progress actions. Pointer input is keyed to the current animation instance so replacing a material range cannot retain obsolete drag conversion. The measured minimum text contrast over the three solid light surfaces is 4.57:1 (`qa/current/light-contrast.json`).
