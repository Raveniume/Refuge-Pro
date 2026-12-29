// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/pages/store_controller.dart';
import 'package:refuge_chrome/pages/store_page.dart';
import 'package:refuge_chrome/strings.dart';

const products = [
  {
    'id': '101',
    'name': 'Arrow',
    'title': 'Arrow',
    'metadata': '单船',
    'manufacturer': 'Anvil',
    'description': 'Light fighter',
    'price': 7500,
    'category': '舰船',
    'warbond': false,
    'stockLimited': true,
    'available': true,
    'image': '',
  },
  {
    'id': '102',
    'name': 'Polaris',
    'tags': ['Limited Time'],
    'vip': true,
    'title': 'Polaris',
    'metadata': 'RSI',
    'description': 'Corvette',
    'price': 65000,
    'category': '舰船',
    'warbond': true,
    'image': '',
  },
  {
    'id': '103',
    'name': 'Livery',
    'title': 'Livery',
    'metadata': 'RSI',
    'description': 'Paint',
    'price': 450,
    'category': '涂装',
    'warbond': false,
    'image': '',
  },
];
final calls = <MethodCall>[];
bool cartUnavailable = false;
int inLocal = 0, upgradedInCart = 0, waveInCart = 0;
bool additionalEdition = false,
    uncertainWave = false,
    throttleSources = false,
    confirmedEmpty = false;
Future<dynamic> fixture(MethodCall m) async {
  calls.add(m);
  final a = m.arguments as Map;
  switch (m.method) {
    case 'store.saleCalendar':
      return false;
    case 'store.products':
      return {
        'products': products,
        'categories': ['舰船', '涂装'],
      };
    case 'store.discountCount':
      return {'count': 1};
    case 'store.details':
      return {
        'description': 'Test ship details',
        'manufacturer': 'Anvil',
        'details': {'乘员': '1'},
        'images': [],
      };
    case 'store.cart':
      if (a['action'] == 'add') inLocal++;
      if (a['action'] == 'remove') inLocal--;
      if (a['action'] == 'clear') inLocal = 0;
      return {
        'lines': [
          if (inLocal > 0) {'product': products.first, 'quantity': inLocal},
        ],
      };
    case 'store.offer':
      return {
        'ticket': 'test-offer',
        'sku': '101',
        'title': 'Arrow',
        'price': 7000,
        'min': 1,
        'max': 3,
        'inCart': a['creditWave'] == true ? waveInCart : 1,
        'pending': false,
      };
    case 'store.add':
      if (uncertainWave) return {'status': 'UNCERTAIN', 'message': '加购结果未确认'};
      return {'status': 'CONFIRMED', 'message': 'RSI 已确认'};
    case 'store.checkout':
      throw PlatformException(code: 'fixture', message: '测试官网结算入口');
    case 'store.ccus':
      return {
        'ships': [
          {
            'id': 1,
            'name': 'Aurora LX',
            'owned': true,
            'title': 'Aurora LX',
            'focus': 'starter',
            'manufacturer': 'RSI',
            'msrp': 3500,
            'skus': [],
          },
          {
            'id': 2,
            'name': 'Arrow',
            'title': 'Arrow',
            'focus': 'fighter',
            'manufacturer': 'Anvil',
            'msrp': 8000,
            'skus': [
              {
                'id': 777,
                'title': '战争债券版',
                'warbond': true,
                'limitedTime': true,
                'price': 7500,
                'body': 'Test edition',
              },
              if (additionalEdition)
                {'id': 778, 'title': '标准版', 'warbond': false, 'price': 8000},
            ],
          },
        ],
        'currency': 'USD',
      };
    case 'store.targets':
      return {
        'targets': [
          {
            'id': 2,
            'skus': [
              {'id': 777, 'upgradePrice': 4000},
            ],
          },
        ],
      };
    case 'store.sources':
      if (throttleSources) {
        if (a['mode'] == 'cache') return {'known': confirmedEmpty, 'ids': []};
        throw PlatformException(
          code: 'rsi_store_throttled',
          message: 'RSI 暂时限流',
        );
      }
      return {
        'ids': [1],
      };
    case 'store.upgradeQuote':
      if (cartUnavailable) return {'price': r'$40', 'cartUnavailable': true};
      return {'ticket': 'ccu-q', 'price': r'$40', 'inCart': upgradedInCart};
    case 'store.addUpgrade':
      return {'status': 'CONFIRMED', 'message': 'RSI 已确认'};
    default:
      throw UnsupportedError(m.method);
  }
}

