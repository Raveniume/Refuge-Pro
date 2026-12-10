import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:refuge_chrome/strings.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/pages/secondary_components.dart';

void main() {
  testWidgets('detail values reflow within the row and show the final word', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 1400);
    addTearDown(tester.view.reset);
    const destination =
        'Outpost Warehouse / Outpost Storage Shed / Outpost Landing Area / Outpost Depot / Rustville';
    const region = 'New Babbage';
    const data = {
      'sections': [
        {
          'rows': [
            {'label': '目的地', 'value': destination},
            {'label': '地区', 'value': region},
            {'label': 'DPS', 'value': '7'},
          ],
        },
      ],
    };
    for (final scale in [1.0, 2.8]) {
      await tester.pumpWidget(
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
          textScale: scale,
          home: CustomScrollView(slivers: detailSections(data)),
        ),
      );
      await tester.pumpAndSettle();
      final target = find.text(destination);
      final paragraph = tester.renderObject<RenderParagraph>(target);
      final first = paragraph
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 1),
          )
          .single;
      final last = paragraph
          .getBoxesForSelection(
            TextSelection(
              baseOffset: destination.length - 1,
              extentOffset: destination.length,
            ),
          )
          .single;
      expect(last.top, greaterThan(first.top));
      expect(last.bottom, lessThanOrEqualTo(paragraph.size.height + 1));
      expect(
        tester.getTopLeft(target).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('目的地')).dy),
      );
      final regionLabel = tester.getRect(find.text('地区'));
      final regionValue = tester.getRect(find.text(region));
      if (scale == 1) {
        expect(regionValue.left, greaterThan(regionLabel.right));
      } else {
        expect(regionValue.top, greaterThanOrEqualTo(regionLabel.bottom));
      }
      final number = tester.getRect(find.text('7'));
      final label = tester.getRect(find.text('DPS'));
      expect(number.left, greaterThan(label.right));
      expect(number.center.dy, closeTo(label.center.dy, 1));
      expect(number.right, closeTo(360 - 32, 1));
    }
  });
}
