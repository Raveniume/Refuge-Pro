import 'dart:async';
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/catalog_controls.dart';
import 'package:refuge_chrome/pages/hangar_page.dart';
import 'package:refuge_chrome/refuge_preferences.dart';
import 'package:refuge_chrome/refuge_dialogs.dart';
import 'package:refuge_chrome/strings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  late Completer<Map<String, dynamic>> exchange;
  var savedPassword = true;
  var logCount = 1;
  var logFailure = false;
  final fixture = <String, dynamic>{
    'name': 'RSI Aurora',
    'original': 'RSI Aurora',
    'type': '舰船',
    'price': r'$30',
    'current': r'$45',
    'savings': r'$15',
    'date': '2026-08-01',
    'status': 'Attributed',
    'gift': true,
    'reclaim': true,
    'upgrade': false,
    'insurance': 'LTI',
    'insuranceGroup': '永久保险',
    'entries': [
      {'title': '测试涂装', 'kind': '涂装', 'image': 'local-fixture'},
    ],
    'contains': [],
  };
  final ships = [
    {
      'id': '1',
      'name': 'Aurora',
      'original': 'Aurora',
      'price': 3000,
      'paid': 2500,
      'owned': true,
    },
    {
      'id': '2',
      'name': 'Arrow',
      'original': 'Arrow',
      'price': 7500,
      'owned': false,
    },
    {
      'id': '3',
      'name': 'Gladius',
      'original': 'Gladius',
      'price': 9000,
      'owned': false,
    },
  ];
  setUp(() {
    savedPassword = true;
    calls.clear();
    logCount = 1;
    logFailure = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, (call) async {
          calls.add(call);
          if (call.method == 'hangar.reclaimAccess')
            return {'generation': 6, 'saved': savedPassword};
          if (call.method == 'hangar.submit') return exchange.future;
          if (call.method == 'hangar.logs' &&
              call.arguments['cacheOnly'] == false &&
              logFailure) {
            throw PlatformException(code: 'empty', message: '机库日志响应为空');
          }
          return switch (call.method) {
            'hangar.plannerSources' => {'updated': true},
            'app.settings' => {'translation': true},
            'profile.get' => {'presence': 'ONLINE'},
            'hangar.list' => {
              'account': 'fixture',
              'groups': [
                {
                  'quantity': 2,
                  'members': [
                    for (final id in [101, 105]) {...fixture, 'id': id},
                  ],
                },
              ],
              'heroes': [],
            },
            'hangar.buyback' => {
              'items': [
                {'name': '回购测试船', 'id': 304, 'quantity': 1},
              ],
            },
            'hangar.catalog' => {
              'starts': [
                ...ships,
                {
                  'id': '4',
                  'name': 'Mustang Alpha',
                  'original': 'Mustang Alpha',
                  'price': 3000,
                  'paid': null,
                  'owned': true,
                },
              ],
              'targets': ships,
            },
            'hangar.logs' => {
              'items': [
                for (
                  var i = call.arguments['offset'] as int;
                  i < logCount && i < (call.arguments['offset'] as int) + 40;
                  i++
                )
                  {
                    'id': 'log-$i',
                    'name': logCount == 1 ? '单件日志' : '日志记录 $i',
                    'type': 'CREATED',
                    'time': DateTime(
                      2026,
                      11,
                      30,
                      19,
                      45,
                    ).millisecondsSinceEpoch,
                    'order': 'ABC123',
                  },
              ],
              'total': logCount,
              'types': ['CREATED'],
            },
            'hangar.plan' => {
              'total': call.arguments['start'] == '4' ? 7500 : 7000,
              'estimatedTotal': call.arguments['start'] == '4',
              'owned': 0,
              'remaining': 4500,
              'standard': 4500,
              'savings': 0,
              'steps': [
                {
                  'from': call.arguments['start'] == '4'
                      ? 'Mustang Alpha'
                      : 'Aurora',
                  'to': 'Arrow',
                  'owned': false,
                  'price': 4500,
                },
              ],
            },
            _ => throw StateError('Unexpected ${call.method}'),
          };
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, null),
  );
  Future<void> open(
    WidgetTester t, {
    Widget home = const HangarPage(),
    bool settle = true,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(404, 850);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      prism.PrismApp(
        darkTheme: prism.ThemeData(brightness: Brightness.dark),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: const [
          RefugeStringsDelegate(),
          GlobalWidgetsLocalizations.delegate,
          // ignore: deprecated_member_use
          GlobalCupertinoLocalizations.delegate,
          // ignore: deprecated_member_use
          GlobalMaterialLocalizations.delegate,
        ],
        builder: (c, child) => prism.ViewScope(
          size: MediaQuery.sizeOf(c),
          isMobile: true,
          child: DefaultTextStyle(
            style: const TextStyle(fontSize: 16, color: Color(0xff202020)),
            child: child!,
          ),
        ),
        home: home,
      ),
    );
    if (settle) await t.pumpAndSettle();
  }

  testWidgets(
    'a list count appears only after the section has a snapshot or confirmed result',
    (t) async {
      final hangarRead = Completer<void>(), buybackRead = Completer<void>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(refugeApi, (call) async {
            if (call.method == 'hangar.list') {
              if (call.arguments['cacheOnly'] == false) {
                await hangarRead.future;
                throw PlatformException(code: 'offline', message: '无法读取机库');
              }
              return {'groups': []};
            }
            if (call.method == 'hangar.buyback') {
              if (call.arguments['cacheOnly'] == false)
                await buybackRead.future;
              return {'items': []};
            }
            return <String, dynamic>{};
          });
      await open(t, settle: false);
      await t.pump();
      expect(find.text('机库清单'), findsOneWidget);
      expect(find.bySemanticsLabel('机库清单  0 件'), findsNothing);
      await t.tap(find.text('回购'));
      await t.pump();
      expect(find.text('回购清单'), findsOneWidget);
      expect(find.bySemanticsLabel('回购清单  0 件'), findsNothing);
      buybackRead.complete();
      hangarRead.complete();
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('回购清单  0 件'), findsOneWidget);
      await t.tap(find.text('机库'));
      await t.pumpAndSettle();
      expect(find.text('无法读取机库'), findsOneWidget);
      expect(find.text('机库清单'), findsOneWidget);
      expect(find.bySemanticsLabel('机库清单  0 件'), findsNothing);
    },
  );

  testWidgets(
    'manual refresh during startup reaches RSI and keeps the saved list on expiry',
    (t) async {
      final initialRead = Completer<void>();
      final refreshFlags = <bool>[];
      var loginRequests = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(refugeApi, (call) async {
            if (call.method != 'hangar.list') return <String, dynamic>{};
            if (call.arguments['cacheOnly'] == false) {
              final force = call.arguments['refresh'] == true;
              refreshFlags.add(force);
              if (force)
                throw PlatformException(
                  code: 'rsi_session_expired',
                  message: 'RSI 登录已失效',
                );
              await initialRead.future;
            }
            return {
              'groups': [
                {
                  'quantity': 1,
                  'members': [
                    {...fixture, 'id': 101},
                  ],
                },
              ],
            };
          });
      await open(
        t,
        home: RefugePreferences(
          values: const {},
          change: (k, v) async {},
          logout: () async {},
          reauthenticate: () async {
            loginRequests++;
          },
          child: const HangarPage(),
        ),
      );
      for (var i = 0; i < 2; i++) {
        await t.tap(
          find.byWidgetPredicate(
            (w) => w is prism.IconButton && w.tooltip == '机库更多操作',
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('刷新'));
        await t.pumpAndSettle();
      }
      expect(refreshFlags, [false]);
      initialRead.complete();
      await t.pumpAndSettle();
      expect(refreshFlags, [false, true]);
      expect(find.text('显示上次的机库数据'), findsNothing);
      expect(find.text('RSI Aurora'), findsOneWidget);
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is prism.IconButton && w.tooltip == '机库更多操作',
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('重新验证'));
      await t.pumpAndSettle();
      expect(loginRequests, 1);
    },
  );

  testWidgets(
    'startup uses the inherited language and an older refresh keeps the new language',
    (t) async {
      final prefs = ValueNotifier(false);
      addTearDown(prefs.dispose);
      final pending = Completer<void>();
      var synced = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(refugeApi, (call) async {
            calls.add(call);
            if (call.method == 'hangar.list') {
              final chinese = call.arguments['translate'] == true;
              if (!call.arguments['cacheOnly']) {
                await pending.future;
                synced = true;
              }
              final name = chinese
                  ? (synced ? '更新后的极光' : '极光')
                  : (synced ? 'Updated Aurora' : 'Aurora');
              return {
                'groups': [
                  {
                    'quantity': 1,
                    'members': [
                      {...fixture, 'name': name, 'id': 101},
                    ],
                  },
                ],
              };
            }
            if (call.method == 'hangar.buyback') {
              return {
                'items': [
                  {
                    'id': 3,
                    'quantity': 1,
                    'name': call.arguments['translate'] == true
                        ? '回购箭矢'
                        : 'Arrow Buyback',
                  },
                ],
              };
            }
            return <String, dynamic>{};
          });
      await open(
        t,
        home: ValueListenableBuilder<bool>(
          valueListenable: prefs,
          builder: (_, language, child) => RefugePreferences(
            values: {'translation': language},
            change: (_, _) async {},
            logout: () async {},
            reauthenticate: () async {},
            child: child!,
          ),
          child: const HangarPage(),
        ),
      );
      expect(calls.first.method, 'hangar.list');
      expect(calls.first.arguments, {'cacheOnly': true, 'translate': false});
      expect(calls.where((call) => call.method == 'app.settings'), isEmpty);
      expect(find.text('Aurora'), findsOneWidget);
      await t.tap(find.text('回购'));
      await t.pumpAndSettle();
      expect(find.text('Arrow Buyback'), findsOneWidget);
      prefs.value = true;
      await t.pumpAndSettle();
      expect(find.text('回购箭矢'), findsOneWidget);
      await t.tap(find.text('机库'));
      await t.pumpAndSettle();
      expect(find.text('极光'), findsOneWidget);
      pending.complete();
      await t.pumpAndSettle();
      expect(find.text('更新后的极光'), findsOneWidget);
      expect(find.text('Updated Aurora'), findsNothing);
      for (final method in ['hangar.list', 'hangar.buyback']) {
        expect(
          calls.where(
            (r) => r.method == method && r.arguments['cacheOnly'] == false,
          ),
          hasLength(1),
        );
      }
    },
  );

  testWidgets('a late hangar rejection leaves buyback and planner usable', (
    t,
  ) async {
    final online = Completer<void>();
    final saved = {
      'groups': [
        {
          'quantity': 1,
          'members': [
            {...fixture, 'id': 101},
          ],
        },
      ],
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, (call) async {
          calls.add(call);
          if (call.method == 'hangar.list') {
            if (call.arguments['cacheOnly'] == true ||
                call.arguments['refresh'] == true)
              return saved;
            await online.future;
            throw PlatformException(code: 'expired', message: '请重新登录 RSI');
          }
          if (call.method == 'hangar.buyback') {
            return {
              'items': [
                {'name': '回购测试船', 'quantity': 1},
              ],
            };
          }
          if (call.method == 'hangar.catalog')
            return {'starts': ships, 'targets': ships};
          return <String, dynamic>{};
        });
    await open(t);
    final switcher = find.byType(HangarSections);
    expect(switcher, findsOneWidget);
    await t.tap(find.descendant(of: switcher, matching: find.text('回购')));
    await t.pumpAndSettle();
    expect(
      calls.where(
        (r) => r.method == 'hangar.list' && r.arguments['cacheOnly'] == false,
      ),
      hasLength(1),
    );
    online.complete();
    await t.pumpAndSettle();
    expect(find.text('请重新登录 RSI'), findsNothing);
    expect(find.text('回购测试船'), findsOneWidget);
    await t.tap(find.text('升级'));
    await t.pumpAndSettle();
    expect(find.text('请重新登录 RSI'), findsNothing);
    expect(find.text('升级规划'), findsOneWidget);
    await t.tap(find.text('回购'));
    await t.pumpAndSettle();
    final buybackReads = calls.where((r) => r.method == 'hangar.buyback');
    expect(buybackReads.length, 3);
    expect(buybackReads.last.arguments['refresh'], isTrue);
    await t.tap(find.text('机库'));
    await t.pumpAndSettle();
    expect(find.text('请重新登录 RSI'), findsNothing);
    expect(find.text('RSI Aurora'), findsOneWidget);
    await t.pumpAndSettle();
    expect(
      calls.lastWhere((r) => r.method == 'hangar.list').arguments['refresh'],
      true,
    );
    expect(find.text('请重新登录 RSI'), findsNothing);
  });

  for (final count in [1, 8, 47]) {
    testWidgets(
      'fleet shows right edge dots only during a swipe ($count ships)',
      (t) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(refugeApi, (call) async {
              if (call.method != 'hangar.list') return <String, dynamic>{};
              return {
                'groups': [
                  {
                    'quantity': 1,
                    'members': [
                      {...fixture, 'id': 100},
                    ],
                  },
                ],
                'heroes': [
                  for (var i = 0; i < count; i++)
                    {
                      'id': 100,
                      'heroKey': 'ship-$i',
                      'name': 'Vehicle $i',
                      'package': '舰船 / 游戏包',
                      'current': r'$240',
                      'price': r'$195',
                      'insurance': 'LTI',
                    },
                ],
              };
            });
        await open(t);
        final fleet = find.bySemanticsLabel('Vehicle 0');
        final card = t.getRect(fleet);
        final dots = find.byKey(const ValueKey('fleet-page-dots'));
        expect(find.text('1/$count'), findsNothing);
        expect(dots, findsNothing);
        final surface = find.byKey(const ValueKey('fleet-shell-ship-0'));
        final initialSurface = t.getRect(surface);
        expect(initialSurface.height, closeTo(124, .1));
        final drag = await t.startGesture(card.center);
        await drag.moveBy(const Offset(0, -23));
        await drag.moveBy(const Offset(0, -44));
        await t.pump();
        await t.pump(const Duration(milliseconds: 115));
        if (count == 1) {
          expect(dots, findsNothing);
          await drag.cancel();
          await t.pumpAndSettle();
          return;
        }
        expect(dots, findsOneWidget);
        final incoming = find.byKey(const ValueKey('fleet-shell-ship-1'));
        expect(t.getRect(surface).top, lessThan(initialSurface.top - 35));
        expect(t.getRect(incoming).top, greaterThan(t.getRect(surface).bottom));
        expect(t.getRect(incoming).top, lessThan(initialSurface.bottom));
        expect(
          t.widget<DecoratedBox>(surface).decoration,
          isA<ShapeDecoration>(),
        );
        expect(t.getCenter(dots).dx, closeTo(card.right - 12, 1));
        expect(t.getCenter(dots).dy, closeTo(card.center.dy, 2));
        expect(
          dots,
          paintsExactlyCountTimes(#drawCircle, count > 9 ? 9 : count),
        );
        await drag.up();
        await t.pump();
        await t.pump(const Duration(milliseconds: 235));
        expect(dots, findsOneWidget);
        await t.pumpAndSettle();
        expect(dots, findsNothing);
        expect(find.bySemanticsLabel('Vehicle 1'), findsOneWidget);
        expect(
          t.getSemantics(find.bySemanticsLabel('Vehicle 1')).value,
          contains('2 / $count'),
        );
        await t.drag(find.bySemanticsLabel('Vehicle 1'), const Offset(0, 70));
        await t.pumpAndSettle();
        expect(fleet, findsOneWidget, reason: 'reverse swipe');
        final cancel = await t.startGesture(card.center);
        await cancel.moveBy(const Offset(0, 25));
        await cancel.moveBy(const Offset(0, 32));
        await t.pump();
        await t.pump(const Duration(milliseconds: 110));
        expect(dots, findsOneWidget);
        await cancel.cancel();
        await t.pumpAndSettle();
        expect(fleet, findsOneWidget, reason: 'pointer cancellation');
        expect(dots, findsNothing);
        await t.drag(fleet, const Offset(0, 70));
        await t.pumpAndSettle();
        expect(find.bySemanticsLabel('Vehicle ${count - 1}'), findsOneWidget);
        expect(dots, findsNothing);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'fleet swipes vertically and list actions review the exact pledge',
    (t) async {
      const longTitle = '升级 – 银河 到 600i 旅行版 Warbond Edition';
      final rows = [
        for (final id in [101, 105])
          {...fixture, 'id': id, 'name': longTitle, 'date': '2026年11月9日'},
      ];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(refugeApi, (call) async {
            if (call.method == 'hangar.list')
              return {
                'account': 'fixture',
                'groups': [
                  {'quantity': 2, 'members': rows},
                ],
                'heroes': [
                  for (final (i, ship) in ['Centaurus', 'M80'].indexed)
                    {
                      'id': rows.first['id'],
                      'heroKey': '101:$ship:$i',
                      'name': ship,
                      'package': '舰船 / 游戏包',
                      'current': i == 0 ? r'$275' : '—',
                      'price': r'$240',
                      'priceLabel': '整包可融',
                      'insurance': 'LTI',
                    },
                ],
              };
            return <String, dynamic>{};
          });
      await open(t);
      final fleet = find.bySemanticsLabel('Centaurus');
      expect(t.getRect(fleet).left, closeTo(24, 1));
      expect(t.getRect(fleet).width, closeTo(404 - 48, 1));
      final before = t.getTopLeft(find.text(longTitle));
      await t.drag(fleet, const Offset(0, -65));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('M80'), findsOneWidget);
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is prism.IconButton && w.tooltip == '机库更多操作',
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('刷新'));
      await t.pumpAndSettle();
      final active = t.getSemantics(find.bySemanticsLabel('M80'));
      expect(active.value, contains('价值 —，可融 \$240'));
      expect(t.getTopLeft(find.text(longTitle)), before);
      expect(find.text('2026-11-09'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('赠送').last);
      await t.pumpAndSettle();
      expect(find.text('选择物品'), findsOneWidget);
      await t.tap(find.text('#105  2026-11-09'));
      await t.pumpAndSettle();
      expect(find.text('#105'), findsOneWidget);
      expect(find.text('收件人邮箱'), findsOneWidget);
    },
  );
  testWidgets('use the same insurance groups in the filter and the list', (
    t,
  ) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, (call) async {
          if (call.method != 'hangar.list') return <String, dynamic>{};
          return {
            'groups': [
              {
                'quantity': 1,
                'members': [
                  {...fixture, 'id': 201},
                ],
              },
              {
                'quantity': 1,
                'members': [
                  {
                    ...fixture,
                    'name': 'Galaxy 600i CCU',
                    'original': 'Galaxy 600i CCU',
                    'upgrade': true,
                    'insurance': '10Y',
                    'insuranceGroup': '10年及以上',
                    'type': '升级',
                    'id': 202,
                  },
                ],
              },
            ],
            'heroes': [],
          };
        });
    await open(t);
    await t.tap(find.text('筛选').hitTestable());
    await t.pumpAndSettle();
    expect(find.text('永久保险'), findsOneWidget);
    await t.tap(find.text('10年及以上'));
    await t.pumpAndSettle();
    await t.tap(find.text('完成'));
    await t.pumpAndSettle();
    expect(find.text('RSI Aurora'), findsNothing);
    expect(find.text('Galaxy 600i CCU'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'CCU sheet aligns both ships and prices beside the module artwork',
    (t) async {
      final item = {
        ...fixture,
        'id': 106,
        'name': '银河升级',
        'entries': [
          {'title': '升级 - 银河 To 600i Touring', 'upgradeModule': true},
          {
            'title': '升级 - 银河 To 600i Touring',
            'upgradeModule': true,
            'image': 'module-fixture',
          },
          ...(fixture['entries'] as List),
        ],
        'contains': ['120月保险'],
        'type': '升级',
        'insurance': '10Y',
        'insuranceGroup': '10年及以上',
        'upgrade': true,
        'from': '银河',
        'to': '600i 旅行版',
        'fromPrice': null,
        'toPrice': r'$435',
      };
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            refugeApi,
            (call) async => call.method == 'hangar.list'
                ? {
                    'groups': [
                      {
                        'quantity': 1,
                        'members': [item],
                      },
                    ],
                    'heroes': [],
                  }
                : <String, dynamic>{},
          );
      await open(t);
      await t.tap(find.text('银河升级'));
      await t.pumpAndSettle();
      final photo = find.byWidgetPredicate(
        (w) => w is SizedBox && w.width == 120 && w.height == 80,
      );
      expect(
        photo,
        findsNWidgets(2),
      ); // Illustrated route and the additional paint.
      expect(find.text('升级 - 银河 To 600i Touring'), findsNothing);
      expect(find.text('测试涂装'), findsOneWidget);
      expect(find.text('120月保险'), findsOneWidget);
      expect(find.text('10Y'), findsOneWidget);
      expect(find.text('在库'), findsOneWidget);
      expect(find.text('Attributed'), findsNothing);
      final image = t.getRect(photo.first);
      expect(t.getRect(find.text('升级包含')).bottom, lessThanOrEqualTo(image.top));
      expect(t.getRect(photo.last).top, greaterThan(image.bottom));
      final source = t.getRect(find.text('从'));
      final target = t.getRect(find.text('到'));
      expect(source.left, greaterThan(image.right));
      expect(target.left, source.left);
      expect(target.top, greaterThan(source.bottom));
      expect(t.getCenter(find.text(r'$435')).dy, closeTo(target.center.dy, 4));
      expect(find.text('升级路径'), findsNothing);
      expect(find.text('—'), findsWidgets);
    },
  );

  testWidgets(
    'a stale log keeps loaded records without presenting the transport exception',
    (t) async {
      logFailure = true;
      await open(t);
      await t.tap(
        find
            .byWidgetPredicate(
              (w) => w is prism.AppBarActionButton && w.data.tooltip == '机库日志',
            )
            .first,
      );
      await t.pumpAndSettle();
      expect(find.text('单件日志'), findsOneWidget);
      expect(find.text('机库日志响应为空'), findsNothing);
      expect(find.text('显示上次的机库日志'), findsNothing);
      final refresh = find.bySemanticsLabel('刷新').hitTestable().last;
      await t.tap(refresh);
      await t.pumpAndSettle();
      expect(find.text('显示上次的机库日志'), findsOneWidget);
      expect(find.text('单件日志'), findsOneWidget);
      logFailure = false;
      await t.tap(refresh);
      await t.pumpAndSettle();
      expect(find.text('显示上次的机库日志'), findsNothing);
      expect(find.text('单件日志'), findsOneWidget);
    },
  );

  testWidgets(
    'owned CCUs keep separate pledge IDs, endpoint prices, discounts, filters and order',
    (t) async {
      final upgrades = [
        for (final id in [801, 802, 803])
          {
            ...fixture,
            'id': id,
            'upgrade': true,
            'name': 'CCU $id',
            'from': id == 803 ? '银河' : '奥罗拉',
            'rawFrom': id == 803 ? 'Galaxy' : 'Aurora',
            'to': id == 803 ? '600i 旅行版' : '箭矢',
            'canApply': id != 802,
            'fromPrice': id == 803 ? r'$400' : r'$30',
            'toPrice': id == 803 ? r'$435' : r'$75',
            'price': id == 803 ? r'$10' : r'$45',
            'savings': id == 803 ? r'$25' : r'$0',
          },
      ];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            refugeApi,
            (call) async => call.method == 'hangar.list'
                ? {
                    'groups': [
                      {'quantity': 2, 'members': upgrades.take(2).toList()},
                      {
                        'quantity': 1,
                        'members': [upgrades.last],
                      },
                    ],
                    'heroes': [],
                  }
                : <String, dynamic>{},
          );
      await open(t);
      await t.tap(find.text('升级'));
      await t.pumpAndSettle();
      await t.tap(find.text('机库 CCU 3'));
      await t.pumpAndSettle();
      expect(find.text('#801'), findsOneWidget);
      expect(find.text('#802'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('#801')).dy,
        lessThan(t.getTopLeft(find.text('#803')).dy),
      );
      await t.tap(find.text('排序').hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text('节约从高到低').hitTestable());
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.text('#803')).dy,
        lessThan(t.getTopLeft(find.text('#801')).dy),
      );
      await t.tap(find.text('筛选').hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text('有优惠'));
      await t.pumpAndSettle();
      expect(find.text('#801'), findsNothing);
      expect(find.text(r'$400'), findsOneWidget);
      expect(find.text(r'$435'), findsOneWidget);
      expect(find.text(r'可融 $10'), findsOneWidget);
      expect(find.text(r'节约 $25'), findsOneWidget);
      await t.enterText(find.byType(EditableText).last, 'Galaxy');
      await t.pumpAndSettle();
      expect(find.text('#803'), findsOneWidget);
      await t.tap(find.text('#803'));
      await t.pumpAndSettle();
      expect(find.text('物品详情'), findsOneWidget);
      final sheet = find.byType(RefugeSheetPanel);
      // The header and the audit rows both identify this exact pledge.
      expect(
        find.descendant(of: sheet, matching: find.text('#803')),
        findsNWidgets(2),
      );
      expect(
        find.descendant(of: sheet, matching: find.text('#801')),
        findsNothing,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'dark detail fades against its actual sheet surface while scrolling',
    (t) async {
      t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      await open(t);
      await t.tap(find.text('RSI Aurora'));
      await t.pumpAndSettle();
      await t.tap(find.text('#105'));
      await t.pumpAndSettle();
      final panel = find.byType(RefugeSheetPanel).last;
      expect(
        t.widget<RefugeSheetPanel>(panel).edgeColor,
        const Color(0xff2c2c2e),
      );
      final list = find
          .descendant(of: panel, matching: find.byType(ListView))
          .last;
      final gesture = await t.startGesture(t.getCenter(list));
      await gesture.moveBy(const Offset(0, -170));
      await t.pump();
      await gesture.moveBy(const Offset(0, -110));
      await t.pump();
      await t.pump();
      expect(t.takeException(), isNull);
      await gesture.up();
      await t.pumpAndSettle();
      expect(find.text('物品详情').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'log timeline keeps its title and scrolls across both page boundaries',
    (t) async {
      logCount = 84;
      await open(t);
      await t.tap(
        find
            .byWidgetPredicate(
              (w) => w is prism.AppBarActionButton && w.data.tooltip == '机库日志',
            )
            .first,
      );
      await t.pumpAndSettle();
      expect(find.text('机库日志'), findsOneWidget);
      expect(find.text('2026年11月30日'), findsOneWidget);
      final list = find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first;
      await t.scrollUntilVisible(find.text('日志记录 83'), 470, scrollable: list);
      await t.pumpAndSettle();
      await t.tap(find.text('日志记录 83'));
      await t.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (w) => w is prism.SelectableText && w.data == 'ABC123',
        ),
        findsOneWidget,
      );
      expect(find.text('机库日志').hitTestable(), findsOneWidget);
      expect(find.text('下一页'), findsNothing);
      expect(
        calls
            .where(
              (c) => c.method == 'hangar.logs' && c.arguments['offset'] > 0,
            )
            .map((c) => c.arguments['offset']),
        [40, 80],
      );
    },
  );
  Future<void> reclaim(WidgetTester t) async {
    exchange = Completer();
    await open(t);
    await t.tap(find.text('RSI Aurora'));
    await t.pumpAndSettle();
    await t.tap(find.text('#105'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('回收').last);
    await t.pumpAndSettle();
  }

  testWidgets(
    'saved exchange opens at review, binds exact IDs and ignores a second press',
    (t) async {
      await reclaim(t);
      expect(find.byType(CupertinoTextField), findsNothing);
      expect(find.text(r'$30.00'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('增加数量'));
      await t.pump();
      expect(find.text(r'$60.00'), findsOneWidget);
      await t.tap(find.text('确认回收'));
      await t.tap(find.text('确认回收'));
      await t.pump();
      expect(find.text('正在验证…'), findsOneWidget);
      final submit =
          calls.singleWhere((e) => e.method == 'hangar.submit').arguments
              as Map;
      expect(submit.containsKey('password'), isFalse);
      expect(submit['ids'], [105, 101]);
      expect(submit['useSaved'], true);
      expect(submit['generation'], 6);
      reclaimProgress.value = (id: 105, step: 0);
      await t.pump();
      expect(find.text('正在核对物品…'), findsOneWidget);
      reclaimProgress.value = (id: 105, step: 1);
      await t.pump();
      expect(find.text('正在回收 1/2'), findsOneWidget);
      exchange.complete({'status': 'PARTIAL', 'message': '已回收 1 件'});
      await t.pumpAndSettle();
      expect(find.text('已回收 1 件'), findsOneWidget);
      expect(find.text('确认回收'), findsNothing);
      await t.tap(find.text('返回机库'));
      await t.pumpAndSettle();
      expect(find.text('物品详情'), findsNothing);
    },
  );

  testWidgets(
    'cancel unlock and a lost saved credential both leave a working form',
    (t) async {
      await reclaim(t);
      exchange.complete({'status': 'CANCELLED'});
      await t.tap(find.text('确认回收'));
      await t.pumpAndSettle();
      expect(find.text('确认回收'), findsOneWidget);
      exchange = Completer()..complete({'status': 'PASSWORD_REQUIRED'});
      await t.tap(find.text('确认回收'));
      await t.pumpAndSettle();
      expect(find.byType(CupertinoTextField), findsOneWidget);
      expect(find.text('请输入当前 RSI 密码'), findsOneWidget);
      expect(calls.where((e) => e.method == 'hangar.submit'), hasLength(2));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('物品详情'), findsOneWidget);
    },
  );

  testWidgets(
    'manual exchange clears the field and cannot repeat a timed out submission',
    (t) async {
      savedPassword = false;
      await reclaim(t);
      await t.tap(find.text('确认回收'));
      await t.pumpAndSettle();
      expect(calls.where((e) => e.method == 'hangar.submit'), isEmpty);
      await t.enterText(
        find.byType(CupertinoTextField),
        'Mixed local fixture 67',
      );
      await t.tap(find.text('确认回收'));
      await t.pump();
      final submit =
          calls.singleWhere((e) => e.method == 'hangar.submit').arguments
              as Map;
      expect(submit['password'], 'Mixed local fixture 67');
      expect(submit['ids'], [105]);
      expect(
        t
            .widget<CupertinoTextField>(find.byType(CupertinoTextField))
            .controller!
            .text,
        isEmpty,
      );
      await t.pump(const Duration(seconds: 131));
      await t.pumpAndSettle();
      expect(find.textContaining('连接超时'), findsOneWidget);
      expect(find.text('确认回收'), findsNothing);
      exchange.complete({'status': 'CONFIRMED'});
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('返回机库'), findsNothing);
      expect(calls.where((e) => e.method == 'hangar.submit'), hasLength(1));
    },
  );

  testWidgets(
    'a stacked pledge opens the selected copy with five non-overlapping actions',
    (t) async {
      await open(t);
      expect(find.text('×2'), findsOneWidget);
      await t.tap(find.text('RSI Aurora'));
      await t.pumpAndSettle();
      await t.tap(find.text('#105'));
      await t.pumpAndSettle();
      expect(find.text('物品详情'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is SizedBox && w.width == 120 && w.height == 120,
        ),
        findsOneWidget,
      );
      final thumbnail = find.byWidgetPredicate(
        (w) => w is SizedBox && w.width == 120 && w.height == 80,
      );
      expect(thumbnail, findsOneWidget);
      expect(
        t.getRect(find.text('测试涂装')).left,
        greaterThan(t.getRect(thumbnail).right),
      );
      // The originating list stays mounted behind the sheet.
      expect(find.text('#105').hitTestable(), findsWidgets);
      expect(find.text('单件可融'), findsOneWidget);
      expect(find.text('当前'), findsOneWidget);
      expect(find.text('节约'), findsOneWidget);
      final rects = [
        for (final label in ['日志', '赠送', '官网', '升级', '回收'])
          t.getRect(find.bySemanticsLabel(label).last),
      ];
      for (final r in rects) {
        expect(
          r.top,
          greaterThan(600),
          reason: 'toolbar should float at the bottom: $rects',
        );
        expect(r.width, greaterThanOrEqualTo(44), reason: '$rects');
        expect(r.height, greaterThanOrEqualTo(44), reason: '$rects');
      }
      final gaps = [
        for (int i = 1; i < rects.length; i++)
          rects[i].left - rects[i - 1].right,
      ];
      expect(gaps.every((g) => g >= -0.01), isTrue, reason: '$rects');
      expect(gaps.first, greaterThan(gaps[1]));
      expect(gaps.last, greaterThan(gaps[2]));
      await t.tap(find.bySemanticsLabel('日志').last);
      await t.pumpAndSettle();
      expect(find.text('单件日志'), findsOneWidget);
      expect(
        calls.lastWhere((c) => c.method == 'hangar.logs').arguments['id'],
        105,
      );
    },
  );
  testWidgets(
    'root buyback and planner support searchable selected ships and price eligibility',
    (t) async {
      await open(t);
      await t.tap(find.text('回购'));
      await t.pumpAndSettle();
      expect(find.text('回购测试船'), findsOneWidget);
      await t.tap(find.text('升级'));
      await t.pumpAndSettle();
      expect(find.text('升级规划'), findsOneWidget);
      await t.tap(find.text('起始舰船'));
      await t.pumpAndSettle();
      expect(find.text(r'可融 $25.00'), findsOneWidget);
      expect(find.text('参考标价'), findsOneWidget);
      await t.enterText(find.byType(EditableText), 'Aur');
      await t.pumpAndSettle();
      expect(find.text('Arrow'), findsNothing);
      await t.tap(find.text('Aurora'));
      await t.pumpAndSettle();
      await t.tap(find.text('起始舰船'));
      await t.pumpAndSettle();
      final selected = find
          .ancestor(of: find.text('Aurora'), matching: find.byType(Semantics))
          .evaluate()
          .where((e) => (e.widget as Semantics).properties.selected == true);
      expect(selected, isNotEmpty);
      await t.tap(find.text('Aurora').hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text('目标舰船'));
      await t.pumpAndSettle();
      expect(find.text('Aurora').hitTestable(), findsNothing);
      await t.tap(find.text('Arrow').hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text('最少追加支出'));
      await t.pumpAndSettle();
      await t.tap(find.text('计算升级路线'));
      await t.pumpAndSettle();
      final args = calls.lastWhere((c) => c.method == 'hangar.plan').arguments;
      expect(args['start'], '1');
      expect(args['target'], '2');
      expect(args['objective'], 1);
      expect(find.text('成本明细'), findsOneWidget);
      expect(find.text('CCU 链可融价值'), findsOneWidget);
      await t.tap(find.text('起始舰船'));
      await t.pumpAndSettle();
      await t.tap(find.text('Mustang Alpha').hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text('计算升级路线'));
      await t.pumpAndSettle();
      expect(find.text('预估 CCU 链可融价值'), findsOneWidget);
      expect(find.textContaining('≈'), findsNothing);
      expect(find.text('起始舰船现价'), findsNothing);
      expect(find.text('补入金额'), findsOneWidget);
      expect(find.text('预计总优惠'), findsOneWidget);
      expect(find.text('CCU 链可融价值'), findsNothing);
    },
  );
}
