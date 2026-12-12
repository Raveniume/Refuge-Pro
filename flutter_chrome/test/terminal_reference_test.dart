import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/pages/secondary_pages.dart';
import 'package:refuge_chrome/refuge_shell.dart';

void main() {
  testWidgets(
    'vehicle characteristics use compact pairs and retain a real shop tab',
    (t) async {
      t.view.physicalSize = const Size(390, 1080);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        refugeApi,
        (call) async => call.method != 'terminal.detail'
            ? <String, dynamic>{}
            : {
                'title': 'Perseus',
                'category': 'VEHICLES',
                'hasShopTab': true,
                'visuals': {
                  'dimensions': [100, 50, 25],
                  'mass': 4037000,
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
      expect(find.text('100 m'), findsOneWidget);
      expect(find.text('后视').hitTestable(), findsOneWidget);
      await t.tap(find.text('后视'));
      await t.pumpAndSettle();
      await t.tap(find.text('总览'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('查看大图'));
      await t.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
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
      await t.tap(find.text('购买地点'));
      await t.pumpAndSettle();
      expect(find.text('39,690,000 aUEC'), findsOneWidget);
      expect(find.text('船体生命'), findsNothing);
      await t.tap(find.text('参数'));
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
}
