import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

void main() {
  testWidgets(
    'a vertical viewport fades only when content is hidden above the header',
    (t) async {
      const viewport = Key('feed');
      await t.pumpWidget(
        prism.PrismApp(
          home: Column(
            children: [
              const SizedBox(height: 50, child: Text('机库日志')),
              Expanded(
                child: ListView.builder(
                  key: viewport,
                  physics: const BouncingScrollPhysics(),
                  itemCount: 100,
                  itemExtent: 60,
                  itemBuilder: (_, i) => Text('事件 $i'),
                ),
              ),
            ],
          ),
        ),
      );
      await t.pumpAndSettle();
      final fade = find.descendant(
        of: find.byKey(viewport),
        matching: find.byWidgetPredicate((w) {
          if (w is! DecoratedBox || w.decoration is! BoxDecoration)
            return false;
          final g = (w.decoration as BoxDecoration).gradient;
          return g is LinearGradient &&
              g.begin == Alignment.topCenter &&
              g.end == Alignment.bottomCenter &&
              g.colors.first.a > .95 &&
              g.colors.last.a == 0;
        }),
      );
      expect(fade, findsNothing);
      final gesture = await t.startGesture(t.getCenter(find.byKey(viewport)));
      await gesture.moveBy(const Offset(0, 25));
      await gesture.moveBy(const Offset(0, 85));
      await t.pump();
      final position = t
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byKey(viewport),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      expect(position.pixels, lessThan(position.minScrollExtent));
      expect(fade, findsNothing);
      await gesture.up();
      await t.pumpAndSettle();
      expect(fade, findsNothing);
      await t.drag(find.byKey(viewport), const Offset(0, -230));
      await t.pumpAndSettle();
      expect(fade, findsOneWidget);
      expect(t.getTopLeft(fade).dy, t.getBottomLeft(find.text('机库日志')).dy);
      position.jumpTo(position.minScrollExtent);
      await t.pumpAndSettle();
      expect(fade, findsNothing);
    },
  );
}
