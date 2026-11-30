// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/refuge_shell.dart';

Future<void> _enterChallenge(
  WidgetTester tester, {
  bool motion = true,
  required Future<dynamic> Function(MethodCall) handle,
}) async {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(refugeApi, handle);
  addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
  await tester.pumpWidget(
    RefugeShell(
      initial: {'authenticated': false, 'glass': false, 'motion': motion},
    ),
  );
  await tester.pumpAndSettle();
  final editors = find.byType(EditableText);
  await tester.enterText(editors.first, 'fixture@example.invalid');
  await tester.enterText(editors.last, 'local-fixture');
  await tester.tap(find.text('登录'));
  await tester.pump();
}

void main() {
  testWidgets(
    'pending login keeps the fields and tinted submit button readable',
    (tester) async {
      final result = Completer<Map>();
      await _enterChallenge(
        tester,
        handle: (call) async =>
            call.method == 'app.login' ? await result.future : true,
      );
      for (final field in tester.widgetList<CupertinoTextField>(
        find.byType(CupertinoTextField),
      )) {
        expect(field.readOnly, isTrue);
        expect(field.enabled, isNot(false));
      }
      final spinner = find.byType(CupertinoActivityIndicator);
      final button = find
          .ancestor(of: spinner, matching: find.byType(CupertinoButton))
          .first;
      final theme = CupertinoTheme.of(tester.element(button));
      expect(
        tester.widget<CupertinoButton>(button).disabledColor,
        theme.primaryColor.withValues(alpha: .72),
      );
      expect(
        tester.widget<CupertinoActivityIndicator>(spinner).color,
        CupertinoColors.white,
      );
      result.complete({'step': 'FAILED', 'message': '请重试'});
      await tester.pumpAndSettle();
      expect(find.text('请重试'), findsOneWidget);
    },
  );

  testWidgets(
    'full-screen sign-in submits the visible mixed-case code and keeps the account input accessible',
    (tester) async {
      Map? verification;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(refugeApi, (MethodCall call) async {
        switch (call.method) {
          case 'app.login':
            expect(call.arguments['email'], 'pilot@example.org');
            expect(call.arguments['password'], 'fixture-password');
            return {'step': 'NEED_CODE'};
          case 'app.verify':
            verification = call.arguments as Map;
            return {'step': 'FAILED', 'message': '验证码无效'};
          default:
            return true;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(refugeApi, null));
      await tester.pumpWidget(
        const RefugeShell(initial: {'authenticated': false, 'glass': false}),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('邮箱'), findsOneWidget);
      expect(find.bySemanticsLabel('密码'), findsOneWidget);
      final fields = find.byType(EditableText);
      await tester.enterText(fields.first, 'pilot@example.org');
      await tester.enterText(fields.last, 'fixture-password');
      await tester.tap(find.text('登录'));
      await tester.pumpAndSettle();
      expect(find.text('双重认证'), findsOneWidget);
      await tester.enterText(fields, 'aB30Xq');
      expect(tester.widget<EditableText>(fields).obscureText, isFalse);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(verification, {'code': 'aB30Xq'});
      expect(find.text('验证码无效'), findsOneWidget);
    },
  );

  testWidgets(
    'the system paste menu and Backspace edit the code sent on retry',
    (tester) async {
      final codes = <String>[];
      await _enterChallenge(
        tester,
        handle: (call) async {
          if (call.method == 'app.login') return {'step': 'NEED_CODE'};
          if (call.method == 'app.verify') {
            codes.add(call.arguments['code'] as String);
            return {
              'step': 'FAILED',
              'message': codes.length == 1 ? '验证码已过期' : '请核对备用码',
            };
          }
          return true;
        },
      );
      await tester.pumpAndSettle();
      final input = find.byType(EditableText);
      await tester.enterText(input, '019283');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('验证码已过期'), findsOneWidget);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => switch (call.method) {
          'Clipboard.getData' => {'text': 'AbX-90Dy-7Z!'},
          'Clipboard.hasStrings' => {'value': true},
          _ => null,
        },
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.tap(input);
      final editor = tester.state<EditableTextState>(input);
      editor.selectAll(SelectionChangedCause.longPress);
      editor.showToolbar();
      await tester.pumpAndSettle();
      await tester.tap(find.text('粘贴'));
      await tester.pump();
      expect(editor.widget.controller.text, 'AbX-90Dy-7Z!');
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(editor.widget.controller.text, 'AbX-90Dy-7Z');
      await tester.tap(find.text('验证'));
      await tester.pumpAndSettle();
      expect(codes, ['019283', 'AbX-90Dy-7Z']);
      expect(find.text('请核对备用码'), findsOneWidget);
    },
  );

  testWidgets(
    'reduced motion swaps the credential and verification fields without a timed transition',
    (tester) async {
      await _enterChallenge(
        tester,
        motion: false,
        handle: (call) async =>
            call.method == 'app.login' ? {'step': 'NEED_CODE'} : true,
      );
      await tester.pump();
      final editor = find.byType(EditableText);
      expect(editor, findsOneWidget);
      expect(find.bySemanticsLabel('RSI 二步验证码'), findsOneWidget);
      expect(find.bySemanticsLabel('密码'), findsNothing);
      expect(MediaQuery.disableAnimationsOf(tester.element(editor)), isTrue);
      final transition = find
          .ancestor(of: editor, matching: find.byType(AnimatedSwitcher))
          .first;
      expect(
        tester.widget<AnimatedSwitcher>(transition).duration,
        Duration.zero,
      );
      await tester.tap(find.text('返回登录'));
      await tester.pump();
      await tester.pump();
      expect(find.bySemanticsLabel('邮箱'), findsOneWidget);
      expect(find.bySemanticsLabel('RSI 二步验证码'), findsNothing);
    },
  );
}
