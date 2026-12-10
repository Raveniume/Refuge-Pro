import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:refuge_chrome/strings.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/pages/hangar_page.dart';
import 'package:refuge_chrome/pages/store_page.dart';

void main() {
  const title = '单船 – Constellation Mk V Centaurus plus Magnitude Paint';
  const gift = '赠送', date = '2026-10-27';
  final pledge = {
    'id': 101,
    'name': title,
    'original': title,
    'price': r'$5',
    'date': '2026年10月27日',
    'status': 'Attributed',
    'type': '舰船',
    'gift': true,
    'reclaim': true,
  };
  final product = {
    'id': '101',
    'name': title,
    'title': title,
    'price': 27500,
    'category': '舰船',
    'metadata': 'RSI',
    'warbond': false,
  };
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          refugeApi,
          (call) async => switch (call.method) {
            'hangar.list' => {
              'account': 'fixture',
              'groups': [
                {
                  'quantity': 1,
                  'members': [pledge],
                },
              ],
            },
            'store.products' => {
              'products': [product],
              'categories': ['舰船', '涂装'],
            },
            'store.discountCount' => {'count': 0},
            _ => <String, dynamic>{},
          },
        );
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, null),
  );
  for (final width in [320.0, 393.0]) {
    for (final scale in [1.0, 1.65]) {
      testWidgets('catalog rows fit ${width.toInt()} dp at ${scale}x', (
        t,
      ) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width, 1100);
        addTearDown(t.view.reset);
        Future<void> show(Widget page) async {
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
              textScale: scale,
              home: page,
            ),
          );
          await t.pumpAndSettle();
        }

        void fullyDrawn(String text) {
          final paragraph = t.renderObject<RenderParagraph>(
            find.text(text).first,
          );
          final boxes = paragraph.getBoxesForSelection(
            TextSelection(
              baseOffset: text.length - 1,
              extentOffset: text.length,
            ),
          );
          expect(
            boxes,
            isNotEmpty,
            reason: 'Last glyph missing: $text / $width @ $scale',
          );
          expect(
            boxes.last.bottom,
            lessThanOrEqualTo(paragraph.size.height + 1),
          );
        }

        await show(const HangarPage());
        fullyDrawn(title);
        fullyDrawn(date);
        final headline = t.getRect(find.text(title)),
            when = t.getRect(find.text(date));
        final image = t.getRect(
          find
              .descendant(
                of: find.byKey(const ValueKey('pledge/101')),
                matching: find.byType(ClipRSuperellipse),
              )
              .first,
        );
        expect(image.width, 88);
        expect(image.left, 36);
        expect(headline.left - image.right, 12);
        expect(headline.top, image.top);
        expect(when.top, greaterThanOrEqualTo(headline.bottom));
        if (width == 393 && scale == 1) {
          final price = t.getRect(find.text(r'$5'));
          expect(price.width, 44);
          expect(price.left, headline.left);
          expect(when.left - price.right, closeTo(8, 0.1));
          expect(when.center.dy, closeTo(price.center.dy, 0.5));
          // Long untruncated titles can extend the row below the thumbnail.
          final referenceY = image.bottom - 18;
          expect(
            price.center.dy,
            closeTo(referenceY.clamp(headline.bottom + 26, double.infinity), 2),
          );
        }
        final giftBox = t.getRect(find.bySemanticsLabel(gift).last);
        final reclaimBox = t.getRect(find.bySemanticsLabel('回收').last);
        expect(giftBox.overlaps(reclaimBox), isFalse);
        expect(giftBox.width, greaterThanOrEqualTo(44));
        expect(giftBox.height, greaterThanOrEqualTo(44));
        expect(reclaimBox.right, lessThan(width - 24));
        expect(t.takeException(), isNull);
        await show(const StorePage());
        fullyDrawn(title);
        final storeTitle = t.getRect(find.text(title)),
            maker = t.getRect(find.text('RSI'));
        final storeImage = t.getRect(
          find
              .descendant(
                of: find.byKey(const ValueKey('101')),
                matching: find.byType(ClipRSuperellipse),
              )
              .first,
        );
        expect(storeImage.width, 92);
        expect(storeImage.left, 34);
        expect(storeTitle.left - storeImage.right, 16);
        expect(storeTitle.top, storeImage.top);
        expect(maker.top - storeTitle.bottom, 4);
        expect(
          t.getRect(find.text(r'$275')).top,
          greaterThanOrEqualTo(maker.bottom),
        );
        expect(t.takeException(), isNull);
      });
    }
  }
}
