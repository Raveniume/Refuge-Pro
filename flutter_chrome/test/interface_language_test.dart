import 'dart:convert';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_chrome/interface_language.dart';
import 'package:refuge_chrome/refuge_shell.dart';
import 'package:refuge_chrome/pages/store_controller.dart';

void main() {
  test('melt value, eligibility, exchange and buyback remain distinct', () {
    expect(englishLabel('可融'), 'Melt value');
    expect(englishLabel('整包可融'), 'Package melt value');
    expect(englishLabel('单件可融'), 'Melt value per pledge');
    expect(englishLabel('回收'), 'Exchange');
    expect(englishLabel('回购价'), 'Buyback price');
    expect(englishLabel(r'可融 $25.00'), r'Melt value $25.00');
    expect(englishLabel('起点认购可融价'), 'Starting pledge melt value');
  });

  test('each bundled tool title, subtitle and group has English copy', () {
    final cache =
        jsonDecode(
              File(
                '../app/src/main/assets/cache/production_cache.json',
              ).readAsStringSync(),
            )
            as Map;
    for (final group in cache['toolGroups'] as List) {
      final labels = [
        group['title'],
        for (final item in group['items']) ...[item['title'], item['subtitle']],
      ];
      for (final label in labels.cast<String>()) {
        expect(
          englishLabel(label),
          isNot(matches(RegExp(r'[\u3400-\u9fff]'))),
          reason: label,
        );
      }
    }
    expect(['自动', '浅色', '深色'].map(englishLabel), [
      'Automatic',
      'Light',
      'Dark',
    ]);
  });

  testWidgets(
    'old snapshot separators are removed in both languages and text requests PingFang',
    (tester) async {
      for (final locale in const [Locale('zh'), Locale('en')]) {
        await tester.pumpWidget(
          Localizations(
            locale: locale,
            delegates: const [DefaultWidgetsLocalizations.delegate],
            child: const Directionality(
              textDirection: TextDirection.ltr,
              child: RefugeText('RSI\u00b7Perseus \$30'),
            ),
          ),
        );
        final text = tester.widget<Text>(find.text('RSI  Perseus \$30'));
        expect(text.style?.fontFamily, 'PingFang SC');
      }
    },
  );

  testWidgets(
    'English session shows translated login controls before authentication',
    (tester) async {
      await tester.pumpWidget(
        const RefugeShell(initial: {'english': true, 'glass': false}),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sign in to RSI'), findsOneWidget);
      expect(find.text('Password'), findsWidgets);
      expect(find.text('登录 RSI'), findsNothing);
      expect(
        Localizations.localeOf(
          tester.element(find.byType(EditableText).first),
        ).languageCode,
        'en',
      );
    },
  );
  test(
    'Chinese and English stock names match the same original-language item',
    () {
      final store = StoreController()
        ..products = [
          {
            'id': '1',
            'title': 'Perseus',
            'name': 'Perseus',
            'alias': '英仙座',
            'category': '舰船',
            'price': 1,
          },
        ];
      for (final query in ['英仙', 'pErSeUs', 'pErSeUs 英仙', '英仙Perseus']) {
        store.filter(query: query);
        expect(store.visible.single['name'], 'Perseus');
      }
      expect(englishLabel('机库 CCU 18'), 'Hangar CCUs  18');
      store.useItemNames(true);
      expect(store.visible.single['title'], '英仙座');
      store.useItemNames(false);
      expect(store.visible.single['title'], 'Perseus');
      store.dispose();
    },
  );
}
