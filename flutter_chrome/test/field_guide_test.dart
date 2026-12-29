import 'dart:async';
// Use the same Cupertino widget as RequestStatus in the pinned Android engine.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/catalog_query.dart';
import 'package:refuge_chrome/pages/secondary_pages.dart';
import 'package:refuge_chrome/pages/secondary_data.dart';
import 'package:refuge_chrome/refuge_shell.dart';

final _messenger =
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

Future<void> _open(
  WidgetTester t,
  Widget target,
  Future<dynamic> Function(MethodCall) handle, {
  bool english = false,
  double width = 384,
  double scale = 1,
}) async {
  t.view.physicalSize = Size(width, 900);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(t.view.reset);
  _messenger.setMockMethodCallHandler(refugeApi, handle);
  addTearDown(() => _messenger.setMockMethodCallHandler(refugeApi, null));
  await t.pumpWidget(
    RefugeShell(
      initial: {
        'authenticated': true,
        'motion': false,
        'english': english,
        'glass': false,
      },
    ),
  );
  await t.pumpAndSettle();
  t
      .state<NavigatorState>(find.byType(Navigator).first)
      .push(prism.CardPageRoute(builder: (_) => target));
  await t.pumpAndSettle();
}

const _from = {
  'id': '11',
  'name': 'HDMS-Lathan',
  'system': 'Stanton',
  'quantity': 75,
  'price': 100.0,
  'date': 1798365190,
};
const _to = {
  'id': '18',
  'name': 'Fallow Field',
  'system': 'Pyro',
  'quantity': 17,
  'price': 200.0,
  'date': 1798362190,
};
const _run = {
  'id': '1',
  'name': 'Gold',
  'from': _from,
  'to': _to,
  'profit': 1600.0,
  'outlay': 1600.0,
  'boxes': [
    {'size': 8, 'count': 2},
  ],
  'quantity': 16,
  'return': 100,
  'margin': 100.0,
  'date': 1798362190,
};
Map<String, dynamic> _craft(int count, int quality) => {
  'id': '14',
  'title': 'Sample blueprint',
  'count': count,
  'volume': '${.25 * count}',
  'craftSeconds': 60 * count,
  'shopping': [
    {
      'name': 'Gold',
      'amount': '${.25 * count} SCU',
      'quality': quality,
      'ore': 'Gold',
    },
  ],
  'materials': [
    {
      'id': '0',
      'label': 'Frame',
      'selected': '0',
      'options': [
        {
          'id': '0',
          'name': 'Gold',
          'code': 'GOLD',
          'minQuality': 500,
          'grades': [553, 644, 959, 1000],
        },
      ],
      'rows': [
        {'label': '数量', 'value': '${.25 * count} SCU'},
        {'label': 'Power Pips', 'value': quality >= 959 ? '+2' : '0'},
      ],
    },
  ],
};

