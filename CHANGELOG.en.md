# Changelog

## 5.6.0 (2026-12-29)

- Swipe the entire hangar card vertically. Page dots appear briefly on its right. Updated the status menu, store details and rounded square vehicle thumbnails.
- When the active account has a saved password, review the reclaim first, then authenticate with the device. Fixed a stuck submit button. An interrupted request is never resubmitted automatically.
- Rotate between five views and open the same model full screen. On 46 vehicles a lighter model is ready to rotate while the full detail loads. It keeps your angle and zoom. Existing artwork stays visible during other downloads. Switching ships prioritizes the current model.
- Restored both lower engine banks on the Centaurus, opened the Aurora Mk II wings and deployed the cannons on both Wolves. Fixed displaced barrels, cargo racks and hatches. Dimensions follow the actual pose. Updated highlights, underside lighting, opaque windows and the white finish on the 600i and 890 Jump.
- Compare six acceleration directions in one chart and see deployment areas for defense turrets.
- Loadouts now check for Erkul catalog updates. Paired mounts show combined output. Tap the count beside the weapon to edit each slot. Life support starts collapsed. Updated turret grouping, dedicated mount restrictions, power, cooling and sustained fire calculations.
- Search the Terminal across categories in English or Chinese. Type P4AR to find the P4-AR, its blueprints and related records. Bookmark entries or reopen recent pages on this device, separately for each account.
- Start a trade search from a ship's cargo capacity. Enter a budget, compare reported stock, demand, whole crates and gross profit, then look for return cargo.
- Build an in-game shopping list. Choose quantities and a system, compare fewer stops with the lowest total, and copy a breakdown by location and counter. Rentals stay separate.
- Find minerals by scan signature and browse the other deposits at a location. Compare refineries, processes and mining equipment. Calculate batches and quality effects for 1,721 blueprints offline. Missions now include delivery choices, prerequisites and item rewards.
- Open vehicle details from the hangar. Undo and redo loadout changes during the current session. Check a separate shopping list for the parts your LIVE loadout adds to stock. Improved filter resets, duplicate refreshes, ship previews, image caching and glass rendering.
- Updated all eight Wiki groups, weapon mounting labels and 17 finish previews. Saved shop entries reopen the matching purchase or rental page.
- The hangar identifies upgrades correctly and shows the longest insurance term. Fixed missing 120-month coverage and the ten-year insurance filter.
- Trade estimates use player quotes from UEX and show the older of the two timestamps. Gross profit excludes fees and transport. Load estimates use cargo capacity and the maximum box size. The shopping list tracks in-game aUEC only.
- The store shares in-flight catalog reads across screens for the same session. Products stay visible offline. Tap “Not updated” after reconnecting to refresh. Fixed a crash when leaving the store just as a refresh finished.
- Device tests encountered RSI rate limits and emulator timeouts. Glass effects still slow down some frames on the emulator. Loot data is one snapshot behind the Wiki. The shared emulator had no device lock, so no item was reclaimed. Physical phones and in-game results remain untested.

## 5.5.0 (2026-12-27)

- Vehicle details now show ballistic and energy armor thresholds. Add or swap weapons, adjust the shield face and compare damage per projectile, damage reaching the armor and the highest shield level that lets each hit pass.
- Corrected six models and 30 gallery views for the Khartu-al, San’tok.yāi, Railen, Syulen, Meteor and Galaxy. Restored the Meteor’s stripes and the Galaxy’s dark finish. Updated top and side paint on the Sabre Firebird and Dragonfly Black and repaired the mesh download path.
- Results estimate the intact armor deflection threshold at close range with stock shields. They exclude weak spots, internal components and sustained fire. Promotional liveries can differ. Live game shots and a physical phone remain untested. The store reconnect test timed out during RSI rate limiting.

## 5.4.0 (2026-12-27)

- Unified the hangar melt label and fixed the Ships filter for Centaurus and other ships sold with a paint. Open a vehicle from the store list or tap the product to see the offer.
- Deployed the L-21 and L-22 guns and revised the Khartu-al, San’tok.yāi, Railen, Syulen, Meteor and Galaxy hulls. All eight have onboard flight models with five matching views each. Improved side and underside occlusion on the rest of the fleet.
- Restored continuous loadout scrolling and compatible quantum drive choices. Same-size drive changes retain the jump module. Power adjustments keep the instruments in place. Weapon types and missile tracking use compact badges. Simplified route preferences.
- Re-rendered weapon previews and refined attachment callouts. Added collapsible game link instructions and compact flight readings. Aligned the diagnostics row with the other settings.
- Tested on the shared Android emulator. RSI rate limiting interrupted one reconnect test. The final run passed. Game telemetry used a local fixture without a running game client. The public signed build has not been installed on the user's phone.

