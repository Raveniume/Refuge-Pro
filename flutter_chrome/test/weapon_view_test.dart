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
      var reads = 0;
      String? openedPlan;
      messenger.setMockMethodCallHandler(refugeApi, (call) async {
        if (call.method == 'knowledge.detail') {
          openedPlan = call.arguments['id'] as String;
          return {'title': '测试蓝图', 'materials': []};
        }
        if (call.method == 'terminal.detail') reads++;
        if (call.method != 'terminal.detail') return <String, dynamic>{};
        return {
          'category': 'PERSONAL',
          'title': '测试步枪',
          'id': entry.key,
          'originalName': 'Weapon',
          'weaponView': {
            ...row,
            'image': data,
            if (width == 320.0)
              'modes': [
                {
                  'kind': 'rapid',
                  'damage': 12,
                  'rpm': 810,
                  'curve': [12, 40, 10, 80],
                  'reach': 1100,
                  'capacity': 40,
                },
                {
                  'kind': 'beam',
                  'damage': 210,
                  'reach': 65,
                  'heat': 17,
                  'threshold': 40,
                },
              ],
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
                {'label': '分类', 'value': 'Laser'},
                if (width == 320.0) ...[
                  {'label': '射击模式', 'value': 'Rapid'},
                  {'label': 'Battery Size', 'value': '40'},
                ],
                {'label': '附件', 'value': '瞄具（S2）'},
              ],
            },
            {
              'title': '游戏伤害衰减',
              'rows': [
                {'label': '能量衰减起点', 'value': '200 m'},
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
              {
                'id': id,
                'name': '外观$id',
                if (id == 'B')
                  'plans': [
                    {'id': '1708', 'name': '测试蓝图'},
                  ],
              },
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
      expect(find.text('激光'), findsOneWidget);
      expect(find.text('Laser'), findsNothing);
      expect(find.text('8.4'), findsOneWidget);
      expect(find.byType(prism.Slider), findsOneWidget);
      expect(t.widget<prism.Slider>(find.byType(prism.Slider)).liquid, isTrue);
      await t.tap(find.text('轻甲'));
      await t.pumpAndSettle();
      expect(find.text('9.6'), findsOneWidget);
      await t.tap(find.text('头部'));
      await t.pumpAndSettle();
      expect(find.text('14.4'), findsOneWidget);
      await t.tap(find.text('躯干'));
      await t.tap(find.text('中甲'));
      await t.pumpAndSettle();
      expect(find.text('资料'), findsNothing);
      expect(
        t.getTopLeft(find.text('外观A')).dy,
        greaterThan(t.getTopLeft(find.text('810 RPM')).dy),
      );
      if (width == 320.0) {
        expect(find.text("理论 TTK"), findsOneWidget);
        expect(find.text('Rapid'), findsNothing);
        expect(find.text('游戏伤害衰减'), findsNothing);
        expect(find.text('Battery Size'), findsNothing);
        final plot = find.byKey(const ValueKey('range-plot'));
        await t.ensureVisible(plot);
        await t.pumpAndSettle();
        await t.tap(plot);
        await t.pumpAndSettle();
        expect(find.text('48 m'), findsOneWidget);
        expect(find.text('13 发'), findsOneWidget);
        await t.ensureVisible(find.text('光束'));
        await t.tap(find.text("光束"));
        await t.pumpAndSettle();
        expect(find.text("210"), findsOneWidget);
        await t.ensureVisible(find.text("重甲"));
        await t.pumpAndSettle();
        await t.tap(find.text("重甲"));
        await t.pumpAndSettle();
        expect(find.text("794 ms"), findsOneWidget);
      }
      final before = reads;
      await t.ensureVisible(find.text('外观B'));
      await t.pumpAndSettle();
      await t.tap(find.text('外观B'));
      await t.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      await t.drag(find.byType(PageView).last, Offset(width * .82, 0));
      await t.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('制造蓝图'), findsNothing);
      await t.drag(find.byType(PageView).last, Offset(-width * .82, 0));
      await t.pumpAndSettle();
      await t.tap(find.text('制造蓝图'));
      await t.pumpAndSettle();
      expect(openedPlan, '1708');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(reads, before);
      expect(find.text('2 / 2'), findsNothing);
      if (width == 320.0) expect(find.text("794 ms"), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
