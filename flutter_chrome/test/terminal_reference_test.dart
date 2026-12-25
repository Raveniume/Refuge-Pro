import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/pages/secondary_pages.dart';
import 'package:refuge_chrome/refuge_shell.dart';

void main() {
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
        return call.method == 'terminal.model'
            ? 42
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
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await t.tap(find.bySemanticsLabel('切换到横屏'));
      await t.pumpAndSettle();
      final viewer = t.getSize(find.byType(InteractiveViewer));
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