## 5.3.0 (2026-12-27)

- The weapon chart uses the shared glass slider. Compare head, torso and limb damage by range. Armor changes the curves, damage per shot, DPS and ideal TTK. Switch between the falloff window and full range.
- Filter hardpoints by system, see live loadout stats and compare candidate parts against the installed component. Choose a single slot or all compatible peers. Switch from NAV back to SCM directly in the loadout.
- Fixed underside banding on affected vehicles, moved the hull stats below factory equipment and blended weapon artwork into the title.
- The store updates its discounted upgrade badge automatically. The encyclopedia adds 829 image links and mission leads for 541 items. New images need a connection on first use.
- The store reconnect check on the shared Android emulator encountered a timeout and RSI rate limiting during full runs. It passed in isolation. The signed build has not been installed on the user's phone.

## 5.2.0 (2026-12-26)

- Tap or drag the weapon chart to compare range, hits and time to kill against light, medium and heavy torso armor. Killshot alternates ballistic and laser rounds. Parallax includes the transition to its beam.
- Updated 27 base weapon renders, including the Arlington, Killshot and CQ7, with corrected metal, wood and paint finishes. The P8-AR opens on its standard finish. Green borders mark finishes with blueprints available from the preview. All nine Model-K2 rifles and the battery have local blueprint images.
- Loadouts use Erkul LIVE or PTU. The store retains artwork and specifications for matching offers while updating prices and availability. Corrected length and beam for the Origin X1, X1 Force and X1 Velocity.
- Device checks use the shared Android emulator. The signed release has not been installed on the user's handset. The store retry passed after RSI rate limiting. Emulator scrolling showed long frames.

## 5.1.0 (2026-12-26)

- 3D views now ship with top and side paint. HD textures can load on mobile data after you open a model. Flight silhouettes guide texture placement. Updated lighting, cockpit reflections and fin shadows. The 300i, 315p, 325a and 350r also include their meshes.
- Added the Model-K2, Verdict and Hellion families to Terminal. Re-rendered weapon profiles with revised materials and normals. Tap a finish to enlarge it and swipe between photos without resetting the weapon page.
- Falloff curves draw from left to right. Tap or drag to pick a distance. Expand Ideal TTK to change target health. Parallax has rapid and beam phases, and the K2 has automatic and heat discharge modes. Unsupported weapons omit the estimate.
- Replaced the blue placeholder with a loading indicator. Most ship meshes still require an initial download. Bundled colors remain available if the HD request fails. Physical phone and live game checks are pending. Frequent RSI requests can still be rate limited.

## 5.0.1 (2026-12-26)

- Compact mission details put legal status, sharing and repeat limits together. Reputation bounds sit side by side. Identical retry rules appear once.
- Grouped matching location sets. Tap a group to search all locations. Fixed duplicated rank prefixes and fractional cooldowns.
- Removed the dark edge over pinned controls when pulling down at the top of a page, including Settings.
- Frequent requests can still trigger RSI limits on catalog updates and upgrade quotes. The previous catalog stays visible. A live game connection remains unverified.

## 5.0.0 (2026-12-26)

- Added Simplified Chinese descriptions for 666 public offers. Ship roles, gear, paint compatibility, bundle contents and delivery terms follow the exact offer. Fixed a bug that treated English prose as an upgrade name.
- Open Link game in Terminal and enter the PC address and telemetry passphrase to see position, speed, shields, fuel and vitals. Each optional game action requires confirmation. Use a trusted LAN because telemetry is unencrypted.
- A2, M2 and C2 models and textures are included. Other models download on first use and stay in a bounded cache. Added 219 underside textures and corrected the Nox and Nox Kue dimensions.
- Wide vehicle and weapon headers. Side renders for 52 base weapon models show measured dimensions and attachment sizes. Damage, rate and range share one chart traced from right to left. Some finishes share a base render.
- Find shops, containers, NPCs, ships and crafting recipes in Acquisition. Blueprints link to products and mission requirements, including materials, rank, cooldowns and reward chances.
- Updated loadouts, prices and missions. Matching builds share a single entry. Performance bars animate from zero and respect reduced motion.
- Test connections and export the last 160 events from Network diagnostics on the login page or in Settings. RSI rate limits can affect the catalog and upgrade quotes. The store keeps its previous catalog until the next successful refresh.
- Game telemetry was tested with a local simulator. A live game and the affected network remain untested. Some ships lack underside textures and some items lack location data. No purchases, claims or live game commands were made.

