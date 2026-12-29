import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/refuge_shell.dart';
import 'package:refuge_chrome/strings.dart';

/// Rasterize the actual FlClash dock at the same held pointer on contrasting
/// page contents. A solid white/gray pressed capsule fails this test.
void main() {
  testWidgets('an inactive viewport suspends captures and resumes on focus', (
    t,
  ) async {
    final page = ValueNotifier(const Color(0xff156858));
    addTearDown(page.dispose);
    addTearDown(
      () => t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
    );
    await t.pumpWidget(
      prism.PrismApp(
        liquidGlass: prism.LiquidGlassQuality.standard,
        localizationsDelegates: const [RefugeStringsDelegate()],
        home: Stack(
          fit: StackFit.expand,
          children: [
            ValueListenableBuilder(
              valueListenable: page,
              builder: (_, color, _) => ColoredBox(color: color),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: prism.NavigationDock(
                destinations: refugeDestinations,
                selectedIndex: 0,
                onSelected: (_) {},
              ),
            ),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    final count = prism.LiquidGlassHost.debugCaptures;
    expect(count, greaterThan(0));
    expect(prism.LiquidGlassHost.debugHeldCaptures, greaterThan(0));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    page.value = const Color(0xffaf266e);
    await t.pump();
    expect(prism.LiquidGlassHost.debugCaptures, count);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(prism.LiquidGlassHost.debugCaptures, greaterThan(count));
    await t.pumpWidget(const SizedBox());
    expect(prism.LiquidGlassHost.debugHeldCaptures, 0);
  });

  for (final dark in [false, true]) {
    for (final ultra in [false, true]) {
      testWidgets(
        'pressed lens follows the page pixels, optical toggle, dark=$dark, ultra=$ultra',
        (t) async {
          t.view.physicalSize = const Size(1050, 2050);
          t.view.devicePixelRatio = 2.5;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          final boundary = GlobalKey(),
              page = ValueNotifier(const Color(0xff156858)),
              glass = ValueNotifier(true);
          addTearDown(page.dispose);
          addTearDown(glass.dispose);
          final theme = prism.ThemeData(
            brightness: dark ? Brightness.dark : Brightness.light,
          );
          await t.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: ValueListenableBuilder(
                valueListenable: glass,
                builder: (_, enabled, _) => prism.PrismApp(
                  theme: theme,
                  darkTheme: theme,
                  debugShowCheckedModeBanner: false,
                  liquidGlass: enabled
                      ? (ultra
                            ? prism.LiquidGlassQuality.ultra
                            : prism.LiquidGlassQuality.standard)
                      : null,
                  localizationsDelegates: const [RefugeStringsDelegate()],
                  home: Stack(
                    fit: StackFit.expand,
                    children: [
                      ValueListenableBuilder(
                        valueListenable: page,
                        builder: (_, color, _) => ColoredBox(color: color),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: prism.NavigationDock(
                          destinations: refugeDestinations,
                          selectedIndex: 0,
                          onSelected: (_) {},
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await t.pump();
          await t.pump(const Duration(milliseconds: 500));
          final r = t.getRect(find.byType(prism.FloatingNavigationBar));
          final point = Offset(r.left + r.width / 8, r.center.dy);
          final press = await t.startGesture(point);
          await t.pump();
          for (var n = 0; n < 12; n++) {
            await t.pump(const Duration(milliseconds: 60));
          }
          Future<List<double>> pixelSample() async {
            final pixels = await t.runAsync(() async {
              final image =
                  await (boundary.currentContext!.findRenderObject()
                          as RenderRepaintBoundary)
                      .toImage(pixelRatio: 1);
              try {
                return await image.toByteData(
                  format: ui.ImageByteFormat.rawRgba,
                );
              } finally {
                image.dispose();
              }
            });
            final result = [0.0, 0.0, 0.0];
            // Within the raised lens, between the glyph and its trailing edge.
            final x = point.dx.round() + 18, y = point.dy.round() - 9;
            for (var dy = 0; dy < 6; dy++) {
              for (var dx = 0; dx < 6; dx++) {
                final i = ((y + dy) * 420 + x + dx) * 4;
                for (var c = 0; c < 3; c++) {
                  result[c] += pixels!.getUint8(i + c) / 36;
                }
              }
            }
            return result;
          }

          const teal = Color(0xff156858), plum = Color(0xffaf266e);
          final a = await pixelSample();
          page.value = plum;
          await t.pump();
          await t.pump();
          final b = await pixelSample();
          expect(
            b[0] - a[0],
            greaterThan(18),
            reason: 'held lens should transmit page red channel ($a → $b)',
          );
          expect(
            a[1] - b[1],
            greaterThan(7),
            reason: 'held lens should transmit page green channel ($a → $b)',
          );
          glass.value = false;
          await t.pump();
          await t.pump();
          final solidA = await pixelSample();
          page.value = teal;
          await t.pump();
          await t.pump();
          final solidB = await pixelSample();
          for (var c = 0; c < 3; c++) {
            expect(solidA[c], closeTo(solidB[c], 2));
          }
          await press.up();
          await t.pumpAndSettle();
        },
      );
    }
  }
}
