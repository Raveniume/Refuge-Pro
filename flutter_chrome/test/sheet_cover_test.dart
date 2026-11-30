import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/refuge_shell.dart';

void main() {
  Future<void> start(WidgetTester t, {required bool motion}) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      refugeApi,
      (_) async => <String, dynamic>{},
    );
    addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
    t.view.physicalSize = const Size(420, 860);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      RefugeShell(
        initial: {'authenticated': true, 'motion': motion, 'glass': false},
      ),
    );
    await t.pumpAndSettle();
  }

  double cover(WidgetTester t) {
    // Read the actual scaled, translated and rounded root behind the modal.
    final root = t.widget<Transform>(
      find.byWidgetPredicate(
        (w) =>
            w is Transform &&
            w.alignment == Alignment.topCenter &&
            w.child is Transform &&
            (w.child as Transform).child is ClipRSuperellipse,
        skipOffstage: false,
      ),
    );
    final translate = root.child! as Transform;
    final scale = root.transform.entry(0, 0);
    final progress = (1 - scale) / (1 - prism.stackedSheetScale);
    expect(root.transform.entry(1, 1), closeTo(scale, .000001));
    expect(translate.transform.entry(1, 3), closeTo(10 * progress, .00001));
    expect(
      (translate.child! as ClipRSuperellipse).borderRadius
          .resolve(TextDirection.ltr)
          .topLeft
          .x,
      closeTo(30 * progress, .00001),
    );
    expect(progress, inInclusiveRange(-.00001, 1.00001));
    return progress;
  }

  Future<List<double>> sample(WidgetTester t, int count) async {
    final values = [cover(t)];
    for (var i = 0; i < count; i++) {
      await t.pump(const Duration(milliseconds: 16));
      values.add(cover(t));
    }
    return values;
  }

  void continuous(List<double> values, {required bool forward}) {
    for (var i = 1; i < values.length; i++) {
      final delta = (values[i] - values[i - 1]) * (forward ? 1 : -1);
      expect(
        delta,
        inInclusiveRange(-.00001, .23),
        reason: 'visible frames $values',
      );
    }
    expect(values.where((v) => v > .05 && v < .95).length, greaterThan(3));
  }

  final sort = find.text('排序：最新');
  final sheet = find.text('机库排序');
  testWidgets(
    'the real Hangar sheet and covered root track entry, drag reversal, recovery and dismissal',
    (t) async {
      await start(t, motion: true);
      expect(cover(t), closeTo(0, .00001));
      await t.tap(sort);
      await t.pump();
      final entry = await sample(t, 38);
      continuous(entry, forward: true);
      expect(entry.last, closeTo(1, .001));
      final restingTop = t.getTopLeft(sheet).dy;

      final finger = await t.startGesture(t.getCenter(sheet));
      await finger.moveBy(const Offset(0, 22));
      await t.pump(const Duration(milliseconds: 16));
      final down = [cover(t)];
      for (var i = 0; i < 18; i++) {
        await finger.moveBy(const Offset(0, 12));
        await t.pump(const Duration(milliseconds: 16));
        down.add(cover(t));
      }
      continuous(down, forward: false);
      expect(down.last, inInclusiveRange(.35, .65));
      final draggedTop = t.getTopLeft(sheet).dy;
      expect(draggedTop, greaterThan(restingTop + 150));

      final reverse = [cover(t)];
      for (var i = 0; i < 11; i++) {
        await finger.moveBy(const Offset(0, -12));
        await t.pump(const Duration(milliseconds: 16));
        reverse.add(cover(t));
      }
      continuous(reverse, forward: true);
      expect(t.getTopLeft(sheet).dy, lessThan(draggedTop - 90));
      await t.pump(const Duration(milliseconds: 160));
      await finger.up();
      final recovery = await sample(t, 38);
      continuous(recovery, forward: true);
      expect(recovery.last, closeTo(1, .001));
      expect(t.getTopLeft(sheet).dy, closeTo(restingTop, 1));

      await t.tap(find.text('最新入库'));
      await t.pump();
      final exit = await sample(t, 42);
      continuous(exit, forward: false);
      expect(exit.last, closeTo(0, .00001));
      expect(sheet, findsNothing);
    },
  );

  testWidgets(
    'reduced motion presents the real sheet immediately and leaves the root in place',
    (t) async {
      await start(t, motion: false);
      await t.tap(sort);
      await t.pump();
      await t.pump();
      final firstTop = t.getTopLeft(sheet).dy;
      expect(firstTop, inInclusiveRange(0, 850));
      expect(await sample(t, 8), everyElement(closeTo(0, .00001)));
      expect(t.getTopLeft(sheet).dy, closeTo(firstTop, .1));
      await t.tap(find.text('最新入库'));
      await t.pump();
      await t.pump();
      expect(sheet, findsNothing);
      expect(cover(t), closeTo(0, .00001));
    },
  );
}
