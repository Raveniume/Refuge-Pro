// ignore_for_file: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/pages/secondary_account.dart';
import 'package:refuge_chrome/pages/login_page.dart';
import 'package:refuge_chrome/refuge_shell.dart';

void main() {
  testWidgets('password storage requires an affirmative selection', (t) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final attempts = <bool>[];
    messenger.setMockMethodCallHandler(refugeApi, (call) async {
      if (call.method == 'app.login') {
        attempts.add(call.arguments['remember'] == true);
        return {'step': 'FAILED', 'message': 'fixture'};
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
    await t.pumpWidget(
      const RefugeShell(
        initial: {'authenticated': false, 'glass': false, 'motion': false},
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).first, 'guest@example.invalid');
    await t.enterText(find.byType(EditableText).last, 'fixture');
    await t.tap(find.text('登录'));
    await t.pumpAndSettle();
    await t.tap(find.byType(prism.Switch));
    await t.pumpAndSettle();
    await t.tap(find.text('登录'));
    await t.pumpAndSettle();
    expect(attempts, [false, true]);
  });

  testWidgets(
    'recovery challenge starts at the verification field with no password',
    (t) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final requested = <String>[];
      messenger.setMockMethodCallHandler(refugeApi, (call) async {
        requested.add(call.method);
        return call.method == 'app.verify'
            ? {'step': 'FAILED', 'message': 'retry'}
            : <String, dynamic>{};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      await t.pumpWidget(
        const RefugeShell(
          initial: {'authenticated': true, 'glass': false, 'motion': false},
        ),
      );
      await t.pumpAndSettle();
      t
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            prism.CardPageRoute(
              builder: (_) => LoginPage(
                emailDraft: 'guest@example.invalid',
                onAuthenticated: () {},
                recoveryStep: 'NEED_CODE',
                remember: true,
              ),
            ),
          );
      await t.pumpAndSettle();
      expect(find.text('双重认证'), findsOneWidget);
      expect(find.bySemanticsLabel('密码'), findsNothing);
      await t.enterText(find.byType(EditableText).last, '7L2Gy');
      await t.tap(find.text('验证'));
      await t.pumpAndSettle();
      expect(requested.where((m) => m == 'app.login'), isEmpty);
      expect(requested.where((m) => m == 'app.verify'), hasLength(1));
    },
  );

  testWidgets('gift browsing and cancellation never grant an award', (t) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final grants = <String>[];
    var reads = 0;
    messenger.setMockMethodCallHandler(refugeApi, (call) async {
      if (call.method == 'tools.groups')
        return {
          'groups': [
            {
              'title': 'RSI',
              'items': [
                {'id': 'gift-redeem', 'title': '礼物兑换'},
              ],
            },
          ],
        };
      if (call.method == 'tools.gifts') {
        reads++;
        return {
          'items': [
            {
              'id': 'gift-$reads',
              'title': 'Fixture',
              'calendar': true,
              'claimed': false,
            },
            {'id': '2', 'title': 'Done', 'claimed': true},
          ],
        };
      }
      if (call.method == 'tools.claimGift') {
        grants.add(call.arguments['id']);
        if (grants.length == 1) throw PlatformException(code: 'offline');
        return {'claimed': true, 'message': '已领取'};
      }
      return <String, dynamic>{};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
    await t.pumpWidget(
      const RefugeShell(
        initial: {'authenticated': true, 'glass': false, 'motion': false},
      ),
    );
    await t.pumpAndSettle();
    t
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(prism.CardPageRoute(builder: (_) => const ToolsPage()));
    await t.pumpAndSettle();
    await t.tap(find.text('礼物兑换'));
    await t.pumpAndSettle();
    expect(find.text('领取'), findsOneWidget);
    await t.tap(find.text('领取'));
    await t.pumpAndSettle();
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(grants, isEmpty);
    await t.tap(find.text('领取'));
    await t.pumpAndSettle();
    await t.tap(find.text('领取').last);
    await t.pumpAndSettle();
    expect(grants, ['gift-1']);
    expect(find.text('刷新状态'), findsOneWidget);
    await t.tap(find.text('刷新状态'));
    await t.pumpAndSettle();
    expect(reads, 2);
    expect(grants, ['gift-1']);
    await t.tap(find.text('领取'));
    await t.pumpAndSettle();
    await t.tap(find.text('领取').last);
    await t.pumpAndSettle();
    expect(grants, ['gift-1', 'gift-2']);
    expect(find.text('已领取'), findsNWidgets(2));
    expect(find.text('领取'), findsNothing);
  });
}