## 4.12.1 (2026-12-22)

- The APK now includes 223 distinct meshes for all 248 ship entries and is about 1.1 GB. The viewer reads geometry directly from the installed app, even offline. Additional paint images for some ships still load on demand.
- Each Hercules variant has its own mounts. The cockpit, glass and materials ship with the update. The dedicated settings row and import flow are gone. Install in place without clearing data.
- Luminalia names use calendar order when RSI omits the title. A successful receipt updates the row immediately. After a connection loss, automatic and manual status checks never submit a second claim.
- No live rewards were claimed during testing. The shared emulator used an in-place update with its existing test signature. Installation over a production build on the user's phone remains untested.

## 4.12.0 (2026-12-21)

- Replacement lists use a Name column. Matching missiles appear once per rack with their quantity. Replacing, removing or restoring a load affects only the selected rack.
- Added vertical space around thumbnails and aligned separators to names in related product, paint and ship lists.
- Confirmed expiry triggers recovery with authorized saved credentials first. Recovery refreshes the current tab, preserves RSI challenges and never repeats transactions. Network failures offer a retry.
- Prepare a 3D frame on the ship details page and briefly retain the scene for reopening. The render target follows the display aspect ratio and preserves long-axis resolution in landscape.
- Corrected Hercules dimensions to 94 m length, 70 m beam and 23 m height. Import an owner-supplied Hercules-HD.zip from Profile → Settings → Hercules HD models. The HD A2 uses dark armour and a red tail, the M2 grey and the C2 white.
- The public build excludes private models, fonts and model packs. It uses public geometry until a pack is imported. No orders, friend requests or deliberate sign-outs were performed.

## 4.11.0 (2026-12-21)

- Allow one same-origin redirect to the localized RSI homepage when verifying an automatic sign-in. The returned identity must still match the saved account.
- Pan with two fingers and zoom up to 8× around the pinch point. Double-tap or select Reset to restore framing for the current orientation.
- Improved grazing reflections on dark glazing. The renderer supports authored UVs, normals, surface maps and separate windshields. Personal builds with owner-supplied assets can display Hercules cockpits and variant-specific mounts. Public APKs exclude private models and fonts.
- Keep identical point-defense turrets grouped during search. Expand a group to reach its individual hardpoints.
- The emulator regained live hangar and Spectrum access without manual password entry after an in-place update. Automatic sign-in requires opt-in credential storage. No order or friend request was submitted.

## 4.10.0 (2026-12-21)

- Find Spectrum players by username or @handle in Profile → Tools → Add friend. Confirm the display name and handle before sending. Unconfirmed requests are never replayed automatically.
- Turning on automatic login now carries the selection into verification. Successful recovery clears the failure cooldown. Saved credentials can restore a session, with RSI challenges still requiring user input.
- Loadouts order pilot, manned, remote and point-defense mounts by role. Identical turrets expand into individual hardpoints. Tap an editable parent to replace it or the arrow to expand its children. Fixed mounts remain locked.
- Replacement lists identify the part type and separate damage from guidance. Shield capacity and regeneration align with other power readings. Removed the stock comparison switch.
- The 3D camera fills the viewport, turns side-on in landscape and shades surfaces with no underside photograph. Public builds still fetch each model on first use and reuse cached assets.
- Verification limits: Private hangar and Spectrum sign-in checks did not pass on the shared emulator. Live password recovery and friend delivery remain unverified. No real invitations were sent. The live Erkul catalog and RSI upgrade quote checks passed.

## 4.9.0 (2026-12-21)

