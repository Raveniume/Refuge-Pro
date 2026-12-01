import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/flclash/scaffold.dart';
import 'package:prism_ui/goo.dart';
import 'package:refuge_chrome/catalog_controls.dart';
import 'package:refuge_chrome/refuge_shell.dart';

void main() {
  testWidgets(
    'a held tap on the glass search group opens the editor on a populated high-density Hangar',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(refugeApi, (call) async {
        if (call.method != 'hangar.list') return <String, dynamic>{};
        return {
          'groups': [
            {
              'quantity': 1,
              'members': [
                {
                  'id': 71,
                  'name': 'Aurora',
                  'date': '2026-08-01',
                  'price': r'$30',
                },
              ],
            },
          ],
          'heroes': [],
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      tester.view.padding = const FakeViewPadding(top: 131, bottom: 63);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const RefugeShell(initial: {'authenticated': true, 'glass': true}),
      );
      await tester.pumpAndSettle();
      expect(find.text('Aurora'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(HangarSections),
          matching: find.byType(prism.LiquidGlass),
        ),
        findsNWidgets(2),
      );
      Finder button(String label) => find.byWidgetPredicate(
        (w) => w is prism.IconButton && w.tooltip == label,
      );
      final gesture = await tester.startGesture(
        tester.getCenter(button('搜索机库')),
      );
      await tester.pump(const Duration(milliseconds: 55));
      await gesture.up();
      await tester.pump();
      final bar = tester.state<RefugeBarState>(find.byType(RefugeBar).first);
      final surface = tester
          .widgetList<GooSurface>(find.byType(GooSurface))
          .firstWhere((s) => s.blend == 18);
      double gap() {
        final panes = bar.interactiveBounds.toList();
        return panes.last.left - panes.first.right;
      }

      bool joined() {
        final panes = bar.interactiveBounds.toList();
        final midpoint = Offset(
          (panes.first.right + panes.last.left) / 2,
          panes.first.center.dy,
        );
        return gooOutline(panes, [surface.blend]).contains(midpoint);
      }

      await tester.pump(const Duration(milliseconds: 150));
      expect(gap(), lessThan(0));
      expect(joined(), isTrue);
      await tester.pump(const Duration(milliseconds: 140));
      expect(gap(), greaterThan(0));
      expect(joined(), isTrue);
      tester.view.viewInsets = const FakeViewPadding(bottom: 711);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
      expect(button('关闭搜索'), findsOneWidget);
      expect(gap(), closeTo(12, .1));
      expect(joined(), isFalse);
      await tester.tap(button('关闭搜索'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final returning = bar.glassBounds.toList();
      expect(returning.length, greaterThanOrEqualTo(2));
      expect(
        returning.last.left,
        lessThan(returning[returning.length - 2].right),
      );
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsNothing);
      expect(find.text('Aurora'), findsOneWidget);
    },
  );
  testWidgets(
    'hangar header aligns its title, shared search pill and independent menu',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        refugeApi,
        (call) async => <String, dynamic>{},
      );
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const RefugeShell(initial: {'authenticated': true, 'glass': false}),
      );
      await tester.pumpAndSettle();
      Finder control(String label) => find.byWidgetPredicate(
        (w) => w is prism.IconButton && w.tooltip == label,
      );
      expect(
        find.descendant(
          of: find.byType(HangarSections),
          matching: find.byType(prism.LiquidGlass),
        ),
        findsNothing,
      );
      final search = tester.getRect(control('搜索机库'));
      final log = tester.getRect(control('机库日志'));
      final menu = tester.getRect(control('机库更多操作'));
      expect(search.left - log.right, closeTo(0, 1));
      expect(menu.left - search.right, closeTo(prism.barButtonGap, 1));
      expect(tester.getTopLeft(find.text('我的机库')).dx, closeTo(88, 1));
      expect(search.center.dy, closeTo(44, 1));
      expect(
        search.center.dy,
        closeTo(tester.getCenter(find.text('我的机库')).dy, 2),
      );
      await tester.tap(control('搜索机库'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(EditableText), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.tap(control('关闭搜索'));
      await tester.pumpAndSettle();
      await tester.tap(control('机库更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('导出机库'));
      await tester.pumpAndSettle();
      expect(find.text('完整机库'), findsOneWidget);
    },
  );
  testWidgets(
    'reduced motion places the search controls at their resting gap immediately',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        refugeApi,
        (_) async => <String, dynamic>{},
      );
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      await tester.pumpWidget(
        const RefugeShell(initial: {'authenticated': true, 'motion': false}),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is prism.IconButton && w.tooltip == '搜索机库',
        ),
      );
      await tester.pump();
      final bar = tester.state<RefugeBarState>(find.byType(RefugeBar).first);
      final panes = bar.interactiveBounds.toList();
      expect(panes.last.left - panes.first.right, closeTo(12, .1));
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is prism.IconButton && w.tooltip == '关闭搜索',
        ),
      );
      await tester.pump();
      expect(find.byType(EditableText), findsNothing);
    },
  );
  testWidgets('narrow root retains the complete title alongside its toolbar', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      refugeApi,
      (call) async => <String, dynamic>{},
    );
    addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      const RefugeShell(initial: {'authenticated': true, 'glass': false}),
    );
    await tester.pumpAndSettle();
    final title = tester.renderObject<RenderParagraph>(find.text('我的机库'));
    final last = title.getBoxesForSelection(
      const TextSelection(baseOffset: 3, extentOffset: 4),
    );
    expect(last, isNotEmpty);
    expect(
      find.byWidgetPredicate(
        (w) => w is prism.IconButton && w.tooltip == '机库更多操作',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
