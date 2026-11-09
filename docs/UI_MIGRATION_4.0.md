# 4.0 UI migration notes

The 4.0 line keeps Refuge's native Compose implementation and applies the interaction ideas found in `summerkirakira/RefugeNext` and the AndroidLiquidGlass ports used by BiliPai. The inspected upstream RefugeNext commits through November 5, 2026 add translation loading, ship aliases, image fallbacks, store filters, and update-flow work; Refuge already had the corresponding Android data paths, so this change ports the missing presentation behavior rather than copying Flutter code.

Changes in this pass:

- modal sheets and dialogs keep their content in the activity window, use an interruptible spring, and fade/scale the glass and scrim together;
- bottom navigation has one visible foreground label pass, so the lens cannot leave a sharp duplicate beside a refracted label;
- native outfitting separates Chinese and English names, gives each group a clear icon/header hierarchy, supports group collapse, and keeps the compact slot actions inside controls;
- replacement matching tolerates live Erkul hardpoints whose `accepts` metadata is omitted while retaining size/type/tag checks;
- RSI pledge row parsing stops at the current list item, preventing a following equipment pack from leaking into the previous ship card;
- hangar detail metadata is rendered after the image, price summary, and package contents;
- motion can be disabled from Settings while the default uses the new spring presentation;
- the launcher foreground no longer draws the registered-mark glyph.

The version line starts at `4.0.0` (`versionCode=27`) for this UI generation. No live account mutation or ship melting flow is used during verification.
