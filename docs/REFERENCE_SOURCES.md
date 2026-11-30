# Reference Sources

This lab is reference-driven. GitHub determines the optical implementation; Apple determines geometry and hierarchy.

## RefugeNext hangar history

The sheet retains Refuge Pro’s title and close action. Its date headings, timeline rail, event icons, time, amount and expandable fields follow the [original log view](https://github.com/summerkirakira/RefugeNext/blob/aacadfdbe42c6746366d08649a1047228dec84f5/lib/src/widgets/hangar/hangar_log/hangar_log_page.dart) and [event presentation](https://github.com/summerkirakira/RefugeNext/blob/aacadfdbe42c6746366d08649a1047228dec84f5/lib/src/widgets/hangar/hangar_log/hangar_log_entry.dart).

## AndroidLiquidGlass

- Repository: [Kyant0/AndroidLiquidGlass](https://github.com/Kyant0/AndroidLiquidGlass)
- Branch: `kmp`
- [Source revision used by the reference lab](https://github.com/Kyant0/AndroidLiquidGlass/tree/b18eb0ff12c616546a68c72e7d0097f1ab286c87)
- Catalog components inspected: `LiquidButton`, `LiquidToggle`, `LiquidSlider`, `LiquidBottomTabs`
- Optical primitives inspected: `drawBackdrop`, `layerBackdrop`, `CombinedBackdrop`, `blur`, `lens`, `vibrancy`, `Highlight`, `InnerShadow`, `Shadow`, `InteractiveHighlight`, and `DampedDragAnimation`
- [Historical catalog captures in Git history](https://github.com/Raveniume/Refuge-Pro/tree/135b76c/reference-evidence/android-liquid-glass)

## Apple iOS/iPadOS 27

- UI Kit: [iOS and iPadOS 27 on Figma Community](https://www.figma.com/community/file/1651309003795292092/ios-and-ipados-27)
- Apple design resources: [developer.apple.com/design/resources](https://developer.apple.com/design/resources/)
- Public page state inspected: title, description, update date, preview iframe, and the public preview's `Page: Cover` state.
- [Historical reference captures](https://github.com/Raveniume/Refuge-Pro/tree/135b76c/reference-evidence/apple-ios27)

The public Community page exposes the official resource description and a cover preview, but this session could not open the file in the Figma editor or inspect component-level frames. Therefore Apple geometry claims are recorded as targets and not as verified measurements. The final matrix does not mark Apple component fidelity PASS on cover-only evidence.

## Local implementation

- Shared reference components and optical test: `app/src/main/java/com/refuge/next/reference/ReferenceLiquidComponents.kt`
- Interaction highlight: `app/src/main/java/com/refuge/next/reference/ReferenceInteractiveHighlight.kt`
- [Current acceptance status](CURRENT_AUDIT.md)