- Compare replacements in aligned columns with a shared size heading and tap a metric to sort. A check marks the installed part. Equipment lists and slots show names, class, grade and key figures without a manufacturer line.
- Look up military, civilian, industrial, stealth and competition parts by class and grade. Search for “Mil A”, “Civil A”, “军 A” or “民 A” in Terminal and loadouts. Unknown classes remain unassigned.
- Enhanced 3D paint definition and metal shading, stopped top-view graphics from showing on the underside and fixed normal cancellation on complex hard edges.
- Switch between portrait and landscape beside Close in full-screen ship diagrams, images and 3D previews. The transition respects reduced motion and keeps the current camera. Cargo switches instantly.
- Cargo capacity now sits in the heading. Crate edges follow the face colors. Single-size loads show the size in the legend, while mixed loads support per-size highlighting. Bay positions and counts are unchanged.
- Apollo Triage and Medivac rulers use the extents of their respective RSI 3D models with a source label. Wikelo special editions are hidden from the vehicle directory, variants, factory fleets and loadout choices. Equipment and account records are preserved.
- The private baking tool restores 300-series hull parts, intakes and nozzles and corrects 400i and 600i landing gear poses. The public app still fetches RSI models on demand and ships without private models or fonts.
- Public store and upgrade quote checks passed. The emulator received 403 from the live Erkul catalog and used the offline snapshot. The RSI session had expired, so online private hangar and Spectrum reads failed. No transactions were made.

## 4.8.0 (2026-12-21)

- Inspect packed cargo bays for 143 ship variants. Rotate the layout, zoom in full screen and highlight a crate size to see its count and dimensions. Flight charts compare normal and boosted speed, directional acceleration and turn rates where data is available.
- Ship view backgrounds fade at the edges. The 3D viewer keeps the source triangles, rebuilds normals at seams and hard edges, and uses GPU depth testing. Unmetered connections can preload geometry. Projected colors can arrive later. Initial loading and detail depend on the network and source model.
- Expand factory fleets by manufacturer. Loadout cards show component statistics. Multiple shields share one power column with individual generator segments. Switch between SCM and NAV, check cooling load and aim assist range, or auto-allocate power.
- Compare up to three CCU routes, pin or exclude steps and refresh the store to recalculate. Review owned value, additional payment, chain cost and savings separately. Improved 600i and Hercules matching and marked unverified payment restrictions.
- Public store, upgrade quotes and offline loadouts were checked on the shared emulator. The live Erkul catalog returned 403. The RSI session expired, so private hangar and Spectrum reads failed. No cart edits, purchases or other account changes were made.

## 4.7.0 (2026-12-20)

- Automatic sign-in is optional. Android Keystore protects the locally encrypted password. The app retries after a confirmed session expiry and prompts for verification codes. Disabling the option or signing out removes the saved password.
- Hangar details scroll cleanly under the title. Saved log entries remain visible during refresh. Owned upgrades show both ship values, melt and savings, with filters and sorting. The planner has a shorter cost summary.
- The RSI web cart accepts drags. A cart read failure preserves the upgrade quote and blocks adding items until the cart can be verified. Promotion and Luminalia rewards require individual confirmation.
- Updated dimensions for M80, Command Module and ATLS. Directional previews load in advance. The experimental 3D viewer fetches public models on demand and uses projected colors and material shading. Drag to orbit, pinch to zoom and double-tap to reset.
- Browse factory equipment and the ships that carry it, including linked offers and paints. The directory merges duplicate entries and loads subsequent pages on scroll. Updated blueprint controls and mount hierarchy. Offline fittings cover 230 ships.
- Export 1 to 8 limited ship sale waves as a calendar file. The live Erkul catalog returned HTTP 403 on the emulator. Offline fittings use the bundled data.
- RSI returned an anonymous session during testing. Private hangar, Spectrum, live sign-in recovery and checkout with items remain unverified. No purchases or redemptions were submitted. The shared emulator stalled on restart. Final device regression and performance checks are incomplete.

## 4.6.1 (2026-12-12)

- Overview now combines ship art and measurements. Each ship uses its own Hangar Link scale. Dimension lines and arrows sit behind the hull. Corrected several fallback axes and stopped view swipes at the first and last angles.
- The plain 600i maps to the Explorer. Executive Edition, Touring and Explorer use their own model entries. Best in Show entries pair the winning paint with the base model’s projections.
- Variants share related artwork. Multi-image posts such as the 600i now show each image at full column width. The vmxeo gallery includes 93 images across 68 works. Some are previews only. Ko-fi pagination remains incomplete.
- Wiki and vendor credits show source names without build numbers or dates. Scrolling content fades behind the page title.
- During verification RSI treated the current session as anonymous. Private hangar and Spectrum reads require sign-in. The Erkul catalog returned HTTP 403. Wiki and cached data remain available.

## 4.6.0 (2026-12-12)

