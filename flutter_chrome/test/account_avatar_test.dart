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
    'a presence lookup begun before a selection cannot overwrite it on late delivery',
    (t) async {
      final read = Completer<Map<String, dynamic>>();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(refugeApi, (call) async {
        if (call.method == 'profile.get')
          return {'presence': 'ONLINE', 'presenceRevision': 1};
        if (call.method == 'profile.readPresence') return await read.future;
        return {'presence': 'AWAY', 'presenceRevision': 2, 'synced': true};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      final model = RefugeAccountState();
      addTearDown(model.dispose);
      await model.cachedProfile;
      final earlier = model.refreshPresence();
      await model.setPresence('AWAY');
      read.complete({'presence': 'ONLINE', 'presenceRevision': 2});
      await earlier;
      expect(model.profile['presence'], 'AWAY');
    },
  );

  testWidgets(
    'a slow presence write keeps the newest selection and skips superseded writes',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final firstReply = Completer<void>();
      final writes = <String>[];
      messenger.setMockMethodCallHandler(refugeApi, (call) async {
        if (call.method != 'profile.presence') return <String, dynamic>{};
        writes.add(call.arguments['value'] as String);
        if (writes.length == 1) await firstReply.future;
        return {'synced': true, 'presenceRevision': writes.length};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      final account = RefugeAccountState();
      addTearDown(account.dispose);
      await account.cachedProfile;
      final done = account.setPresence('AWAY');
      unawaited(account.setPresence('ONLINE'));
      unawaited(account.setPresence('INVISIBLE'));
      expect(account.profile['presence'], 'INVISIBLE');
      firstReply.complete();
      await done;
      expect(writes, ['AWAY', 'INVISIBLE']);
      expect(account.profile['presence'], 'INVISIBLE');
    },
  );
  testWidgets(
    'later website changes replace a prior local selection; older replies do not',
    (t) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var remote = {'presence': 'ONLINE', 'presenceRevision': 1};
      messenger.setMockMethodCallHandler(refugeApi, (call) async {
        if (call.method == 'profile.presence') {
          return {'presence': 'AWAY', 'presenceRevision': 2, 'synced': true};
        }
        return remote;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      final state = RefugeAccountState();
      addTearDown(state.dispose);
      await state.cachedProfile;
      await state.refreshPresence();
      await state.setPresence('AWAY');
      await state.refreshPresence();
      expect(state.profile['presence'], 'AWAY');
      remote = {'presence': 'INVISIBLE', 'presenceRevision': 3};
      await state.refreshPresence();
      expect(state.profile['presence'], 'INVISIBLE');
    },
  );

  testWidgets(
    'avatars share the selection and dismiss the status menu silently',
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
        if (call.method == 'profile.readPresence') return {};
        expect(call.method, 'profile.presence');
        writes++;
        return {'presence': 'AWAY', 'synced': false};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      Widget page(int generation) => CupertinoApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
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
      await t.pump();
      // AnimationController can reach the exact endpoint a frame before it
      // reports completed. The card needs its glass the instant the morph ends.
      bool bare() =>
          t.widget<prism.PopupMenuCard>(find.byType(prism.PopupMenuCard)).bare;
      await t.pump(const Duration(milliseconds: 449));
      expect(bare(), isTrue);
      await t.pump(const Duration(milliseconds: 1));
      expect(bare(), isFalse);
      await t.pumpAndSettle();
      expect(bare(), isFalse);
      await t.tap(find.text('离开'));
      await t.pumpAndSettle();
      expect(find.byType(prism.AlertDialog), findsNothing);
      expect(find.text('状态已在本机保存，尚未同步到 RSI。'), findsNothing);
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