Future<void> launch(WidgetTester t) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(412, 900);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
  await t.pumpWidget(
    prism.PrismApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: const [
        RefugeStringsDelegate(), GlobalWidgetsLocalizations.delegate,
        // ignore: deprecated_member_use
        GlobalCupertinoLocalizations.delegate,
        // ignore: deprecated_member_use
        GlobalMaterialLocalizations.delegate,
      ],
      builder: (c, child) => prism.ViewScope(
        size: const Size(412, 900),
        isMobile: true,
        child: child!,
      ),
      home: const StorePage(),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  test(
    'same audience and language reuse artwork without leaking checkout data',
    () {
      final catalog = StoreController();
      addTearDown(catalog.dispose);
      catalog.products = [...products];
      catalog.audience = 'member';
      const locale = ('zh', true, 1);
      catalog.rememberDetail('101', locale, {
        'manufacturer': 'Anvil',
        'details': {'乘员': '1'},
        'price': 1,
        'upgradeTargetId': 'temp',
      });
      final row = catalog.cachedDetail('101', locale);
      expect(row['details'], {'乘员': '1'});
      expect(row.containsKey('upgradeTargetId'), isFalse);
      expect(row.containsKey('price'), isFalse);
      expect(catalog.products.first['manufacturer'], 'Anvil');
      expect(catalog.cachedDetail('101', ('en', false, 1)), isEmpty);
      catalog.audience = 'public';
      expect(catalog.cachedDetail('101', locale), isEmpty);
    },
  );

  test(
    'Store populates discount badge before opening upgrades and retains the count on failure',
    () async {
      final binding =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var fail = false;
      final reads = <bool>[];
      binding.setMockMethodCallHandler(refugeApi, (m) async {
        if (m.method != 'store.discountCount') return fixture(m);
        final online = m.arguments['refresh'] == true;
        reads.add(online);
        if (fail && online) throw PlatformException(code: 'offline');
        return {'count': online || fail ? 6 : 2};
      });
      final controller = StoreController();
      addTearDown(controller.dispose);
      await controller.load();
      await Future<void>.delayed(Duration.zero);
      expect(reads, [false, true]);
      expect(controller.discounts, 6);
      fail = true;
      await controller.load(refresh: true);
      await Future<void>.delayed(Duration.zero);
      expect(controller.discounts, 6);
    },
  );

  test('ship titles outrank prose in default order only', () {
    final catalog = StoreController();
    addTearDown(catalog.dispose);
    catalog.products = [
      {...products.first, 'description': 'Travel the galaxy. 探索银河。'},
      {...products[1], 'name': 'Galaxy', 'alias': '银河'},
    ];
    for (final search in ['galaxy', '银河']) {
      catalog.filter(query: search, order: '默认');
      expect(catalog.visible.map((row) => row['id']), ['102', '101']);
      catalog.filter(order: '价格从低到高');
      expect(catalog.visible.first['id'], '101');
    }
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    calls.clear();
    upgradedInCart = 0;
    cartUnavailable = false;
    inLocal = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, fixture);
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, null),
  );
  testWidgets(
    'a single ship uses one title, paired actions and the catalog price',
    (t) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(refugeApi, (call) async {
            if (call.method == 'store.details') {
              return {
                'upgradeTargetId': 77,
                'wikiShips': [
                  {'id': 'test', 'name': 'Arrow'},
                ],
                'description': 'Airframe',
                'details': {'乘员': '1', '尺寸': 'Small'},
              };
            }
            return fixture(call);
          });
      await launch(t);
      await tap(t, find.text('Arrow'));
      final sheet = find
          .ancestor(of: find.text('商品介绍'), matching: find.byType(ListView))
          .first;
      Finder onSheet(String name) =>
          find.descendant(of: sheet, matching: find.text(name));
      expect(onSheet('Arrow'), findsOneWidget);
      expect(
        t.getTopLeft(onSheet('Arrow')).dy,
        closeTo(t.getTopLeft(onSheet(r'$75')).dy, 1),
      );
      expect(
        t.getCenter(onSheet('载具资料')).dy,
        closeTo(t.getCenter(onSheet('选择升级')).dy, 1),
      );
      expect(
        t.getCenter(onSheet('乘员')).dy,
        closeTo(t.getCenter(onSheet('厂商')).dy, 1),
      );
      t.view.physicalSize = const Size(320, 700);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(onSheet('选择升级'), findsOneWidget);
    },
  );

  testWidgets(
    'a private product closes when only the anonymous catalogue is available',
    (t) async {
      var guest = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(refugeApi, (call) async {
            if (call.method == 'store.products') {
              return {
                'products': guest ? products.skip(1).toList() : products,
                'categories': ['舰船', '涂装'],
                'audience': guest ? 'public' : 'member',
              };
            }
            if (call.method == 'store.productPrice') {
              guest = true;
              return {'unavailable': true};
            }
            return fixture(call);
          });
      await launch(t);
      await tap(t, find.text('Arrow'));
      await t.pumpAndSettle();
      expect(find.text('商品详情'), findsNothing);
      expect(find.text('Arrow'), findsNothing);
      expect(find.text('Polaris'), findsOneWidget);
      expect(find.textContaining('重新登录'), findsNothing);
    },
  );
  testWidgets(
    'sale and concierge badges stay inside the illustration on a narrow phone',
    (t) async {
      await launch(t);
      t.view.physicalSize = const Size(320, 760);
      await t.pumpAndSettle();
      final listRow = find
          .ancestor(
            of: find.text('Polaris'),
            matching: find.byType(MergeSemantics),
          )
          .first;
      final photo = find
          .descendant(of: listRow, matching: find.byType(ClipRSuperellipse))
          .first;
      final flag = find.descendant(of: listRow, matching: find.text('限时'));
      final vip = find.descendant(
        of: listRow,
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == '礼宾',
        ),
      );
      final r = t.getRect(photo);
      expect(r.contains(t.getCenter(vip)), isTrue);
      expect(r.contains(t.getCenter(flag)), isTrue);
      expect(t.getCenter(vip).dx, lessThan(t.getCenter(flag).dx));
      expect(t.getCenter(vip).dy, lessThan(t.getCenter(flag).dy));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'a rate-limited catalogue keeps its cached products without a banner',
    (t) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(refugeApi, (call) async {
            if (call.method == 'store.products' &&
                call.arguments['mode'] == 'refresh') {
              throw PlatformException(
                code: 'rsi_store_throttled',
                message: 'RSI 商店暂时限制请求，请稍后刷新',
              );
            }
            return fixture(call);
          });
      await launch(t);
      expect(find.text('Arrow'), findsOneWidget);
      expect(find.textContaining('限制请求'), findsNothing);
      expect(find.text('重试'), findsNothing);
    },
  );

  testWidgets('a fresh directory skips passive re-entry but never a pull', (
    t,
  ) async {
    var live = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, (call) async {
          final data = await fixture(call);
          if (call.method == 'store.products') {
            if (call.arguments['mode'] == 'refresh') live++;
            return {...data as Map, 'recentlyChecked': true};
          }
          return data;
        });
    await launch(t);
    expect(find.text('Arrow'), findsOneWidget);
    expect(live, 0);
    await t.timedDragFrom(
      const Offset(205, 365),
      const Offset(0, 350),
      const Duration(milliseconds: 630),
    );
    await t.pumpAndSettle();
    expect(live, 1);
    expect(find.text('Arrow'), findsOneWidget);
  });

  testWidgets(
    'failed pull leaves priced products anchored and the next pull recovers',
    (t) async {
      bool offline = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(refugeApi, (call) async {
            if (offline &&
                call.method == 'store.products' &&
                call.arguments['mode'] == 'refresh') {
              throw PlatformException(code: 'offline', message: '离线');
            }
            return fixture(call);
          });
      await launch(t);
      final row = find.text('Arrow');
      final y = t.getTopLeft(row).dy;
      Future<void> pull() async {
        await t.timedDragFrom(
          const Offset(205, 365),
          const Offset(0, 350),
          const Duration(milliseconds: 630),
        );
        await t.pumpAndSettle();
      }

      offline = true;
      await pull();
      expect(find.text('未更新'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
      expect(t.getTopLeft(row).dy, closeTo(y, 1));
      offline = false;
      await pull();
      expect(find.text('未更新'), findsNothing);
      expect(t.getTopLeft(row).dy, closeTo(y, 1));
      offline = true;
      await pull();
      offline = false;
      await t.tap(find.text('未更新'));
      await t.pumpAndSettle();
      expect(find.text('未更新'), findsNothing);
      expect(t.getTopLeft(row).dy, closeTo(y, 1));
    },
  );

  testWidgets(
    'Store filters categories, price and Warbond, sorts visible product rows',
    (t) async {
      await launch(t);
      expect(find.text('Anvil'), findsOneWidget);
      expect(find.text('单船'), findsNothing);
      expect(find.text('RSI'), findsOneWidget);
      final firstProductElement = t.element(find.byKey(const ValueKey('101')));
      expect(
        t.getTopLeft(find.text('Arrow')).dy,
        lessThan(t.getTopLeft(find.text('Polaris')).dy),
      );
      await tap(t, find.text('排序：默认'));
      await tap(t, find.text('价格从高到低'));
      expect(
        t.element(find.byKey(const ValueKey('101'))),
        same(firstProductElement),
      );
      expect(
        t.getTopLeft(find.text('Polaris')).dy,
        lessThan(t.getTopLeft(find.text('Arrow')).dy),
      );
      await tap(t, find.text('筛选'));
      final titleY = t.getCenter(find.text('筛选商品')).dy;
      expect((t.getCenter(find.text('完成')).dy - titleY).abs(), lessThan(12));
      await tap(t, find.text(r'$500+'));
      expect(find.text('已选 1 项'), findsOneWidget);
      await t.tapAt(const Offset(20, 64));
      await t.pumpAndSettle();
      expect(find.text('筛选商品'), findsNothing);
      expect(find.text('Arrow'), findsOneWidget);
      await tap(t, find.text('筛选'));
      await tap(t, find.text(r'$500+'));
      await tap(t, find.byType(prism.Switch));
      await tap(t, find.text('完成'));
      expect(find.text('Polaris'), findsOneWidget);
      expect(find.text('Arrow'), findsNothing);
      await tap(t, find.text('涂装'));
      expect(find.text('没有符合条件的商品'), findsOneWidget);
      await tap(t, find.text('已筛选'));
      await tap(t, find.text('全部'));
      await tap(t, find.byType(prism.Switch));
      await tap(t, find.text('完成'));
      expect(find.text('Livery'), findsOneWidget);
    },
  );
  testWidgets(
    'product actions float over the scroll view and leave room for the last specification',
    (t) async {
      await launch(t);
      await tap(t, find.text('Arrow'));
      t.view.physicalSize = const Size(320, 520);
      await t.pumpAndSettle();
      final list = find
          .ancestor(of: find.text('商品介绍'), matching: find.byType(ListView))
          .first;
      final action = find.text('官网加购');
      expect(t.getRect(list).bottom, greaterThan(t.getCenter(action).dy));
      await t.drag(list, const Offset(0, -600));
      await t.pumpAndSettle();
      expect(
        t.getBottomLeft(find.text('乘员')).dy,
        lessThan(t.getTopLeft(action).dy),
      );
      expect(find.bySemanticsLabel('存入本地清单'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Store keeps local selection, confirms exact online quantity, and opens checkout separately',
    (t) async {
      await launch(t);
      await tap(t, find.text('Arrow'));
      expect(find.text('商品详情'), findsOneWidget);
      expect(find.text('商品介绍'), findsOneWidget);
      expect(find.text('Test ship details'), findsOneWidget);
      expect(find.text('规格'), findsOneWidget);
      expect(find.text('选择升级'), findsNothing);
      await tap(t, find.bySemanticsLabel('存入本地清单'));
      expect(inLocal, 1);
      await tap(t, find.text('官网加购'));
      expect(find.text(r'$70'), findsOneWidget);
      await tap(t, find.bySemanticsLabel('增加'));
      expect(find.text('确认加入 2 件'), findsOneWidget);
      expect(calls.where((x) => x.method == 'store.add'), isEmpty);
      await tap(t, find.text('确认加入 2 件'));
      expect(find.text('RSI 已确认加入 2 件商品'), findsOneWidget);
      final add = calls.singleWhere((x) => x.method == 'store.add');
      expect(add.arguments, {'ticket': 'test-offer', 'quantity': 2});
      expect(calls.where((x) => x.method == 'store.checkout'), isEmpty);
      await tap(t, find.text('官网购物车'));
      expect(calls.where((x) => x.method == 'store.checkout'), hasLength(1));
      expect(find.text('测试官网结算入口'), findsOneWidget);
      expect(inLocal, 1);
    },
  );
  testWidgets('sale calendar exports local waves without changing the cart', (
    t,
  ) async {
    await launch(t);
    await tap(t, find.text('限量舰船'));
    await tap(t, find.text('开售提醒'));
    expect(find.textContaining('UTC'), findsOneWidget);
    await tap(t, find.byIcon(CupertinoIcons.plus_circle).first);
    await t.ensureVisible(find.text('导出日历'));
    await tap(t, find.text('导出日历'));
    final args =
        calls.singleWhere((m) => m.method == 'store.saleCalendar').arguments
            as Map;
    expect(args['count'], 2);
    expect(args['interval'], 8);
    expect(
      calls.where(
        (m) => m.method == 'store.add' || m.method == 'store.checkout',
      ),
      isEmpty,
    );
  });

  testWidgets('limited standard ship opens a live offer before checkout', (
    t,
  ) async {
    await launch(t);
    await tap(t, find.text('限量舰船'));
    expect(find.text('Arrow'), findsOneWidget);
    expect(find.text('Polaris'), findsNothing);
    await tap(t, find.text('Arrow'));
    expect(calls.singleWhere((m) => m.method == 'store.offer').arguments, {
      'id': '101',
      'creditWave': true,
    });
    expect(calls.where((m) => m.method == 'store.add'), isEmpty);
    await tap(t, find.text('加购并前往结账'));
    expect(calls.where((m) => m.method == 'store.checkout'), hasLength(1));
  });
  testWidgets(
    'a limited ship already in this cart goes to checkout without another add',
    (t) async {
      waveInCart = 1;
      addTearDown(() => waveInCart = 0);
      await launch(t);
      await tap(t, find.text('限量舰船'));
      await tap(t, find.text('Arrow'));
      expect(find.text('已在官网购物车'), findsOneWidget);
      expect(find.text('加购并前往结账'), findsNothing);
      await tap(t, find.text('官网购物车'));
      expect(calls.where((m) => m.method == 'store.add'), isEmpty);
      expect(calls.where((m) => m.method == 'store.checkout'), hasLength(1));
    },
  );
  testWidgets('an unconfirmed limited add cannot be submitted again', (
    t,
  ) async {
    uncertainWave = true;
    addTearDown(() => uncertainWave = false);
    await launch(t);
    await tap(t, find.text('限量舰船'));
    await tap(t, find.text('Arrow'));
    await tap(t, find.text('加购并前往结账'));
    expect(find.text('加购结果未确认'), findsOneWidget);
    expect(find.text('加购并前往结账'), findsNothing);
    await tap(t, find.text('我已核对，更新报价'));
    expect(calls.where((m) => m.method == 'store.reviewCart'), isEmpty);
    expect(calls.where((m) => m.method == 'store.add'), hasLength(1));
    await tap(t, find.text('官网购物车'));
    expect(calls.where((m) => m.method == 'store.checkout'), hasLength(1));
  });
  testWidgets(
    'CCU filters valid sources by edition SKU and sends only the confirmed quote',
    (t) async {
      await launch(t);
      final badge = find.byKey(const ValueKey('badge:升级'));
      expect(badge, findsOneWidget);
      expect(
        find.ancestor(of: badge, matching: find.byType(prism.TonalButtonGroup)),
        findsNothing,
      );
      expect(
        t.getRect(find.byTooltip('升级')).contains(t.getCenter(badge)),
        isTrue,
      );
      await t.tapAt(t.getCenter(badge));
      await t.pumpAndSettle();
      await tap(t, find.text('目标舰船'));
      final titleBox = t.getRect(find.text('Arrow').last);
      final tagBox = t.getRect(find.text('战争债券'));
      expect(tagBox.left, greaterThan(titleBox.right));
      expect(tagBox.center.dy, closeTo(titleBox.center.dy, 2));
      final costBox = t.getRect(find.text(r'$75').last);
      final savingsBox = t.getRect(find.text(r'节省 $5'));
      expect(savingsBox.top, greaterThanOrEqualTo(costBox.bottom - 1));
      expect(savingsBox.right, closeTo(costBox.right, 1));

      await tap(t, find.text('Arrow').last);
      expect(find.text('选择升级版本'), findsNothing);
      await tap(t, find.text('起始舰船'));
      expect(find.text('Aurora LX'), findsOneWidget);
      expect(find.text('已拥有'), findsOneWidget);
      expect(
        calls
            .singleWhere(
              (x) =>
                  x.method == 'store.sources' &&
                  !(x.arguments as Map).containsKey('mode'),
            )
            .arguments,
        {'sku': 777},
      );
      await tap(t, find.text('Aurora LX'));
      expect(find.text(r'$40'), findsOneWidget);
      expect(
        calls.singleWhere((x) => x.method == 'store.upgradeQuote').arguments,
        {'source': 1, 'target': 2, 'sku': 777},
      );
      t.view.physicalSize = const Size(320, 800);
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.text('加入购物车')).dy,
        greaterThan(t.getBottomLeft(find.text(r'$40')).dy),
      );
      await tap(t, find.text('加入购物车'));
      expect(t.takeException(), isNull);
      await tap(t, find.text('取消'));
      expect(calls.where((x) => x.method == 'store.addUpgrade'), isEmpty);
      await tap(t, find.text('加入购物车'));
      await tap(t, find.text('确认加购'));
      expect(
        calls.singleWhere((x) => x.method == 'store.addUpgrade').arguments,
        {'ticket': 'ccu-q'},
      );
      expect(calls.where((x) => x.method == 'store.checkout'), hasLength(1));
    },
  );
  testWidgets(
    'two editions remain inline and changing SKU refreshes eligible sources',
    (t) async {
      additionalEdition = true;
      addTearDown(() => additionalEdition = false);
      await launch(t);
      await tap(t, find.byTooltip('升级'));
      await tap(t, find.text('目标舰船'));
      await tap(t, find.text('Arrow').last);
      expect(find.text('升级版本'), findsOneWidget);
      expect(find.text('起始舰船'), findsOneWidget);
      await tap(t, find.text(r'标准版  $80'));
      final last = calls.lastWhere((m) => m.method == 'store.sources');
      expect(last.arguments, {'sku': 778});
      expect(calls.where((m) => m.method == 'store.addUpgrade'), isEmpty);
    },
  );
  testWidgets(
    'both endpoints open immediately and RSI filters editions after picking a source first',
    (t) async {
      await launch(t);
      await tap(t, find.byTooltip('升级'));
      expect(find.text('起始舰船'), findsOneWidget);
      expect(find.text('目标舰船'), findsOneWidget);
      await tap(t, find.text('起始舰船'));
      await tap(t, find.text('Aurora LX'));
      expect(calls.singleWhere((m) => m.method == 'store.targets').arguments, {
        'source': 1,
      });
      await tap(t, find.text('目标舰船'));
      expect(find.text(r'$40'), findsOneWidget);
      await tap(t, find.text('Arrow').last);
      expect(find.text('选择升级版本'), findsNothing);
      expect(find.text(r'$40'), findsOneWidget);
      expect(calls.where((m) => m.method == 'store.addUpgrade'), isEmpty);
      await tap(t, find.text('目标舰船'));
      expect(find.text('选择目标舰船'), findsOneWidget);
    },
  );
  for (final knownEmpty in [false, true]) {
    testWidgets(
      'rate limited source eligibility keeps the target and distinguishes an unknown snapshot: $knownEmpty',
      (t) async {
        throttleSources = true;
        confirmedEmpty = knownEmpty;
        addTearDown(() {
          throttleSources = false;
          confirmedEmpty = false;
        });
        await launch(t);
        await tap(t, find.byTooltip('升级'));
        await tap(t, find.text('目标舰船'));
        await tap(t, find.text('Arrow').last);
        await tap(t, find.text('起始舰船'));
        if (knownEmpty) {
          expect(find.text('没有符合条件的舰船'), findsOneWidget);
          expect(find.text('Aurora LX'), findsNothing);
        } else {
          await tap(t, find.text('Aurora LX'));
          expect(find.text(r'$40'), findsOneWidget);
        }
        expect(calls.where((m) => m.method == 'store.addUpgrade'), isEmpty);
      },
    );
  }
  testWidgets(
    'cart failure preserves upgrade price and retry requires a live ticket',
    (t) async {
      cartUnavailable = true;
      await launch(t);
      await tap(t, find.byTooltip('升级'));
      await tap(t, find.text('目标舰船'));
      await tap(t, find.text('Arrow').last);
      await tap(t, find.text('起始舰船'));
      await tap(t, find.text('Aurora LX'));
      expect(find.text(r'$40'), findsOneWidget);
      expect(find.text('加入购物车'), findsNothing);
      expect(find.text('官网购物车'), findsOneWidget);
      cartUnavailable = false;
      await tap(t, find.text('重试'));
      expect(find.text('加入购物车'), findsOneWidget);
      expect(calls.where((m) => m.method == 'store.addUpgrade'), isEmpty);
    },
  );
  testWidgets(
    'existing CCU opens the official checkout without adding another',
    (t) async {
      upgradedInCart = 1;
      await launch(t);
      await tap(t, find.byTooltip('升级'));
      await tap(t, find.text('目标舰船'));
      await tap(t, find.text('Arrow').last);
      expect(find.text('选择升级版本'), findsNothing);
      await tap(t, find.text('起始舰船'));
      await tap(t, find.text('Aurora LX'));
      expect(find.text('官网购物车中已有 1 件'), findsOneWidget);
      expect(find.text('加入购物车'), findsNothing);
      await tap(t, find.text('官网购物车'));
      expect(calls.where((m) => m.method == 'store.addUpgrade'), isEmpty);
      expect(calls.where((m) => m.method == 'store.checkout'), hasLength(1));
    },
  );
}