- Ship entries now include scaled dimensions, orthographic views, angled renders and related artwork by vmxeo. Pinch or double-tap a full-screen image for detail. The viewer decodes the visible region from the cached original.
- Hangar values now distinguish single items from entire packages. Ko-fi pagination was unavailable, so the gallery is partial and links back to the artist.
- Account, hangar and buyback reads renew expired sessions. Concurrent requests share a refresh and keep the latest credentials returned by RSI.
- Ship pickers dismiss the keyboard on drag and fade the list below the search field. Upgrade routes show concise buyback information with approximate amounts marked. Account cards and filters have more consistent spacing and contrast.
- Ship and blueprint artwork aligns with the card edge. Blueprints show crafting time and category filters. Loadouts show grouped mounts and comparisons with stock settings. The offline set includes the Avenger Stalker, Gladius, Arrow and Galaxy.
- Wiki details group protection, flight, cargo, fuel, stock fittings and purchase locations. Charts use available game data. Raw catalog versions are hidden from detail views.
- Erkul returned HTTP 403 during live checks. Wiki fittings remain available. Interactive power allocation requires Erkul data. If RSI has invalidated all login credentials, sign in again.

## 4.5.0 (2026-12-12)

- An expired session switches the store to its public catalog. Signing in restores account offers. Public and member snapshots are stored separately.
- Store artwork shows Concierge at the top left and limited-time, new or bonus labels at the bottom right. Warbond appears beside the title. Ships with bonus paint or equipment stay in Ships, including in older snapshots. Search prioritizes matches in either Chinese or English product titles.
- Product details use RSI excerpts, dictionary translations and matched Wiki entries. Added Chinese descriptions for ten offers, including Marauder and Galaxy variants.
- The upgrade planner now includes buyback records with endpoints and a quantity but no individual IDs. Unconfirmed prices are marked as estimates. Each step shows list price, running cost and savings.
- The live RSI upgrade quote passed on retry after rate limiting. Erkul returned HTTP 403 during device checks. Wiki data remained available. Hangar scroll intervals varied on the shared emulator.

## 4.4.0 (2026-12-12)

- Top selectors lift and refract their labels on press and drag. Vehicle details use wide artwork. Upgrade totals sit above the purchase action, and product actions float above the scrolling page. The accent editor shows RGB values with stronger contrast. Updated the bundled RefugeNext dictionary to 1.2.6 and fixed Luminalia reward and pistol variant names.
- Equipment records in the encyclopedia and loadout editor now combine Wiki and Erkul data. LIVE builds are labelled separately and shop quotes retain Finder and UEX attribution. Revised blueprint, mission, ship picker, component, cart and upgrade confirmation layouts support larger text.
- Ship upgrades now open on a two-ship summary. Pick either endpoint, switch available editions inline and review the RSI price difference before opening the official cart.
- Limited ships sit beside the store filters. Standard-edition offers recheck the account, SKU, stock and current cart. A ship already in the cart can go straight to official checkout for store credit.
- Eligible source ships are cached per account and edition. Selections survive rate limiting, and upgrade requests respect the server’s retry interval.
- Hangar plans use the specific pledge selected as the starting ship. The estimate appears immediately, then the app checks source-specific store offers. Unconfirmed buyback prices and estimated running costs are marked.
- Settings add appearance previews, a black theme and custom accents. Language changes, bilingual search and dictionary refresh have been refined. Store details use the SKU’s artwork, contents and price, and equipment details bring together specifications and purchase locations.
- The live Erkul catalog returned HTTP 403 during device testing. Wiki equipment data and UEX prices were available. Signed-in RSI hangar reads, store refresh and CCU quotes were verified. Checkout remains on the official site.

## 4.3.0 (2026-12-11)

- Change presence again while Spectrum syncs. The last choice wins. Hangar reads try to recover rotated website credentials and show a brief sign-in prompt on confirmed expiry.
- Store listings and cached catalogues follow the current account. Limited ships have a standard-edition stock and quote flow leading to official checkout.
- Edit either CCU endpoint and skip the edition picker for a single eligible SKU. Plans carry forward the selected ship’s cost and distinguish hangar, store, buyback and missing links.
- Choose a Chinese or English interface, item-name translations, system or manual appearance, and an accent swatch. Search accepts both names and checks RefugeNext for updated translations.
- Find all tools in the directory above Settings. Refined navigation, selectors, filters, sorting and detail pages. Component artwork follows the game UUID, including the Citadel shield.
- Store filters and sorting share the hangar detail sheet with drag dismissal and selection feedback. Import personal PingFang font files in Settings.
- Equipment records and loadouts match Erkul parameters and Finder shops by game identity to avoid duplicate components.
- Live checks: the Erkul catalogue and pricing CDN returned HTTP 403 on the test network, and the SCM blueprint TLS connection closed. Limited-stock flow was checked up to quote confirmation and official checkout entry; no live order was placed.

