import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_chrome/root_tab_actions.dart';

void main() {
  testWidgets(
    'hourly revalidation runs only while visible and catches up once on resume',
    (t) async {
      var now = DateTime(2026, 12, 1, 9, 59, 59);
      var count = 0;
      Widget view(bool visible) => TickerMode(
        enabled: visible,
        child: VisiblePageRefresh(
          clock: () => now,
          onRefresh: () async {
            count++;
          },
          child: const SizedBox(),
        ),
      );
      await t.pumpWidget(view(true));
      now = now.add(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(count, 1);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = now.add(const Duration(hours: 3, minutes: 7));
      await t.pump(const Duration(hours: 3, minutes: 7));
      expect(count, 1);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(count, 2);
      await t.pumpWidget(view(false));
      now = now.add(const Duration(hours: 1));
      await t.pump(const Duration(hours: 1));
      expect(count, 2);
      await t.pumpWidget(view(true));
      expect(count, 3);
      await t.pumpWidget(const SizedBox());
    },
  );
}
