// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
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
int inLocal = 0, upgradedInCart = 0;
Future<dynamic> fixture(MethodCall m) async {
  calls.add(m);
  final a = m.arguments as Map;
  switch (m.method) {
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
        'inCart': 1,
        'pending': false,
      };
    case 'store.add':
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
      return {
        'ids': [1],
      };
    case 'store.upgradeQuote':
      return {
        'ticket': 'ccu-q',
        'price': 'USD 40（税前）',
        'inCart': upgradedInCart,
      };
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
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    calls.clear();
    upgradedInCart = 0;
    inLocal = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, fixture);
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, null),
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
    'Store keeps local selection, confirms exact online quantity, and opens checkout separately',
    (t) async {
      await launch(t);
      await tap(t, find.text('Arrow'));
      await tap(t, find.text('存入本地清单'));
      expect(inLocal, 1);
      await tap(t, find.text('官网加购'));
      expect(find.text(r'$70'), findsOneWidget);
      await tap(t, find.text('增加'));
      expect(find.text('确认加入 2 件'), findsOneWidget);
      expect(calls.where((x) => x.method == 'store.add'), isEmpty);
      await tap(t, find.text('确认加入 2 件'));
      expect(find.text('RSI 已确认加入 2 件商品'), findsOneWidget);
      final add = calls.singleWhere((x) => x.method == 'store.add');
      expect(add.arguments, {'ticket': 'test-offer', 'quantity': 2});
      expect(calls.where((x) => x.method == 'store.checkout'), isEmpty);
      await tap(t, find.text('打开 RSI 官网购物车'));
      expect(calls.where((x) => x.method == 'store.checkout'), hasLength(1));
      expect(find.text('测试官网结算入口'), findsOneWidget);
      expect(inLocal, 1);
    },
  );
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
      expect(find.text('USD 40（税前）'), findsOneWidget);
      expect(
        calls.singleWhere((x) => x.method == 'store.upgradeQuote').arguments,
        {'source': 1, 'target': 2, 'sku': 777},
      );
      await tap(t, find.text('加入购物车并前往官网'));
      await tap(t, find.text('取消'));
      expect(calls.where((x) => x.method == 'store.addUpgrade'), isEmpty);
      await tap(t, find.text('加入购物车并前往官网'));
      await tap(t, find.text('确认加入 RSI 购物车'));
      expect(
        calls.singleWhere((x) => x.method == 'store.addUpgrade').arguments,
        {'ticket': 'ccu-q'},
      );
      expect(calls.where((x) => x.method == 'store.checkout'), hasLength(1));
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
      expect(find.text(r'$40'), findsOneWidget);
      await tap(t, find.text('Arrow').last);
      expect(find.text('选择升级版本'), findsNothing);
      expect(find.text('USD 40（税前）'), findsOneWidget);
      expect(calls.where((m) => m.method == 'store.addUpgrade'), isEmpty);
      await tap(t, find.text('目标舰船'));
      expect(find.text('Aurora LX'), findsOneWidget);
      expect(find.text('选择目标舰船'), findsOneWidget);
    },
  );
  testWidgets(
    'existing CCU opens the official checkout without adding another',
    (t) async {
      upgradedInCart = 1;
      await launch(t);
      await tap(t, find.byTooltip('升级'));
      await tap(t, find.text('Arrow').last);
      expect(find.text('选择升级版本'), findsNothing);
      await tap(t, find.text('Aurora LX'));
      expect(find.text('官网购物车中已有 1 件'), findsOneWidget);
      expect(find.text('加入购物车并前往官网'), findsNothing);
      await tap(t, find.text('打开 RSI 官网购物车'));
      expect(calls.where((m) => m.method == 'store.addUpgrade'), isEmpty);
      expect(calls.where((m) => m.method == 'store.checkout'), hasLength(1));
    },
  );
}