## 4.2.1 · 2026-12-02

- Fixed duplicate upgrade entries in CCU details. The illustrated row shows the starting ship, target ship and prices once. Paints, insurance, naming rights and other extras stay in the contents list.
- The Hangar, Store and Terminal selectors use glass tracks and lenses. The search field and close button share a narrowing glass neck as they separate and reconnect on dismissal.
- The live blueprint catalogue check stopped during the SCM TLS handshake. Erkul was not reached in that check.

## 4.2.0 · 2026-12-01

- Avatar and Profile share an anchored presence menu. Read the Spectrum preference, sync changes silently, and retain unconfirmed selections per account.
- Check for stable updates after sign-in or session restoration. When a newer release is available, choose Update or Later.
- Split outfitting into Configuration and Performance. Switch SCM/NAV in the power panel, tap segments to allocate power, or tap a device to turn its supply off or on. Equipment names use the game translation dictionary.
- Added Star Citizen Wiki as an alternate loadout source with versioned port compatibility and separate saved builds. Open a component's encyclopedia entry, search recipes by the original equipment name, and follow documented mission reward links.
- Fixed CCU prices for the 600i Touring Module and kept the Explorer variant distinct. The planner shows an owned starting ship's market value and attributable cost. Multi-ship packages use an MSRP estimate. Owned and required CCUs have distinct route colors and labels.
- Hangar and Profile keep their snapshots during background refreshes. Anonymous account reads and restricted hangar pages trigger a session renewal check. Manual verification remains available from the account and hangar menus.
- Lists scroll behind the navigation material and its gradient. Rounded modal corners, revised log controls, square artwork on blueprint details, and put source-backed Warbond, limited-time and stock labels beside ship names, with savings under each price. Tap a target, edition or starting ship to continue directly. Store rate limiting leaves the cached list and filters in place without a banner.
- Known issues: the Erkul live catalog returned HTTP 403 during device testing. Cached loadouts and the Star Citizen Wiki source remain available. Reading Spectrum presence was verified on a live account. A live status change and readback remain unverified.

## 4.1.0 · 2026-12-01

- Hangar, Store, Terminal and Profile now share a Flutter interface. Each tab retains its scroll position and filters. Search expands in the header beside a separate More menu. Settings include accent colors, glass and motion controls, and support for device-local PingFang fonts.
- Pages show saved data immediately and refresh in the background while the app is in use. Returning after a missed hourly refresh triggers an update. Manual refresh now works during initial loading. Network failures and RSI rate limits preserve the last complete list. An expired session can be renewed from Hangar.
- Filter the hangar by category, search for ships, and expand a stack to select a specific pledge ID. Upgrades with different artwork or extras remain distinct. Item details retain bilingual titles, three prices and five icon actions. CCU contents show the illustrated route and prices before the extras.
- Hangar logs group events by date and load older entries as you scroll. Pinned ships open their details again. The hangar menu offers three Excel exports.
- The CCU store sorts ships by price and offers other orders in More. Tap the discount count or upgrade icon to choose a ship. The app checks the source, target, edition SKU, live price difference, currency and tax status. A matching upgrade already in this device’s cart opens on the RSI site. New additions require confirmation, and payment takes place on the official site. Ordinary products can also be saved to a local list.
- The hangar planner shows individual route legs, owned CCUs and the amount still payable. In outfitting, expand turret mounts, search for components and tap individual power segments to allocate them. SCM and NAV retain separate allocations. Erkul catalog updates preserve loadout drafts.
- Each blueprint material has its own quality slider. Missions support Chinese and English, with rewards, bracketed variables and source emphasis. Loot Verse Map is available in shortcuts.
- RSI sign-in and verification fields support mixed case, paste, backspace and mobile keyboard submission. Fixed an optimized-APK startup failure during Flutter plugin registration.
- **Known issue**: Search transitions and hangar scrolling can still drop frames under load with double-layer glass enabled. You can turn it off in Profile → Settings.

## 4.0.0 · 2026-11-09

- Revised sheet transitions, bottom navigation, and hangar item details. Grouped turret mounts with their child weapons in the loadout editor. This version was developed locally.

For earlier versions, see the [original changelog](CHANGELOG.md).
