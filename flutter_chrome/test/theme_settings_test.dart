import 'dart:async';
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart'
    show CupertinoButton, CupertinoTextField;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/pages/secondary_account.dart';
import 'package:refuge_chrome/pages/secondary_components.dart';
import 'package:refuge_chrome/refuge_preferences.dart';
import 'package:refuge_chrome/refuge_shell.dart';

void main() {
  testWidgets(
    'settings share margins and persist a custom theme through the editor',
    (t) async {
      final writes = <Map>{};
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(refugeApi, (call) async {
        if (call.method == 'app.settings')
          writes.add(Map.from(call.arguments as Map));
        return <String, dynamic>{};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(430, 1000);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        const RefugeShell(
          initial: {'dark': true, 'glass': false, 'motion': false},
        ),
      );
      await t.pumpAndSettle();
      final navigator = t.state<NavigatorState>(find.byType(Navigator).first);
      navigator.push(prism.CardPageRoute(builder: (_) => const SettingsPage()));
      await t.pumpAndSettle();
      for (final group in find.byType(DataGroup).evaluate()) {
        final box = group.renderObject! as RenderBox;
        expect(box.localToGlobal(Offset.zero).dx, 24);
        expect(box.size.width, 382);
      }
      expect(find.text('导入苹方字体'), findsNothing);
      await t.tap(find.text('主题'));
      await t.pumpAndSettle();
      await t.tap(find.text('标准'));
      await t.pumpAndSettle();
      expect(writes.any((r) => r['pureBlack'] == false), isTrue);
      await t.ensureVisible(find.bySemanticsLabel('添加颜色'));
      await t.tap(find.bySemanticsLabel('添加颜色'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(EditableText), '13A5B7');
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(
        writes.any(
          (r) =>
              r['accent'] == '#13A5B7' &&
              (r['customColors'] as List).contains('#13A5B7'),
        ),
        isTrue,
      );
      final context = t.element(find.byType(ThemeSettingsPage));
      final p = RefugePreferences.of(context);
      expect(p.accent.name, '#13A5B7');
      expect(
        prism.Theme.of(context).scaffoldBackgroundColor,
        const Color(0xff141416),
      );
      await t.ensureVisible(find.text('编辑颜色'));
      await t.tap(find.text('编辑颜色'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(EditableText), 'invalid');
      await t.pump();
      expect(find.text('颜色代码需要六位十六进制数字'), findsOneWidget);
      await t.tap(find.text('删除颜色'));
      await t.pumpAndSettle();
      expect(
        writes.any(
          (r) => r['accent'] == 'blue' && (r['customColors'] as List).isEmpty,
        ),
        isTrue,
      );
    },
  );
  for (final dark in [false, true]) {
    testWidgets('color editor contrast, failed write and retry in dark=$dark', (
      t,
    ) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final response = Completer<Map<String, dynamic>>();
      int writes = 0;
      messenger.setMockMethodCallHandler(refugeApi, (call) async {
        if (call.method == 'app.settings' &&
            (call.arguments as Map?)?.containsKey('customColors') == true) {
          if (++writes == 1) return response.future;
        }
        return <String, dynamic>{};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 800);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        RefugeShell(initial: {'dark': dark, 'glass': false, 'motion': false}),
      );
      await t.pumpAndSettle();
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(prism.CardPageRoute(builder: (_) => const ThemeSettingsPage()));
      await t.pumpAndSettle();
      await t.ensureVisible(find.bySemanticsLabel('添加颜色'));
      await t.tap(find.bySemanticsLabel('添加颜色'));
      await t.pumpAndSettle();
      final field = find.byType(CupertinoTextField);
      final input = t.widget<CupertinoTextField>(field);
      double contrast(Color a, Color b) {
        final x = a.computeLuminance(), y = b.computeLuminance();
        return x >= y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
      }

      expect(
        contrast(input.style!.color!, input.decoration!.color!),
        greaterThanOrEqualTo(4.5),
      );
      await t.enterText(field, '#a4D3BE');
      await t.pump();
      final save = find.ancestor(
        of: find.text('保存'),
        matching: find.byType(CupertinoButton),
      );
      final button = t.widget<CupertinoButton>(save);
      final saveText = t.widget<Text>(find.text('保存'));
      expect(
        contrast(button.color!, saveText.style!.color!),
        greaterThanOrEqualTo(4.5),
      );
      await t.tap(save);
      await t.pump();
      expect(t.widget<CupertinoButton>(save).onPressed, isNull);
      response.completeError(
        PlatformException(code: 'disk', message: 'Storage unavailable'),
      );
      await t.pumpAndSettle();
      expect(find.text('Storage unavailable'), findsOneWidget);
      expect(
        t.widget<EditableText>(find.byType(EditableText)).controller.text,
        '#a4D3BE',
      );
      expect(RefugePreferences.of(t.element(field)).accent.name, 'blue');
      await t.tap(save);
      await t.pumpAndSettle();
      expect(writes, 2);
      final p = RefugePreferences.of(t.element(find.byType(ThemeSettingsPage)));
      expect(p.accent.name, '#A4D3BE');
    });
  }
}
