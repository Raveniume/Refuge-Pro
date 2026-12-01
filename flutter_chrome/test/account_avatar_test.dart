import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/account_avatar.dart';
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/strings.dart';

void main() {
  testWidgets(
    'avatars share one snapshot and report a local-only presence change',
    (t) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final cache = Completer<Map<String, dynamic>>();
      var reads = 0, writes = 0;
      messenger.setMockMethodCallHandler(refugeApi, (call) async {
        if (call.method == 'profile.get') {
          expect(call.arguments, {'cacheOnly': true});
          reads++;
          return reads == 1
              ? await cache.future
              : {'handle': 'second', 'presence': 'ONLINE'};
        }
        expect(call.method, 'profile.presence');
        writes++;
        return {'presence': 'AWAY', 'synced': false};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      Widget page(int generation) => CupertinoApp(
        localizationsDelegates: const [
          RefugeStringsDelegate(),
          // ignore: deprecated_member_use
          GlobalMaterialLocalizations.delegate,
          // ignore: deprecated_member_use
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        builder: (c, child) => prism.ViewScope(
          size: MediaQuery.sizeOf(c),
          isMobile: true,
          child: child!,
        ),
        home: prism.Theme(
          data: prism.ThemeData(brightness: Brightness.light),
          child: RefugeAccountScope(
            key: ValueKey(generation),
            child: const Row(
              children: [RefugeAccountAvatar(), RefugeAccountAvatar()],
            ),
          ),
        ),
      );
      Finder statuses(String value) => find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.label == '在线状态' &&
            w.properties.value == value,
      );

      await t.pumpWidget(page(1));
      await t.pump();
      expect(reads, 1);
      await t.tap(find.byType(CupertinoButton).first);
      await t.pumpAndSettle();
      await t.tap(find.text('离开'));
      await t.pumpAndSettle();
      expect(find.text('状态已在本机保存，尚未同步到 RSI。'), findsOneWidget);
      await t.tap(find.text('完成'));
      await t.pumpAndSettle();
      expect(writes, 1);
      expect(statuses('离开'), findsNWidgets(2));
      cache.complete({'handle': 'first', 'presence': 'ONLINE'});
      await t.pumpAndSettle();
      expect(statuses('离开'), findsNWidgets(2));
      expect(reads, 1);

      await t.pumpWidget(page(2));
      await t.pumpAndSettle();
      expect(reads, 2);
      expect(statuses('在线'), findsNWidgets(2));
      expect(statuses('离开'), findsNothing);
    },
  );
}
