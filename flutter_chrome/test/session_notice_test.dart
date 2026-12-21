// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/refuge_preferences.dart';
import 'package:refuge_chrome/session_notice.dart';

void main() {
  testWidgets(
    'confirmed expiry tries silent recovery once before offering a challenge',
    (t) async {
      final source = GlobalKey();
      var attempts = 0, forms = 0;
      await t.pumpWidget(
        CupertinoApp(
          home: prism.Theme(
            data: prism.ThemeData(brightness: Brightness.dark),
            child: RefugePreferences(
              values: const {},
              change: (_, _) async {},
              logout: () async {},
              reauthenticate: () async {
                forms++;
              },
              child: SessionNoticeHost(
                recover: () async {
                  attempts++;
                  return attempts == 1 ? 'ready' : 'challenge';
                },
                child: SizedBox(key: source),
              ),
            ),
          ),
        ),
      );
      void report(bool expired) =>
          SessionReadStatus(expired: expired).dispatch(source.currentContext);
      report(true);
      report(true);
      await t.pump();
      await t.pump();
      expect(attempts, 1);
      expect(forms, 0);
      expect(find.text('Session expired. Sign in'), findsNothing);
      report(false);
      report(true);
      await t.pump();
      await t.pump();
      expect(attempts, 2);
      await t.tap(find.text('RSI verification required'));
      await t.pump();
      expect(forms, 1);
      report(false);
    },
  );
  testWidgets(
    'confirmed expiry gives one temporary sign-in action per episode',
    (tester) async {
      var opens = 0;
      final source = GlobalKey();
      await tester.pumpWidget(
        CupertinoApp(
          home: prism.Theme(
            data: prism.ThemeData(brightness: Brightness.light),
            child: RefugePreferences(
              values: const {},
              change: (_, _) async {},
              logout: () async {},
              reauthenticate: () async {
                opens++;
              },
              child: SessionNoticeHost(child: SizedBox(key: source)),
            ),
          ),
        ),
      );
      void report(bool expired) =>
          SessionReadStatus(expired: expired).dispatch(source.currentContext);
      final hint = find.text('Session expired. Sign in');
      report(true);
      await tester.pump();
      expect(hint, findsOneWidget);
      await tester.pump(const Duration(seconds: 7));
      expect(hint, findsNothing);
      report(true);
      await tester.pump();
      expect(hint, findsNothing);
      report(false);
      report(true);
      await tester.pump();
      await tester.tap(hint);
      await tester.pump();
      expect(opens, 1);
      expect(hint, findsNothing);
    },
  );
}
