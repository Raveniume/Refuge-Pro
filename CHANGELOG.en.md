# Changelog

## 4.1.0 · Release candidate

- Select CCU ships by price, change sorting in More, and continue on the official RSI site after adding an upgrade. Existing matching cart lines open directly. The discount badge paints above the button group and passes taps to the upgrade action. The hangar planner shows ship images and individual route legs. Simplified outfitting, added direct power-segment taps and retained per-mode allocations. Added accent swatches and revised switch and slider thumbs at rest and under pressure.

- Kept the square hero beside the bilingual title and ID. Included items use 120 × 80 images. Upgrade contents open with an illustrated route and its prices, followed by the extras for that particular pledge. Increased spacing between log events. Kept titles and close controls on detail and log sheets and repaired the pinned ship detail action. Status is followed by entry date and hangar ID. Hangar events form a continuous, expandable timeline. Vertical lists fade along the top edge during scroll and overscroll. Visible pages revalidate saved data on entry and at local clock hours, including catch-up on resume. Device-local fonts now install in private app storage.

- Grouped hangar filters and added ship search. Root pages slide in the selected direction and retain their state. Increased device-local font weights and rebalanced profile labels and values. The loadout planner exposes individual power consumers, ship specifications and indented hardpoints.

- Matched inventory title, dollar amount and date sizes to the original Mustang Alpha row. Glass controls cache their backdrops independently so that a stationary header can retain its texture during scrolling.

- Aligned inventory amounts with their titles and restored the original date and action spacing. Compact screens and larger text reflow the footer. The list reuses filtered pledge members. Signed-in launches preload the local hangar and translation table during UI startup and skip replacement work for already normalized names.

- Adapted the Kyant navigation and button refraction profiles with subdued edge light, reduced the fleet preview and list spacing, and adapted the wide Kyant LiquidToggle lens. CCU detail sheets show both ship names and prices beside the illustration, below the three values. The app supports local PingFang font weights.
- Restored a compact mission list with rewards, Chinese and English controls, highlighted placeholders and source emphasis. Translations from another build of the same patch require an exact English source match.

- Added persistent accent colors, revised navigation and toggle optics, and restored the icon-only five-action toolbar. Hangar details, log and filters open as sheets. Removed the in-hangar filter.
- Distinguished upgrade variants by artwork and contents. Grouped blueprint quality controls and effects by material; added component search and size badges to the outfitter. Simplified the account list and kept the login form readable during submission.
- Read bonus items from the full CCU upgrade payload and omit duplicate illustrated entries in details. Store refresh limits concurrent page requests and retains the last catalogue when RSI rate-limits the app.
- Added Loot Verse Map to Profile shortcuts and the searchable tool directory. Tapping it opens the map in the browser.
- Fixed manual refresh during initial hangar loading. A confirmed expired RSI session now offers sign-in from the saved inventory and refreshes it after verification.
- Restored the four-tab 4.0 outlines, avatar and title spacing, ship stack, inventory dates and adjacent gift and reclaim icons. Hangar groups Log and Search beside a separate More button. Store groups Upgrade, Bag and Search.
- Open the signed-in hangar from its saved inventory. The game-item translation dictionary, buyback and upgrade data load on demand. Android encodes inventory results on a worker thread. Each tab keeps its scroll position. Hangar and Store reuse filtered or sorted lists. Product thumbnails are decoded at display size and kept in a bounded disk cache.
- Fixed an optimized APK cold-start crash caused by Flutter plugin registration. Store shows its item count when the first catalog is ready.
- Moved Hangar, Store, Terminal, Profile, detail pages, navigation and sign-in into one full-screen Flutter tree. FlClash search transitions share the tree with prism_ui menus, navigation and sheets. Android retains RSI sessions, repositories, cache, document selection and the official checkout WebView.
- Preserved the 1 + 3 + 1 hangar action layout. The hangar menu offers three Excel exports and game logs. Store sorting and filters act directly on the list. Settings allow optical effects and animation to be disabled.
- Hangar stacks expand to individual pledge IDs. Purchasing a new CCU, applying an owned upgrade and planning a route have separate flows. Failed pagination preserves the latest complete account inventory.
- Store categories use a fixed neutral lens. Product and upgrade lists use inset dividers and primary text for prices. Rows retain their identity and images after sorting. Ordinary products can be saved locally. Official cart additions check SKU, price, current cart quantity and limits before confirmation and again at submission. CCU quotes identify the source ship, target and edition SKU, currency and tax basis. Official checkout opens separately.
- Cupertino sign-in fields support mixed-case codes, paste, deletion and mobile IME submission. Login challenges are isolated from the active session. Verified site cookies retain their domain, path and expiry across rotation.
- Mission data loads incrementally. Explicit blueprint refresh checks the online source. Erkul updates preserve loadout drafts and missions show differences between the source and translation versions.
- Added project rules for file management, the shared emulator, Flutter and Android regression checks, AOT frame comparison and bilingual releases. See the [current audit](docs/CURRENT_AUDIT.md) for candidate status.

## 4.0.0 · 2026-11-09

- Revised sheet transitions, bottom navigation, and hangar item details. Grouped turret mounts with their child weapons in the loadout editor. This version was developed locally.

For earlier versions, see the [original changelog](CHANGELOG.md).
