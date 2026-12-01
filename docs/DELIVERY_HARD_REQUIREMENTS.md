# Delivery hard requirements

Verify the full-screen Flutter review APK on Hangar, Store, Terminal and Profile before announcing delivery.

- Each route must show the same bottom navigation geometry and the selected moving lens.
- Light and dark captures must show blur, refraction and readable foreground labels. Check that the edge light stays faint on black and that all three detail action surfaces remain distinct against the sheet and scrolling photos. Mission text uses the source's emphasis and literal variable markers in both languages.
- Pressing and dragging the top selector must show host and lens press feedback, then spring to the nearest item.
- A single tap on an unselected item must change the selection without requiring a drag.
- Compare menu placement with the original RefugeNext page. Keep independent actions directly reachable. Use a submenu only when its choices perform distinct actions.
- Match hangar stacking against the upstream grouping keys. Expand a stack, select two distinct pledge IDs in turn, and confirm each detail/action uses that specific item.
- For changes to scrolling, glass sampling or modal motion, compare the same gestures on the same review APK device settings before and after the change. Record frame timing and tail latency. Inspect the opening, interrupted drag, cancellation and dismissal of the sheet together with the page behind it.
- Open sheets must remain above the navigation layer while the navigation remains mounted at its original position.
- On a searchable root page, capture the header capsule at rest, in motion and with the editor open. Type a query, cancel and reopen. Where the original page has an overflow menu, exercise its anchored opening and reachable secondary actions. Use Store’s direct sort and filter controls on that root page. Check the reduced-motion path and accessibility actions.
- On the sign-in challenge, verify focus, visible characters, backspace and the entry animation. Exercise the phone input method, paste and retry with test data. The user waived the separate Windows host-keyboard check for 4.1.0. Keep the user's live session intact.
- Record Flutter widget results, Android unit tests, lint, instrumentation, remaining warnings and the APK hash. Verify the full-screen review AOT build retains the existing account and ABI payloads.
- Cold-launch the R8-optimized review APK. Check for the first usable Hangar or sign-in frame from the same process. The debug host used for instrumentation can load plugins even if the final optimizer breaks reflective registration.
- Test the opaque appearance in both themes, including selection, search, sliders, dialogs, and navigation. Check the five detail actions in the order and grouping specified in AGENTS.md.
- Exercise pull-to-refresh with and without connectivity. A successful refresh must come from the online source. Check cached content and retry after failure, along with loadout draft persistence.
- Compare representative Erkul ship, SCM blueprint, and SCMDB mission fields to the same upstream version. Record the data version, relevant fields and any translation lag.
- Record instrumented failures, ignored tests and assumptions separately. Record which checks reached RSI and which used fixtures. Use read-only account actions for live verification unless the user authorizes a particular transaction.
- Keep app and signing data on the shared device. Verify that the version, README, both changelogs, release notes and signed APK match. Publish each completed app update. Document external-service failures in the release notes and audit.

Exercise ordinary item and CCU cart confirmations with fixture data, including a changed price, SKU, unavailable quantity and an unconfirmed response. Opening the official checkout is a distinct user action. Keep the shared account free of test purchases or mutations.

Before release, prefix each performance sample with the tested rendering architecture and build identity. Compare before, intermediate and final runs in the same FrameTimeline series. Measure cold launch to usable hangar content separately from Android first-frame startup.

Fix reproducible app defects and repeat the affected checks. Follow the standing publication instructions in `docs/RELEASE_PROCESS.md` for external-service failures.