Future<void> _tap(WidgetTester t, String label) async {
  final f = find.text(label).last;
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  test('compact equipment identifiers keep field boundaries', () {
    expect(CatalogQuery('P4AR').matches(['P4-AR Rifle']), isTrue);
    expect(CatalogQuery('M2-C').matches(['M2 C']), isTrue);
    expect(CatalogQuery('P4AR').matches(['P4', 'AR']), isFalse);
    expect(CatalogQuery('1234').matches(['12-34']), isFalse);
  });

  test(
    'page order is pinned and an unsafe continuation leaves existing pages intact',
    () async {
      var current = 'local/5.0.0/3';
      var bad = false;
      final cursors = <String>[];
      _messenger.setMockMethodCallHandler(refugeApi, (call) async {
        final args = call.arguments as Map;
        final start = args['offset'] as int;
        if (start > 0) cursors.add(args['pageToken'] as String);
        return {
          'pageToken': current,
          'total': 3,
          'rows': [
            {'id': bad ? 0 : start},
          ],
        };
      });
      addTearDown(() => _messenger.setMockMethodCallHandler(refugeApi, null));
      final list = CatalogPageState('knowledge.list');
      addTearDown(list.dispose);
      await list.select({'kind': 'blueprints'});
      await list.next();
      expect(cursors.single, 'local/5.0.0/3');
      current = 'online/5.0.0/3';
      await list.refresh();
      expect(cursors.last, current);
      expect(list.rows.length, 2);
      bad = true;
      await list.next();
      expect(list.error, isNotNull);
      expect(list.rows.map((e) => e['id']), [0, 1]);
      bad = false;
      current = 'online/5.0.1/3';
      await list.next();
      expect(list.error, isNotNull);
      expect(list.rows.length, 2);
    },
  );

  test(
    'newer query wins over a slow result, refresh failure retains rows',
    () async {
      final old = Completer<dynamic>();
      _messenger.setMockMethodCallHandler(refugeApi, (call) async {
        if (call.arguments['query'] == 'a') return old.future;
        if (call.arguments['refresh'] == true)
          throw PlatformException(code: 'unavailable');
        return {
          'rows': [
            {'name': 'B'},
          ],
          'total': 1,
        };
      });
      addTearDown(() => _messenger.setMockMethodCallHandler(refugeApi, null));
      final list = CatalogPageState('terminal.search');
      final first = list.select({'query': 'a'});
      await list.select({'query': 'b'});
      old.complete({
        'rows': [
          {'name': 'A'},
        ],
        'total': 1,
      });
      await first;
      expect(list.rows.single['name'], 'B');
      await list.refresh();
      expect(list.refreshed, isFalse);
      expect(list.error, isNotNull);
      expect(list.rows.single['name'], 'B');
      list.dispose();
    },
  );

  testWidgets(
    'a pending trade refresh cannot block or overwrite the shop page',
    (t) async {
      final pending = Completer<dynamic>();
      final checks = <String>[];
      await _open(t, const TerminalPage(root: false), (call) async {
        if (call.method == 'market.routes')
          return {
            'rows': [_run],
            'total': 1,
          };
        if (call.method == 'market.refresh') {
          checks.add('routes');
          return pending.future;
        }
        if (call.method == 'market.offers') checks.add('retail');
        if (call.method == 'market.retail') {
          return {
            'rows': [
              {
                'id': '1',
                'vehicle': true,
                'places': 3,
                'name': 'Titan',
                'price': 22720,
              },
            ],
            'total': 1,
          };
        }
        return <String, dynamic>{};
      });
      await t.tap(find.text('贸易行情'));
      for (final ms in [0, 360, 150, 90]) {
        await t.pump(Duration(milliseconds: ms));
      }
      expect(find.text('Gold'), findsOneWidget);
      await t.tap(find.text('购租'));
      await t.pumpAndSettle();
      expect(find.text('Titan'), findsOneWidget);
      expect(checks, ['routes', 'retail']);
      pending.completeError(
        PlatformException(code: 'offline', message: 'Old error'),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Old error'), findsNothing);
      expect(find.text('Titan'), findsOneWidget);
    },
  );

  for (final english in [false, true]) {
    testWidgets(
      'narrow trading, return trip and hold editor (English $english)',
      (t) async {
        final queries = <Map>[];
        await _open(
          t,
          const TerminalPage(root: false),
          (call) async {
            if (call.method == 'market.routes') {
              final args = call.arguments as Map;
              queries.add(args);
              return args['from'] == '18'
                  ? {'rows': [], 'total': 0}
                  : {
                      'rows': [_run],
                      'total': 1,
                    };
            }
            return <String, dynamic>{};
          },
          width: 320,
          scale: 1.2,
          english: english,
        );
        await _tap(t, english ? 'Trade' : '贸易行情');
        expect(find.text('Gold'), findsOneWidget);
        expect(queries.first['capacity'], 32);
        expect(queries.first['legal'], true);
        await _tap(t, 'Gold');
        expect(find.text('8 SCU × 2'), findsOneWidget);
        await _tap(t, english ? 'Find return cargo' : '查找返程货物');
        expect(queries.last['from'], '18');
        expect(queries.last['to'], '11');
        await _tap(t, english ? 'Search both systems' : '按星系查找');
        expect(queries.last['from'], 'system/Pyro');
        expect(queries.last['to'], 'system/Stanton');
        await _tap(t, '32 SCU');
        final fields = find.byType(EditableText);
        await t.enterText(fields.last, '1500');
        await _tap(t, english ? 'Apply' : '应用');
        expect(queries.last['budget'], 1500);
      },
    );

    testWidgets(
      'offline batch and resource quality use local calculations (English $english)',
      (t) async {
        int reads = 0;
        final changes = <Map>[];
        await _open(
          t,
          const RecordDetailPage(
            kind: 'blueprints',
            id: '14',
            title: 'Sample blueprint',
          ),
          (call) async {
            if (call.method == 'knowledge.detail') {
              reads++;
              return _craft(1, 500);
            }
            if (call.method == 'knowledge.calculate') {
              final args = call.arguments as Map;
              changes.add(args);
              return _craft(
                args['count'],
                args['materials']['0']?['quality'] ?? 500,
              );
            }
            return <String, dynamic>{};
          },
          width: 332,
          scale: 1.2,
          english: english,
        );
        final requests = reads;
        await _tap(t, '1');
        await t.enterText(find.byType(EditableText).last, '3');
        await _tap(t, english ? 'Apply' : '应用');
        expect(changes.last['count'], 3);
        expect(find.text('0.75 SCU'), findsWidgets);
        await _tap(t, english ? 'Ore grades' : '矿物档位');
        await _tap(t, '959');
        expect(changes.last['materials']['0']['quality'], 959);
        expect(reads, requests);
        expect(find.text('+2'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'mission quantities, choices, and literal briefing survive language toggles',
    (t) async {
      await _open(
        t,
        const RecordDetailPage(
          kind: 'missions',
          id: 'q',
          title: 'Test mission',
        ),
        (call) async {
          final zh = call.arguments?['chinese'] == true;
          if (call.method == 'knowledge.detail')
            return {
              'id': 'q',
              'title': 'Test mission',
              'rawTitle': '[LOCATION] cargo',
              'titleMarkup': '<EM4>Nyx</EM4> cargo',
              'description': zh ? '交货点在尼克斯' : 'Deliver in Nyx',
              'descriptionMarkup': zh
                  ? '交货点在[LOCATION]'
                  : 'Deliver in [LOCATION]',
              'deliveries': [
                {
                  'orders': [
                    {
                      'id': 'Aluminium',
                      'kind': 'minerals',
                      'name': 'Aluminium',
                      'amount': '2 SCU',
                    },
                  ],
                },
                {
                  'orders': [
                    {'name': 'Quartz', 'amount': '2 SCU'},
                  ],
                },
              ],
            };
          return <String, dynamic>{};
        },
        width: 320,
        scale: 1.25,
      );
      expect(find.text('2 SCU'), findsNWidgets(2));
      expect(find.text('交货方案任选一组'), findsOneWidget);
      await _tap(t, '任务原文');
      expect(find.text('交货点在[LOCATION]', findRichText: true), findsOneWidget);
      await _tap(t, 'EN');
      expect(
        find.text('Deliver in [LOCATION]', findRichText: true),
        findsOneWidget,
      );
    },
  );

  testWidgets('mining sites share exact yields and open the matching moon', (
    t,
  ) async {
    const grade = {
      'weight': 2,
      'min': 5.7,
      'max': 11.7,
      'method': 'ship',
      'system': 'Stanton',
    };
    const ore = {
      'id': 'Gold',
      'name': 'Gold',
      'originalName': 'Gold',
      'sites': 2,
      'code': 'GOLD',
    };
    final visits = <Map>[];
    await _open(
      t,
      const TerminalPage(root: false),
      (call) async {
        if (call.method == 'mining.ore')
          return {
            ...ore,
            'methods': ['ship'],
            'systems': ['Stanton'],
            'locations': [
              {...grade, 'name': 'Yela', 'alias': 'Yela'},
              {...grade, 'name': 'Cellin', 'alias': 'Cellin'},
              {
                ...grade,
                'name': 'Cellin',
                'alias': 'Cellin',
                'terrain': 'arid_01',
              },
            ],
          };
        if (call.method == 'mining.list') {
          if (call.arguments['place'] != null) {
            visits.add(call.arguments as Map);
            return {
              'methods': ['ship'],
              'rows': [
                {...ore, ...grade},
                {...ore, ...grade, 'name': 'Copper', 'id': 'Copper'},
              ],
            };
          }
          return {
            'rows': [ore],
            'systems': ['Stanton'],
          };
        }
        return <String, dynamic>{};
      },
      width: 320,
      scale: 1.25,
      english: true,
    );
    await _tap(t, 'Mining');
    await _tap(t, 'Gold');
    expect(find.text('5.7–11.7%'), findsNWidgets(2));
    expect(find.text('Cellin'), findsNWidgets(2));
    await _tap(t, 'Yela');
    expect(visits.single, containsPair('system', 'Stanton'));
    expect(visits.single, containsPair('method', 'ship'));
    expect(visits.single, containsPair('place', 'Yela'));
    expect(find.text('Copper'), findsOneWidget);
  });

  testWidgets(
    'in-game supply changes quantities without touching the RSI cart',
    (t) async {
      final calls = <String>[];
      final counts = <String, int>{};
      final pending = Completer<void>();
      const initial = {
        'id': 'q1',
        'name': 'P4-AR',
        'price': 4138,
        'places': 4,
        'categoryName': 'Weapon',
      };
      await _open(
        t,
        const TerminalPage(root: false),
        (call) async {
          calls.add(call.method);
          if (call.method == 'market.retail')
            return {
              'total': 1,
              'rows': [initial],
              'counts': {...counts},
            };
          if (call.method == 'market.supply') {
            final args = call.arguments as Map;
            if (args['action'] == null && args['summary'] != true) {
              await pending.future;
            }
            if (args['action'] == 'set') {
              final id = args['id'] as String;
              if (args['quantity'] == 0) {
                counts.remove(id);
              } else {
                counts[id] = args['quantity'] as int;
              }
            }
            final qty = counts['q1'] ?? 0;
            final price = args['lowest'] == true ? 3900 : 4138;
            return {
              'counts': {...counts},
              'cost': price * qty,
              'priced': counts.length,
              'systems': ['Stanton', 'Pyro'],
              'stops': [
                if (qty > 0)
                  {
                    'name': 'Area 18',
                    'system': 'Stanton',
                    'cost': qty * price,
                    'stores': [
                      {
                        'name': 'CenterMass Area 18',
                        'id': '107',
                        'lines': [
                          {
                            ...initial,
                            'quantity': qty,
                            'price': price,
                            'cost': price * qty,
                            'date': 1797666552,
                            'available': true,
                          },
                        ],
                      },
                    ],
                  },
              ],
            };
          }
          return <String, dynamic>{};
        },
        width: 320,
        scale: 1.2,
      );
      await _tap(t, '贸易行情');
      await _tap(t, '购租');
      await t.tap(find.bySemanticsLabel('加入采购清单 P4-AR'));
      await t.pumpAndSettle();
      expect(counts, {'q1': 1});
      final bag = find.byWidgetPredicate(
        (w) => w is prism.IconButton && w.tooltip == '采购清单',
      );
      await t.tap(bag);
      await t.pump();
      await t.pump(const Duration(milliseconds: 620));
      expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
      expect(find.text('还没有商品'), findsNothing);
      pending.complete();
      await t.pumpAndSettle();
      expect(find.byType(CupertinoActivityIndicator), findsNothing);
      expect(find.text('Area 18'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('增加数量 P4-AR'));
      await t.pumpAndSettle();
      expect(counts, {'q1': 2});
      expect(find.text('8,276 aUEC'), findsOneWidget);
      await _tap(t, '最低总价');
      expect(find.text('7,800 aUEC'), findsOneWidget);
      expect(
        calls.where((k) => k.contains('cart') || k.startsWith('store.')),
        isEmpty,
      );
    },
  );

  testWidgets(
    'stock delta stays read-only and cannot overwrite the manual list',
    (t) async {
      final requests = <Map>[];
      await _open(
        t,
        fittingSupplyPage(
          fitting: {
            'branch': 'LIVE',
            'ship': 'orig_m80',
            'slot': 1,
            'knownVersion': '5.0.0-LIVE.13486822',
          },
          vessel: 'M80',
        ),
        (call) async {
          if (call.method == 'market.supply') {
            requests.add(call.arguments as Map);
            return {
              'cost': 0,
              'counts': {'m7a': 1},
              'priced': 0,
              'missing': [
                {'name': 'M7A', 'quantity': 1, 'id': 'm7a'},
              ],
            };
          }
          return <String, dynamic>{};
        },
      );
      expect(find.text('M80'), findsOneWidget);
      expect(find.text('M7A'), findsOneWidget);
      expect(find.bySemanticsLabel('从清单移除 M7A'), findsNothing);
      expect(find.bySemanticsLabel('增加数量 M7A'), findsNothing);
      await _tap(t, '最低总价');
      expect(requests.length, 2);
      expect(
        requests.every(
          (r) => r['fitting']['ship'] == 'orig_m80' && !r.containsKey('action'),
        ),
        isTrue,
      );
    },
  );

  testWidgets('ship and item outlets keep rent and buy separate', (t) async {
    final values = [
      {..._from, 'type': 'buy'},
      {..._to, 'type': 'rent'},
    ];
    await _open(
      t,
      const RecordDetailPage(kind: 'terminal', id: '11', title: 'Ship'),
      (call) async {
        if (call.method == 'terminal.detail')
          return {
            'id': '11',
            'title': 'Ship',
            'category': 'VEHICLES',
            'hasShopTab': true,
            'cargoCapacity': 8,
            'maxBox': 2,
            'gameOffers': values,
          };
        if (call.method == 'market.offers') return {'rows': values};
        return <String, dynamic>{};
      },
    );
    await _tap(t, '获取方式');
    expect(find.text('HDMS-Lathan'), findsOneWidget);
    expect(find.text('Fallow Field'), findsNothing);
    await _tap(t, '租赁');
    expect(find.text('Fallow Field'), findsOneWidget);
    expect(find.text('HDMS-Lathan'), findsNothing);
    expect(find.text('暂无获取记录'), findsNothing);
  });
}
