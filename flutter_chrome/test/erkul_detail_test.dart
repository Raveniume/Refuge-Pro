// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/pages/secondary_loadout.dart';
import 'package:refuge_chrome/pages/secondary_account.dart';
import 'package:refuge_chrome/pages/secondary_components.dart';
import 'package:refuge_chrome/strings.dart';

void main() {
  Future<void> openLoadout(WidgetTester t, {Widget? home}) async {
    await t.pumpWidget(
      prism.PrismApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: const [
          RefugeStringsDelegate(),
          GlobalWidgetsLocalizations.delegate,
          // The pinned SDK still supplies the same delegates as RefugeShell.
          // ignore: deprecated_member_use
          GlobalCupertinoLocalizations.delegate,
          // ignore: deprecated_member_use
          GlobalMaterialLocalizations.delegate,
        ],
        builder: (c, child) => prism.ViewScope(
          size: MediaQuery.sizeOf(c),
          isMobile: true,
          child: child!,
        ),
        home: home ?? const LoadoutPage(),
      ),
    );
  }

  testWidgets('NAV shows offline systems and lets the pilot return to SCM', (
    t,
  ) async {
    final api =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var mode = 'NAV';
    api.setMockMethodCallHandler(refugeApi, (call) async {
      if (call.method == 'erkul.change') {
        expect(call.arguments['op'], 'flightMode');
        mode = call.arguments['value'] as String;
      }
      return {
        'ship': 'ship',
        'ships': [
          {'name': 'Ship', 'id': 'ship'},
        ],
        'flightMode': mode,
        'burstDps': mode == 'SCM' ? '127.0' : '0.0',
        'capacity': 14,
        'used': 12,
      };
    });
    addTearDown(() => api.setMockMethodCallHandler(refugeApi, null));
    await openLoadout(t);
    await t.pumpAndSettle();
    expect(find.text('武器与护盾已关闭'), findsOneWidget);
    expect(find.text('0.0'), findsNothing);
    await t.tap(find.text('切换 SCM'));
    await t.pumpAndSettle();
    expect(find.text('127.0'), findsOneWidget);
    expect(find.text('武器与护盾已关闭'), findsNothing);
  });

  testWidgets(
    'Compare equipped part and deliberately install in all matching ports',
    (t) async {
      final api =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      const slot = {
        'id': 'left',
        'item': 'old',
        'group': 'shields',
        'type': 'Shield',
        'editable': true,
        'value': 'Current',
        'size': 2,
      };
      Map<String, dynamic> option(String id, String name, String number) => {
        'id': id,
        'name': name,
        'compatible': 2,
        'component': true,
        'size': 2,
        'metrics': [
          {'key': '护盾容量', 'name': '盾容', 'value': number, 'unit': 'HP'},
        ],
      };
      api.setMockMethodCallHandler(refugeApi, (call) async {
        calls.add(call);
        if (call.method == 'erkul.options')
          return {
            'localCount': 1,
            'rows': [
              option('old', 'Current', '1,500'),
              option('new', 'Better', '1,700'),
            ],
          };
        return {
          'ship': 'ship',
          'ships': [
            {'name': 'Ship', 'id': 'ship'},
          ],
          'slots': [slot],
        };
      });
      addTearDown(() => api.setMockMethodCallHandler(refugeApi, null));
      await openLoadout(t);
      await t.pumpAndSettle();
      await t.tap(find.text('Current').first);
      await t.pumpAndSettle();
      expect(find.text('+200'), findsOneWidget);
      expect(calls.where((c) => c.method == 'erkul.change'), isEmpty);
      await t.tap(find.text('同规格全部'));
      await t.pumpAndSettle();
      await t.tap(find.text('Better'));
      await t.pumpAndSettle();
      final args = calls.lastWhere((c) => c.method == 'erkul.change').arguments;
      expect(args['all'], true);
      expect(args['count'], 2);
      expect(args['item'], 'new');
    },
  );

  testWidgets(
    'friend lookup never sends before confirmation and consumes the selected ticket once',
    (t) async {
      final api =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final sends = <String>[];
      api.setMockMethodCallHandler(refugeApi, (call) async {
        if (call.method == 'tools.groups')
          return {
            'groups': [
              {
                'title': '工具',
                'items': [
                  {'id': 'friend-add', 'title': '添加好友'},
                ],
              },
            ],
          };
        if (call.method == 'tools.friendSearch')
          return {
            'members': [
              {'name': 'Pilot', 'handle': 'TestPilot', 'ticket': 'once'},
            ],
          };
        if (call.method == 'tools.friendRequest') {
          sends.add(call.arguments['ticket']);
          return {'sent': true};
        }
        return null;
      });
      addTearDown(() => api.setMockMethodCallHandler(refugeApi, null));
      await openLoadout(t, home: const ToolsPage());
      await t.pumpAndSettle();
      await t.tap(find.text('添加好友').first);
      await t.pumpAndSettle();
      await t.enterText(find.byType(EditableText).last, '@TestPilot');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      await t.tap(find.text('添加'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 550));
      expect(sends, isEmpty);
      await t.tap(find.text('发送'));
      await t.pumpAndSettle();
      expect(sends, ['once']);
      expect(find.text('已发送'), findsOneWidget);
    },
  );

  testWidgets(
    'a newly indexed vehicle retries the live feed without a bundled id',
    (t) async {
      final api =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final reads = <MethodCall>[];
      api.setMockMethodCallHandler(refugeApi, (call) async {
        reads.add(call);
        if (call.arguments['cacheOnly'] == true) {
          throw PlatformException(code: 'missing', message: '未找到该舰船');
        }
        return {
          'revision': 'edition2',
          'version': '5.0',
          'ship': 'new_class',
          'ships': [
            {'id': 'new_class', 'name': 'New hull'},
          ],
        };
      });
      addTearDown(() => api.setMockMethodCallHandler(refugeApi, null));
      await openLoadout(t, home: const LoadoutPage(initialShip: 'new_class'));
      await t.pumpAndSettle();
      expect(reads.last.arguments['refresh'], true);
      expect(reads.last.arguments['ship'], 'new_class');
      expect(find.text('New hull'), findsOneWidget);
    },
  );

  testWidgets(
    'folded guns show their count, open as one pair and split into independent sockets',
    (t) async {
      t.view.physicalSize = const Size(350, 840);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final calls = <MethodCall>[];
      final api =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const paths = ['top/secondary_left/gun', 'top/secondary_right/gun'];
      api.setMockMethodCallHandler(refugeApi, (call) async {
        calls.add(call);
        final args = call.arguments as Map;
        if (call.method == 'erkul.options') {
          return {
            'localCount': (args['members'] as List?)?.length ?? 1,
            'rows': [
              {'id': 'new', 'name': 'Panther', 'compatible': 8},
            ],
          };
        }
        final separate = args['expansion']?['top/secondary_left'] == true;
        return {
          'revision': 'current',
          'version': '5.0',
          'ship': 'rsi_perseus',
          'ships': [
            {'name': '英仙座', 'id': 'rsi_perseus'},
          ],
          'canUndo': true,
          'canRedo': true,
          'slots': [
            {
              'id': 'top',
              'value': '有人炮塔',
              'group': 'armament',
              'type': 'TurretBase',
              'item': 'rsi_top',
              'size': 8,
              'control': 'mannedTurret',
              'editable': false,
            },
            for (final path in separate ? paths : paths.take(1))
              {
                'id': path,
                'item': 'mantis',
                'value': 'Mantis',
                'type': 'WeaponGun',
                'editable': true,
                'label': path == paths.first ? '左' : '右',
                'group': 'armament',
                'size': 3,
                'quantity': separate ? 1 : 2,
                'expanded': separate,
                'foldKey': 'top/secondary_left',
                if (!separate) 'members': paths,
              },
          ],
        };
      });
      addTearDown(() => api.setMockMethodCallHandler(refugeApi, null));
      await openLoadout(t);
      await t.pumpAndSettle();
      expect(find.text('×2'), findsOneWidget);
      await t.tap(find.text('Mantis'));
      await t.pumpAndSettle();
      expect(find.text('本组 ×2'), findsOneWidget);
      await t.tap(find.text('Panther'));
      await t.pumpAndSettle();
      final change = calls
          .lastWhere((c) => c.method == 'erkul.change')
          .arguments;
      expect(change['members'], paths);
      expect(change['knownRevision'], 'current');
      expect(change['all'], null);
      await t.tap(find.text('×2'));
      await t.pumpAndSettle();
      expect(find.text('Mantis'), findsNWidgets(2));
      await t.tap(find.text('Mantis').last);
      await t.pumpAndSettle();
      final target = calls
          .lastWhere((c) => c.method == 'erkul.options')
          .arguments;
      expect(target['path'], paths.last);
      expect(target['members'], isNull);
      expect(t.takeException(), isNull);
    },
  );

  for (final size in [320.0, 390.0]) {
    testWidgets(
      'paired slot count stays with the name, life support folds at $size dp',
      (t) async {
        t.view.physicalSize = Size(size, 1024);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        if (size < 350) {
          t.platformDispatcher.textScaleFactorTestValue = 1.35;
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        }
        const part = 'CF-337 黑豹 能量速射炮';
        final api =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        api.setMockMethodCallHandler(
          refugeApi,
          (call) async => {
            'ship': 'a',
            'ships': [
              {'name': 'Ship', 'id': 'a'},
            ],
            'slots': [
              {
                'id': 'root/gimbal/weapon',
                'group': 'armament',
                'depth': 2,
                'size': 3,
                'type': 'WeaponGun',
                'value': part,
                'label': '左',
                'rating': '能量',
                'item': 'panther',
                'quantity': 2,
                'members': ['root/gimbal/weapon', 'root/other/weapon'],
                'location': '有人炮塔',
                'foldKey': 'root/gimbal',
                'metrics': [
                  {'value': '14,329.4', 'unit': 'DPS'},
                  {'value': '9,702.8', 'unit': 'm'},
                ],
              },
              {
                'id': 'life_support',
                'group': 'life',
                'value': 'ComfortAir Max',
                'type': 'LifeSupportGenerator',
                'item': 'comfort',
                'size': 1,
              },
            ],
          },
        );
        addTearDown(() => api.setMockMethodCallHandler(refugeApi, null));
        await openLoadout(t);
        await t.pumpAndSettle();
        expect(find.text('ComfortAir Max'), findsNothing);
        final tile = t.getRect(find.text('S3'));
        final title = t.getRect(find.text(part));
        final count = t.getRect(find.text('×2'));
        expect(tile.right, lessThan(title.left));
        expect(title.right, lessThan(count.left));
        expect(title.top, lessThan(count.center.dy));
        expect(title.bottom, greaterThan(count.center.dy));
        expect(count.overlaps(t.getRect(find.text('14,329.4 DPS'))), isFalse);
        expect(find.text('生命支持'), findsOneWidget);
        await t.tap(find.text('生命支持'));
        await t.pumpAndSettle();
        expect(find.text('ComfortAir Max'), findsOneWidget);
        await t.tap(find.text('生命支持'));
        await t.pumpAndSettle();
        expect(find.text('ComfortAir Max'), findsNothing);
        final search = find.byType(CupertinoSearchTextField);
        await t.enterText(search, 'Comfort');
        await t.pumpAndSettle();
        expect(find.text('ComfortAir Max'), findsOneWidget);
        await t.enterText(search, '');
        await t.pumpAndSettle();
        expect(find.text('ComfortAir Max'), findsNothing);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'matching point defenses collapse and editable parents keep their own picker',
    (t) async {
      final calls = <MethodCall>[];
      final api =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      api.setMockMethodCallHandler(refugeApi, (call) async {
        calls.add(call);
        if (call.method == 'erkul.get' || call.method == 'erkul.change')
          return {
            'ship': 'TEST',
            'ships': [
              {'id': 'TEST', 'name': 'Test ship'},
            ],
            'branch': 'LIVE',
            'version': '4.10',
            'slots': [
              for (final slot
                  in call.arguments['expansion']?['left'] == true
                      ? ['left', 'right']
                      : ['left']) ...[
                {
                  'id': slot,
                  'value': 'M2C',
                  'item': 'pdc',
                  'control': 'pdc',
                  'type': 'Turret',
                  'editable': true,
                  'group': 'pdc',
                  'foldKey': 'left',
                  'expanded': call.arguments['expansion']?['left'] == true,
                  'quantity': call.arguments['expansion']?['left'] == true
                      ? 1
                      : 2,
                },
                {
                  'id': '$slot/gun',
                  'value': 'Repeater',
                  'item': 'laser',
                  'type': 'WeaponGun',
                  'editable': true,
                  'group': 'pdc',
                  'foldKey': 'left',
                  'expanded': call.arguments['expansion']?['left'] == true,
                  'quantity': call.arguments['expansion']?['left'] == true
                      ? 1
                      : 2,
                },
              ],
            ],
          };
        if (call.method == 'erkul.options')
          return {
            'rows': [
              {'id': 'other', 'name': 'Alternate'},
            ],
          };
        return null;
      });
      addTearDown(() => api.setMockMethodCallHandler(refugeApi, null));
      await openLoadout(t);
      await t.pumpAndSettle();
      expect(find.text('Repeater'), findsOneWidget);
      await t.tap(find.text('×2').first);
      await t.pumpAndSettle();
      expect(find.text('Repeater'), findsNWidgets(2));
      await t.tap(find.text('M2C').first);
      await t.pumpAndSettle();
      expect(
        calls
            .lastWhere((call) => call.method == 'erkul.options')
            .arguments['path'],
        'left',
      );
      expect(find.text('Alternate'), findsOneWidget);
    },
  );

  testWidgets(
    'component comparison aligns metrics, sorts and filters without a maker column',
    (t) async {
      t.view.physicalSize = const Size(390, 860);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final options = [
        for (final (name, grade, hp, output) in [
          ('天体', '民 B', '1,500', '22'),
          ('FullForce Pro', '民 C', '2,200', '22'),
          ('杜兰戈', '工 A', '2,300', '24'),
          ('QuadraCell MX', '军 A', '2,600', '26'),
        ])
          <String, dynamic>{
            'component': true,
            'name': name,
            'id': name,
            'size': 3,
            'rating': grade,
            'ratingTerms': '$grade ${grade == "军 A" ? "Mil A" : ""}',
            'subtitle': '厂商不应出现在行内',
            'metrics': [
              {'key': '发电量', 'name': '发电', 'value': output, 'unit': '格'},
              {'key': '组件生命值', 'name': '耐久', 'value': hp, 'unit': 'HP'},
            ],
          },
      ];
      String? choice;
      await openLoadout(
        t,
        home: Builder(
          builder: (c) => Center(
            child: CupertinoButton(
              onPressed: () async {
                choice = await chooseItem(c, '更换组件', options, '杜兰戈');
              },
              child: const Text('选择'),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('选择'));
      await t.pumpAndSettle();
      expect(find.text('名称'), findsOneWidget);
      expect(find.text('S3 发电机'), findsNothing);
      expect(find.textContaining('厂商不应'), findsNothing);
      expect(
        t.getCenter(find.text('杜兰戈')).dy,
        closeTo(t.getCenter(find.text('2,300')).dy, 1),
      );
      await t.tap(find.text('耐久'));
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.text('QuadraCell MX')).dy,
        lessThan(t.getTopLeft(find.text('天体')).dy),
      );
      await t.enterText(find.byType(EditableText), 'mil A');
      await t.pumpAndSettle();
      expect(find.text('民 B'), findsNothing);
      expect(find.text('军 A'), findsOneWidget);
      await t.tap(find.text('QuadraCell MX'));
      await t.pumpAndSettle();
      expect(choice, 'QuadraCell MX');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a cache miss and a failed Erkul switch keep the same LIVE ship',
    (t) async {
      var restored = true;
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(refugeApi, (call) async {
        calls.add(call);
        if (call.method != 'erkul.get') throw StateError(call.method);
        if (call.arguments['cacheOnly'] == true || !restored) {
          throw PlatformException(
            code: 'request_failed',
            message: 'Connection timed out',
          );
        }
        const id = 'AEGS_Gladius';
        return {
          'ship': id,
          'className': 'AEGS_Gladius',
          'ships': [
            {'id': id, 'name': 'Gladius'},
          ],
          'sections': [
            {
              'title': '舰船性能',
              'rows': [
                {'label': 'SCM 速度', 'value': '280'},
              ],
            },
          ],
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      t.view.physicalSize = const Size(320, 760);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await openLoadout(t);
      await t.pumpAndSettle();
      final heroIcon = find.byIcon(CupertinoIcons.airplane).first;
      final imageBox = t.getRect(
        find.ancestor(of: heroIcon, matching: find.byType(Positioned)).first,
      );
      final cardBox = t.getRect(
        find
            .ancestor(of: heroIcon, matching: find.byType(ClipRSuperellipse))
            .first,
      );
      expect(imageBox.topLeft, cardBox.topLeft);
      expect(imageBox.height, cardBox.height);
      expect(imageBox.width, lessThan(cardBox.width / 2));
      expect(calls.first.arguments['cacheOnly'], true);
      expect(find.text('Wiki'), findsNothing);
      expect(find.text('Gladius'), findsOneWidget);
      await t.tap(find.text('性能'));
      await t.pumpAndSettle();
      expect(find.text('280'), findsOneWidget);
      expect(find.text('仅 Erkul'), findsNothing);
      void selectLive() {
        t
            .widget<SecondaryPage>(find.byType(SecondaryPage))
            .menu
            .first
            .children
            .firstWhere((item) => item.label == 'Erkul  LIVE')
            .onPressed!();
      }

      restored = false;
      selectLive();
      await t.pumpAndSettle();
      expect(find.text('Gladius'), findsOneWidget);
      expect(calls.every((c) => !c.arguments.containsKey('source')), isTrue);
      restored = true;
      selectLive();
      await t.pumpAndSettle();
      expect(calls.last.arguments['ship'], 'AEGS_Gladius');
      expect(find.text('LIVE'), findsOneWidget);
      expect(find.text('Gladius'), findsOneWidget);
      expect(find.text('Wiki'), findsNothing);
    },
  );

  testWidgets(
    'two identical coolers keep independent power and a failed ship switch preserves the draft',
    (t) async {
      t.view.physicalSize = const Size(420, 980);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final changes = <MethodCall>[];
      final data = {
        'ship': 'STALKER',
        'ships': [
          {'id': 'STALKER', 'name': 'Stalker'},
          {'id': 'OTHER', 'name': 'Other ship'},
        ],
        'capacity': 6,
        'used': 6,
        'consumers': [
          for (final id in ['left', 'right'])
            {
              'id': id,
              'label': '散热',
              'name': 'Bracer',
              'max': 3,
              'threshold': 1,
              'value': 3,
            },
        ],
      };
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(refugeApi, (call) async {
            if (call.arguments['ship'] == 'OTHER')
              throw PlatformException(code: 'network', message: '无法加载此舰船');
            if (call.method == 'erkul.change') changes.add(call);
            return data;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(refugeApi, null),
      );
      await openLoadout(t);
      await t.pumpAndSettle();
      await t.tap(find.text('性能'));
      await t.pumpAndSettle();
      final meter = find.byKey(const ValueKey('allocation-right'));
      final chart = t.getRect(meter);
      final element = t.element(meter);
      await t.tapAt(Offset(chart.center.dx, chart.center.dy));
      await t.pump();
      expect(identical(t.element(meter), element), isTrue);
      expect(t.getRect(meter), chart);
      await t.pumpAndSettle();
      expect(changes.single.arguments, containsPair('path', 'right'));
      expect(changes.single.arguments, containsPair('value', 2));
      await t.tap(find.text('Stalker'));
      await t.pumpAndSettle();
      await t.tap(find.text('Other ship'));
      await t.pumpAndSettle();
      expect(find.text('无法加载此舰船'), findsOneWidget);
      expect(find.text('Stalker'), findsOneWidget);
      expect(find.text('能源分配'), findsOneWidget);
    },
  );
  testWidgets(
    'an equipped weapon opens its slot data without a redundant stock toggle',
    (t) async {
      final calls = <MethodCall>[];
      final rows = {
        'ship': 'TEST',
        'ships': [
          {'id': 'TEST', 'name': 'Test ship'},
        ],
        'branch': 'LIVE',
        'version': '4.10',
        'flightMode': 'SCM',
        'gimbalMode': 'LOCK',
        'slots': [
          {
            'id': 'left/gun',
            'label': '左翼武器',
            'value': 'CF Laser',
            'item': 'laser',
            'group': 'armament',
            'size': 2,
            'location': '驾驶员',
            'enabled': true,
          },
        ],
        'sections': [
          {
            'title': '武器与防护',
            'rows': [
              {'label': '爆发 DPS', 'value': '490'},
            ],
          },
        ],
        'stock': [
          {
            'title': '原厂火力与防护',
            'rows': [
              {'label': '爆发 DPS', 'value': '350'},
            ],
          },
        ],
        'weapons': [
          {
            'name': '驾驶员',
            'count': 1,
            'alpha': '18',
            'sustained': '320',
            'burst': '490',
          },
        ],
      };
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(refugeApi, (call) async {
            calls.add(call);
            if (call.method == 'erkul.get') return rows;
            if (call.method == 'erkul.component')
              return {
                'name': 'CF Laser',
                'className': 'laser_cf',
                'description': 'A laser repeater',
                'finderUrl': 'https://erkul.games/finder?item=laser',
                'canReplace': true,
                'shopSections': [
                  {
                    'title': '购买地点  LIVE',
                    'rows': [
                      {'label': 'Stanton  Area18', 'value': '198,000 aUEC'},
                    ],
                  },
                ],
                'blueprint': true,
                'sections': [
                  {
                    'title': '组件参数',
                    'rows': [
                      {'label': '电容弹量', 'value': '47'},
                    ],
                  },
                ],
              };
            throw PlatformException(code: 'unexpected', message: call.method);
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(refugeApi, null),
      );
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(410, 980);
      addTearDown(t.view.reset);
      await openLoadout(t);
      await t.pumpAndSettle();
      await t.tap(find.text('武器'));
      await t.pumpAndSettle();
      expect(find.text('左翼武器'), findsNothing);
      await t.tap(find.text('武器'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('左翼武器操作'));
      await t.pumpAndSettle();
      await t.tap(find.text('组件详情'));
      await t.pumpAndSettle();
      expect(calls.last.arguments['path'], 'left/gun');
      expect(calls.last.arguments['ship'], 'TEST');
      expect(find.text('电容弹量'), findsOneWidget);
      expect(find.text('47'), findsOneWidget);
      expect(find.text('查看制造蓝图与获取任务'), findsOneWidget);
      expect(find.text('更换组件'), findsOneWidget);
      final references = find.ancestor(
        of: find.text('组件百科'),
        matching: find.byType(DataGroup),
      );
      expect(
        find.descendant(of: references, matching: find.text('Erkul Finder')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: references, matching: find.text('查看制造蓝图与获取任务')),
        findsOneWidget,
      );
      await t.tap(find.text('购买地点'));
      await t.pumpAndSettle();
      expect(find.text('198,000 aUEC'), findsOneWidget);
      expect(find.text('电容弹量'), findsNothing);
      await t.tap(find.text('参数'));
      await t.pumpAndSettle();
      expect(find.text('电容弹量'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('返回').last);
      await t.pumpAndSettle();
      await t.tap(find.text('性能'));
      await t.pumpAndSettle();
      expect(find.text('驾驶员  1 门'), findsOneWidget);
      expect(find.text('原厂火力与防护'), findsNothing);
      expect(find.text('对比原厂'), findsNothing);
      expect(find.byType(prism.Switch), findsNothing);
    },
  );
}
