import 'dart:convert';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/pages/secondary_pages.dart';
import 'package:refuge_chrome/refuge_shell.dart';

void main() {
  final root = Directory('../app/src/main/assets/armory');
  final catalog =
      jsonDecode(File('${root.path}/index.json').readAsStringSync()) as Map;
  test(
    'Rendered inventory bounds and attachments stay with the selected class',
    () {
      expect(catalog.length, greaterThan(350));
      for (final row in catalog.values) {
        expect(File('${root.path}/${row['image']}.webp').existsSync(), isTrue);
        expect((row['cm'] as List).every((n) => n > 0), isTrue);
        for (final point in row['ports'].values) {
          expect([1, 3], contains(point.length));
          expect(point.skip(1).every((v) => v >= 0 && v <= 1), isTrue);
        }
      }
    },
  );
  for (final (name, width) in [
    ('behr_rifle_ballistic_01', 350.0),
    ('gmni_sniper_ballistic_01', 390.0),
    ('ksar_pistol_ballistic_01', 320.0),
  ]) {
    testWidgets('Side view, traced damage and lower paint strip on $name', (
      t,
    ) async {
      t.view.physicalSize = Size(width, 1050);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final entry = catalog.entries.firstWhere((e) => e.value['class'] == name);
      final row = entry.value;
      final data = File('${root.path}/${row['image']}.webp').readAsBytesSync();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(refugeApi, (call) async {
        if (call.method == 'terminal.weaponPreview') return data;
        if (call.method != 'terminal.detail') return <String, dynamic>{};
        return {
          'category': 'PERSONAL',
          'title': '测试步枪',
          'id': entry.key,
          'originalName': 'Weapon',
          'weaponView': {
            ...row,
            'image': data,
            'ports': [
              for (final port in row['ports'].entries)
                {
                  'slot': port.key,
                  'size': port.value.first,
                  'x': port.value[1],
                  'y': port.value[2],
                },
            ],
          },
          'sections': [
            {
              'title': '资料',
              'rows': [
                {'label': '厂商', 'value': 'BEHR'},
                {'label': '附件', 'value': '瞄具（S2）'},
              ],
            },
            {
              'title': '性能',
              'rows': [
                {'label': '单发伤害', 'value': '12'},
                {'label': '射速', 'value': '810 RPM'},
                {'label': '射程', 'value': '1100 m'},
              ],
            },
          ],
          'falloff': [12, 40, 10, 80],
          'hasShopTab': true,
          'skins': [
            for (final id in ['A', 'B'])
              {'id': id, 'name': '外观$id', 'rendered': true},
          ],
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      await t.pumpWidget(
        const RefugeShell(
          initial: {'authenticated': true, 'motion': true, 'glass': false},
        ),
      );
      await t.pumpAndSettle();
      t
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            prism.CardPageRoute(
              builder: (_) => RecordDetailPage(
                kind: 'terminal',
                id: entry.key,
                title: '测试步枪',
              ),
            ),
          );
      await t.pumpAndSettle();
      expect(find.text('810 RPM'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('资料'), findsNothing);
      expect(
        t.getTopLeft(find.text('外观A')).dy,
        greaterThan(t.getTopLeft(find.text('810 RPM')).dy),
      );
      expect(t.takeException(), isNull);
    });
  }
}
