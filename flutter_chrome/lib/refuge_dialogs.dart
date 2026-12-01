// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

Future<bool> refugeConfirm(
  BuildContext c,
  String title,
  String message,
  String action, {
  bool destructive = false,
}) async =>
    await prism.showFloatingDialog<bool>(
      context: c,
      child: Builder(
        builder: (d) => prism.AlertDialog(
          title: title,
          destructive: destructive,
          child: Text(message),
          actions: [
            prism.TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('取消'),
            ),
            prism.TextButton(
              onPressed: () => Navigator.pop(d, true),
              child: Text(action),
            ),
          ],
        ),
      ),
    ) ??
    false;

Future<void> refugeNotice(BuildContext c, String title, String message) =>
    prism.showFloatingDialog<void>(
      context: c,
      child: Builder(
        builder: (d) => prism.AlertDialog(
          title: title,
          child: Text(message),
          actions: [
            prism.TextButton(
              onPressed: () => Navigator.pop(d),
              child: const Text('完成'),
            ),
          ],
        ),
      ),
    );

class RefugeActionList extends StatelessWidget {
  const RefugeActionList({
    super.key,
    required this.title,
    required this.actions,
    required this.cancelButton,
  });
  final Widget title, cancelButton;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      children: [
        Center(child: title),
        const SizedBox(height: 8),
        ...actions,
        const SizedBox(height: 8),
        cancelButton,
      ],
    ),
  );
}

class RefugeSheetAction extends StatelessWidget {
  const RefugeSheetAction({
    super.key,
    required this.onPressed,
    required this.child,
    this.isDefaultAction = false,
  });
  final VoidCallback onPressed;
  final Widget child;
  final bool isDefaultAction;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: isDefaultAction,
    child: CupertinoButton(
      minimumSize: const Size.fromHeight(48),
      onPressed: onPressed,
      child: DefaultTextStyle.merge(
        style: TextStyle(
          fontWeight: isDefaultAction ? FontWeight.w700 : FontWeight.w600,
        ),
        child: child,
      ),
    ),
  );
}
