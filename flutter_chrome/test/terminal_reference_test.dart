import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/pages/secondary_pages.dart';
import 'package:refuge_chrome/refuge_shell.dart';

void main() {
  for (final source in [
    'flight',
    'galaxy',
    'tap during download',
    'cancel fullscreen',
    'ship before article',
    'reduced motion',
    'reopen',
    'unavailable',
    'no gallery',
    'no dimensions',
  ]) {
    final retry = source == 'unavailable';
    final initialCard = source == "ship before article";
    final cancel = source == 'cancel fullscreen';
    final early = cancel || source == 'tap during download';
    final reduced = source == 'reduced motion';
    final reopen = source == 'reopen';
    final galaxy = source == 'galaxy';
    final standalone = source.startsWith('no ');
    final measured = source != 'no dimensions';
    final viewport = Size(galaxy ? 320 : 390, 1060);
    testWidgets(
      'ship plate keeps one texture through interrupted turns and fullscreen ($source)',
      (t) async {
        t.view.physicalSize = viewport;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final calls = <MethodCall>[];
        final download = Completer<void>();
        var opens = 0;
        messenger.setMockMethodCallHandler(refugeApi, (call) async {
          calls.add(call);
          if (call.method == 'terminal.model.open') {
            opens++;
            if (early || (reopen && opens == 1)) {
              await download.future;
              if (reopen)
                return {
                  'texture': 89,
                  'frame': [.38, .35, 1.0, .97],
                };
            }
            if (retry && opens == 1) throw PlatformException(code: 'offline');
            return {
              'texture': 93,
              'frame': galaxy ? [.545, .227, 1.0, .98] : [.49, .18, 1.0, .97],
            };
          }
          final header = call.method == 'terminal.shipCard';
          if (call.method != 'terminal.detail' && !header)
            return <String, dynamic>{};
          if (initialCard && !header) await download.future;
          return {
            'title': 'L-22',
            'category': 'VEHICLES',
            'visuals': {
              'modelId': galaxy ? 244 : 305,
              if (!standalone) ...{
                'flightClass': galaxy ? 'rsi_galaxy' : 'krig_l22_alphawolf',
                'flightBuild': 'LIVE',
              },
              if (measured)
                'dimensions': galaxy ? [110, 60, 25] : [21.5, 10.5, 4.2],
              if (!standalone)
                'views': [
                  for (final k in ['oblique', 'top', 'side', 'front', 'back'])
                    {'angle': k},
                ],
            },
            if (!header)
              'sections': [
                {
                  'title': '生命与防护',
                  'rows': [
                    {'label': '船体生命', 'value': '4100 HP'},
                  ],
                },
              ],
            if (!header)
              'factoryEquipment': [
                {'name': 'Cannon', 'size': 4, 'count': 2},
              ],
          };
        });
        addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
        await t.pumpWidget(
          RefugeShell(
            initial: {
              'authenticated': true,
              'motion': !reduced,
              'glass': false,
            },
          ),
        );
        await t.pumpAndSettle();
        final nav = t.state<NavigatorState>(find.byType(Navigator).first);
        nav.push(
          prism.CardPageRoute(
            builder: (_) => RecordDetailPage(
              seed: initialCard ? const {'category': 'VEHICLES'} : const {},
              kind: 'terminal',
              id: 'krig',
              title: 'L-22',
            ),
          ),
        );
        if (initialCard) {
          await t.pumpAndSettle();
          expect(find.byType(Texture), findsOneWidget);
          expect(find.text('原厂配置'), findsNothing);
          expect(find.text('相关图片'), findsNothing);
          await t.tap(find.text("侧视"));
          await t.pumpAndSettle();
          final initial = t.getRect(find.byType(Texture));
          download.complete();
          await t.pumpAndSettle();
          expect(t.getRect(find.byType(Texture)), initial);
          expect(
            calls.where((c) => c.method == "terminal.model.open"),
            hasLength(1),
          );
          expect(
            calls.where((c) => c.method == "terminal.model.close"),
            isEmpty,
          );
          expect(find.text("原厂配置"), findsOneWidget);
          expect(t.takeException(), isNull);
          return;
        }
        if (early || reopen) {
          await t.pump();
          for (var i = 0; i < 40; i++) {
            await t.pump(const Duration(milliseconds: 32));
          }
          expect(find.text('侧视').hitTestable(), findsOneWidget);
        } else {
          await t.pumpAndSettle();
        }
        expect(
          t.getTopLeft(find.text('原厂配置')).dy,
          greaterThan(t.getTopLeft(find.text('船体生命')).dy),
        );
        Iterable<MethodCall> sent(String method) =>
            calls.where((x) => x.method == 'terminal.model$method');
        if (reopen) {
          final first = sent('.open').single.arguments['request'];
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
          expect(sent('.close').single.arguments['request'], first);
          nav.push(
            prism.CardPageRoute(
              builder: (_) => const RecordDetailPage(
                kind: 'terminal',
                id: 'krig',
                title: 'L-22',
              ),
            ),
          );
          await t.pumpAndSettle();
          expect(sent('.open').last.arguments['request'], isNot(first));
          expect(t.widget<Texture>(find.byType(Texture)).textureId, 93);
          download.complete();
          await t.pumpAndSettle();
          expect(t.widget<Texture>(find.byType(Texture)).textureId, 93);
          expect(sent('.close'), hasLength(1));
          expect(t.takeException(), isNull);
          return;
        }
        if (retry || early) {
          expect(find.byType(Texture), findsNothing);
          if (early) {
            await t.tap(find.text('侧视'));
            await t.pump();
          }
          await t.tap(find.text('3D'));
          await t.pump();
          if (cancel) {
            await t.binding.handlePopRoute();
            await t.pump();
            download.complete();
            await t.pumpAndSettle();
            expect(sent('.open'), hasLength(1));
            expect(sent('.close'), isEmpty);
            expect(sent('.detail'), isEmpty);
            expect(t.widget<Texture>(find.byType(Texture)).textureId, 93);
            expect(
              t.getSize(find.byType(Texture)).height,
              lessThan(viewport.height),
            );
            expect(t.takeException(), isNull);
            return;
          }
          if (early) download.complete();
          await t.pumpAndSettle();
          expect(t.widget<Texture>(find.byType(Texture)).textureId, 93);
          expect(t.getSize(find.byType(Texture)), viewport);
          expect(sent('.open'), hasLength(retry ? 2 : 1));
          expect(sent('.detail'), hasLength(1));
          await t.tap(find.bySemanticsLabel('关闭'));
          await t.pumpAndSettle();
          expect(sent('.open'), hasLength(retry ? 2 : 1));
          if (early)
            expect(sent('.turn').last.arguments['yaw'], closeTo(1.570796, .01));
          expect(t.takeException(), isNull);
          return;
        }
        int id() => t.widget<Texture>(find.byType(Texture)).textureId;
        expect(id(), 93);
        final first = t.getRect(find.byType(Texture));
        final inline = sent('.open').single.arguments as Map;
        expect(inline.containsKey('flightClass'), !standalone);
        for (final tab in ['总览', '俯视', '侧视', '正视', '后视']) {
          expect(find.text(tab), findsOneWidget);
        }
        if (galaxy) {
          final card = find
              .ancestor(
                of: find.text('舰船视图'),
                matching: find.byType(ClipRSuperellipse),
              )
              .first;
          final box = t.getRect(card);
          for (final caption in ['25 m', '110 m', '60 m']) {
            final r = t.getRect(find.text(caption));
            expect(r.right, lessThanOrEqualTo(box.right - 10));
            expect(r.left, greaterThanOrEqualTo(box.left + 2));
          }
        }
        await t.tap(find.text('俯视'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 190));
        expect(
          sent('.turn').last.arguments['pitch'],
          reduced ? closeTo(1.570796, .001) : inExclusiveRange(.53, 1.57),
        );
        await t.tap(find.text('正视'));
        await t.pumpAndSettle();
        expect(sent('.turn').last.arguments['yaw'], closeTo(3.141593, .01));
        if (measured)
          expect(
            t.getCenter(find.text('宽')).dy,
            greaterThan(t.getCenter(find.byType(Texture)).dy),
          );
        if (measured)
          expect(
            t.getCenter(find.text('宽')).dy,
            lessThan(t.getCenter(find.text('正视')).dy),
          );
        await t.tap(find.text('总览'));
        await t.pumpAndSettle();
        expect(t.getRect(find.byType(Texture)).width, closeTo(first.width, .1));
        await t.tap(find.text('3D'));
        await t.pump();
        expect(id(), 93);
        if (!reduced) expect(t.getRect(find.byType(Texture)), first);
        for (var i = 0; i < 23; i++) {
          await t.pump(const Duration(milliseconds: 16));
          expect(
            find.byType(Texture),
            findsOneWidget,
            reason: 'opening frame $i',
          );
          expect(id(), 93);
        }
        await t.pumpAndSettle();
        expect(t.getSize(find.byType(Texture)), viewport);
        expect(sent('.detail'), hasLength(1));
        await t.drag(find.byType(Texture), const Offset(123, -78));
        await t.pumpAndSettle();
        await t.tap(find.bySemanticsLabel('切换到横屏'));
        await t.pumpAndSettle();
        expect(sent('.turn').last.arguments['aspect'], greaterThan(1));
        await t.tap(find.bySemanticsLabel('关闭'));
        await t.pump();
        for (var i = 0; i < 21; i++) {
          await t.pump(const Duration(milliseconds: 16));
          expect(
            find.byType(Texture),
            findsOneWidget,
            reason: 'return frame $i',
          );
          expect(id(), 93);
        }
        await t.pumpAndSettle();
        expect(t.getRect(find.byType(Texture)), first);
        expect(sent('.open'), hasLength(1));
        expect(sent(''), isEmpty);
        expect(sent('.close'), isEmpty);
        expect(sent('.turn').last.arguments['pitch'], closeTo(.523599, .01));
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(sent('.close'), hasLength(1));
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'directory scroll crosses both page boundaries without a button',
    (t) async {
      t.view.physicalSize = const Size(390, 840);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final offsets = <int>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(refugeApi, (call) async {
        if (call.method != 'terminal.list') return <String, dynamic>{};
        final start = (call.arguments as Map)['offset'] as int;
        offsets.add(start);
        return {
          'total': 86,
          'rows': [
            for (int i = start; i < start + 40 && i < 86; i++)
              {
                'id': 'id-$i',
                'name': 'Ship $i',
                'manufacturer': 'Origin',
                'usd': r'$60',
              },
          ],
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      await t.pumpWidget(
        const RefugeShell(
          initial: {'authenticated': true, 'motion': false, 'glass': false},
        ),
      );
      await t.pumpAndSettle();
      t
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            prism.CardPageRoute(
              builder: (_) => const TerminalPage(root: false),
            ),
          );
      await t.pumpAndSettle();
      expect(find.text('Ship 0'), findsOneWidget);
      for (var i = 0; i < 22 && find.text('Ship 85').evaluate().isEmpty; i++) {
        await t.dragFrom(const Offset(180, 680), const Offset(0, -710));
        await t.pumpAndSettle();
      }
      expect(offsets.where((i) => i > 0).toList(), [40, 80]);
      expect(find.text('Ship 85'), findsOneWidget);
      expect(find.textContaining('加载更多'), findsNothing);
    },
  );
  testWidgets(
    'vehicle characteristics use compact pairs and retain a real shop tab',
    (t) async {
      t.view.physicalSize = const Size(390, 1080);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final cameras = <MethodCall>[];
      messenger.setMockMethodCallHandler(refugeApi, (call) async {
        if (call.method == 'terminal.model.turn') cameras.add(call);
        return call.method == 'terminal.model.open'
            ? {
                'texture': 42,
                'frame': [.5, .25, 1.0, .98],
              }
            : call.method != 'terminal.detail'
            ? <String, dynamic>{}
            : {
                'title': 'Perseus',
                'category': 'VEHICLES',
                'hasShopTab': true,
                'visuals': {
                  'dimensions': [100, 50, 25],
                  'mass': 4037000,
                  'modelId': 223,
                  'related': [
                    for (final title in ['Cross Section', 'Profile'])
                      {
                        'title': title,
                        'postId': 'a',
                        'width': 10240,
                        'height': 4320,
                      },
                  ],
                  'views': [
                    for (final key in [
                      'oblique',
                      'side',
                      'top',
                      'front',
                      'back',
                      'iso',
                    ])
                      {'angle': key},
                  ],
                },
                'sections': [
                  {
                    'title': '生命与防护',
                    'rows': [
                      {'label': '船体生命', 'value': '389,204 HP'},
                      {'label': '护盾容量', 'value': '211,200 HP'},
                    ],
                  },
                  {
                    'title': '姿态机动',
                    'rows': [
                      {'label': '滚转', 'value': '25 °/s'},
                      {'label': '加力滚转', 'value': '50 °/s'},
                    ],
                  },
                ],
                'shopSections': [
                  {
                    'title': 'UEX',
                    'rows': [
                      {
                        'label': 'Astro Armada - Area 18',
                        'value': '39,690,000 aUEC',
                      },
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
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(
        prism.CardPageRoute(
          builder: (_) => const RecordDetailPage(
            kind: 'terminal',
            id: 'test-id',
            title: 'Perseus',
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('100 m'), findsOneWidget);
      expect(find.text('后视').hitTestable(), findsOneWidget);
      await t.tap(find.text('后视'));
      await t.pumpAndSettle();
      await t.tap(find.text('总览'));
      await t.pumpAndSettle();
      await t.tap(find.text('3D'));
      await t.pumpAndSettle();
      expect(find.text('拖动旋转，双指缩放'), findsOneWidget);
      expect(t.getSize(find.byType(Texture)), const Size(390, 1080));
      final fingerA = await t.startGesture(const Offset(170, 540), pointer: 11);
      final fingerB = await t.startGesture(const Offset(220, 540), pointer: 12);
      await fingerA.moveTo(const Offset(130, 540));
      await fingerB.moveTo(const Offset(260, 540));
      await t.pump();
      await fingerA.moveTo(const Offset(75, 540));
      await fingerB.moveTo(const Offset(315, 540));
      await fingerA.up();
      await fingerB.up();
      await t.pumpAndSettle();
      expect(cameras.last.arguments['zoom'], greaterThan(1));
      expect(cameras.last.arguments['dx'], isNot(0));
      final turn = find.bySemanticsLabel('切换到横屏');
      final preview = t.element(find.byType(Texture));
      await t.tap(turn);
      await t.pump();
      await t.pump(const Duration(milliseconds: 170));
      expect(t.getSize(find.byType(Texture)).width, greaterThan(390));
      await t.pumpAndSettle();
      expect(t.element(find.byType(Texture)), same(preview));
      expect(t.getSize(find.byType(Texture)), const Size(390, 1080));
      expect(
        t.getSize(
          find
              .ancestor(
                of: find.byType(Texture),
                matching: find.byType(RotatedBox),
              )
              .first,
        ),
        const Size(1080, 390),
      );
      expect(cameras.last.arguments['yaw'], closeTo(1.5708, .001));
      expect(cameras.last.arguments['dx'], 0);
      expect(cameras.last.arguments['dy'], 0);
      expect(cameras.last.arguments['aspect'], closeTo(1080 / 390, .001));
      await t.tap(find.bySemanticsLabel('切换到竖屏'));
      await t.pumpAndSettle();
      expect(turn.hitTestable(), findsOneWidget);
      await t.dragFrom(const Offset(170, 400), const Offset(90, 80));
      await t.pumpAndSettle();
      await t.tap(find.text('复位'));
      await t.pumpAndSettle();
      expect(find.text('拖动旋转，双指缩放'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('查看大图'));
      await t.pumpAndSettle();
      // Both expand controls use the same scene and can be rotated.
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(t.widget<Texture>(find.byType(Texture)).textureId, 42);
      await t.tap(find.bySemanticsLabel('切换到横屏'));
      await t.pumpAndSettle();
      final viewer = t.getSize(
        find
            .ancestor(
              of: find.byType(Texture),
              matching: find.byType(RotatedBox),
            )
            .first,
      );
      expect(viewer.width, greaterThan(viewer.height));
      expect(find.bySemanticsLabel('关闭').hitTestable(), findsOneWidget);

      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.text('船体生命')).dy,
        closeTo(t.getTopLeft(find.text('护盾容量')).dy, .2),
      );
      expect(
        find.byWidgetPredicate(
          (w) => w is FractionallySizedBox && w.widthFactor == .5,
        ),
        findsWidgets,
      );
      await t.tap(find.text('获取方式'));
      await t.pumpAndSettle();
      expect(find.text('39,690,000 aUEC'), findsOneWidget);
      expect(find.text('船体生命'), findsNothing);
      await t.tap(find.text('基本数据'));
      await t.pumpAndSettle();
      expect(find.text('改船'), findsOneWidget);
      await t.drag(find.byType(CustomScrollView).last, const Offset(0, -1800));
      await t.pumpAndSettle();
      final first = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Cross Section',
      );
      final second = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Profile',
      );
      expect(t.getSize(first).width, 358);
      expect(t.getSize(second).width, 358);
      expect(t.getTopLeft(second).dy, greaterThan(t.getBottomLeft(first).dy));
      expect(t.takeException(), isNull);
    },
  );
  for (final (width, full) in [
    (320.0, false),
    (390.0, false),
    (320.0, true),
    (390.0, true),
  ]) {
    testWidgets(
      'flight rows stay compact and align boost values at $width dp (full $full)',
      (t) async {
        t.view.physicalSize = Size(width, 1100);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final channel =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        channel.setMockMethodCallHandler(
          refugeApi,
          (call) async => call.method != 'terminal.detail'
              ? <String, dynamic>{}
              : {
                  'title': 'Flight',
                  'category': 'VEHICLES',
                  'charts': {
                    'speed': [258, 550, 1460],
                    'acceleration': [
                      [18.6, 30.6],
                      [4.4, 5.7],
                      if (full) [7.1, 9.2] else null,
                      if (full) [7.1, 9.2] else null,
                      if (full) [6.7, 8.7] else null,
                      if (full) [6.2, 8.4] else null,
                    ],
                    'turn': [
                      [50, 60],
                      [46, 55.2],
                      [175, 210],
                    ],
                  },
                },
        );
        addTearDown(() => channel.setMockMethodCallHandler(refugeApi, null));
        await t.pumpWidget(
          const RefugeShell(
            initial: {'authenticated': true, 'motion': false, 'glass': false},
          ),
        );
        await t.pumpAndSettle();
        final nav = t.state<NavigatorState>(find.byType(Navigator).first);
        nav.push(
          prism.CardPageRoute(
            builder: (_) => const RecordDetailPage(
              kind: 'terminal',
              id: 'flight-id',
              title: 'Ship',
            ),
          ),
        );
        await t.pumpAndSettle();
        final panel = find.byKey(const ValueKey('flight-envelope'));
        expect(panel, findsOneWidget);
        expect(t.getSize(panel).height, lessThan(full ? 360 : 304));
        expect(
          t.getTopLeft(find.text('SCM')).dy,
          closeTo(t.getTopLeft(find.text('NAV')).dy, 1),
        );
        final plot = find.byKey(const ValueKey('flight-thrust-plot'));
        if (full) {
          expect(plot, findsOneWidget);
          expect(plot, paintsExactlyCountTimes(#drawCircle, 12));
          final center = t.getCenter(plot);
          for (final (left, right) in [('前', '上'), ('左', '右'), ('下', '后')]) {
            final a = t.getCenter(find.text(left)),
                b = t.getCenter(find.text(right));
            expect(a.dx, lessThan(center.dx));
            expect(b.dx, greaterThan(center.dx));
            expect(a.dy, closeTo(b.dy, 1.5));
          }
          expect(find.text('7.1'), findsNWidgets(2));
          expect(find.text('9.2'), findsNWidgets(2));
        } else {
          expect(plot, findsNothing);
          expect(
            t.getTopRight(find.text('30.6')).dx,
            closeTo(t.getTopRight(find.text('210.0')).dx, 1),
          );
          expect(
            t.getTopRight(find.text('18.6')).dx,
            closeTo(t.getTopRight(find.text('46.0')).dx, 1),
          );
          expect(
            t.getCenter(find.text('主推')).dy,
            closeTo(t.getCenter(find.text('18.6')).dy, 1.5),
          );
          expect(
            find.descendant(of: panel, matching: find.text('左')),
            findsNothing,
          );
        }
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets('cargo packing rotates and stock fleets start collapsed', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      refugeApi,
      (call) async => call.method != 'terminal.detail'
          ? <String, dynamic>{}
          : {
              'title': 'Ship',
              'category': 'VEHICLES',
              'charts': {
                'capacity': 34,
                'boxes': [
                  [0, 0, 0, 2, 8, 2],
                  [0, 8, 0, 2, 1, 1],
                ],
              },
              'stockShips': [
                {'manufacturer': 'Origin', 'name': '600i'},
                {'manufacturer': 'Origin', 'name': 'M80'},
              ],
            },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
    await t.pumpWidget(
      const RefugeShell(
        initial: {'authenticated': true, 'motion': false, 'glass': false},
      ),
    );
    await t.pumpAndSettle();
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(
      prism.CardPageRoute(
        builder: (_) => const RecordDetailPage(
          kind: 'terminal',
          id: 'test-id',
          title: 'Perseus',
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('34 SCU'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('旋转货舱'));
    await t.pumpAndSettle();
    await t.tap(find.text('32 SCU × 1'));
    await t.pumpAndSettle();
    expect(find.text('1 × 32 SCU'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('放大货舱'));
    await t.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await t.tap(find.bySemanticsLabel('切换到横屏'));
    await t.pump();
    final wide = t.getSize(find.byType(InteractiveViewer));
    expect(wide.width, greaterThan(wide.height));
    await t.pumpAndSettle();
    expect(find.text('1 × 32 SCU').hitTestable(), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('M80'), findsNothing);
    await t.ensureVisible(find.text('Origin'));
    await t.pumpAndSettle();
    await t.tap(find.text('Origin'));
    await t.pumpAndSettle();
    expect(find.text('M80'), findsOneWidget);
    expect(find.text('600i'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
