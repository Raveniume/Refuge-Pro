// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'refuge_preferences.dart';

/// Sent only after the native reader has confirmed anonymous access with RSI.
class SessionReadStatus extends Notification {
  const SessionReadStatus({required this.expired});
  final bool expired;
}

class SessionNoticeHost extends StatefulWidget {
  const SessionNoticeHost({super.key, required this.child});
  final Widget child;

  @override
  State<SessionNoticeHost> createState() => _SessionNoticeHostState();
}

class _SessionNoticeHostState extends State<SessionNoticeHost> {
  Timer? timer;
  bool expired = false;
  bool visible = false;

  bool onStatus(SessionReadStatus status) {
    if (expired == status.expired) return true;
    expired = status.expired;
    timer?.cancel();
    setState(() => visible = expired);
    if (visible) timer = Timer(const Duration(seconds: 6), hide);
    return true;
  }

  void hide() {
    timer?.cancel();
    if (mounted && visible) setState(() => visible = false);
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final english = Localizations.localeOf(context).languageCode == 'en';
    final colors = prism.Theme.of(context).colorScheme;
    return NotificationListener<SessionReadStatus>(
      onNotification: onStatus,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (visible)
            Positioned(
              top: MediaQuery.paddingOf(context).top + 4,
              left: 16,
              right: 16,
              child: Center(
                child: Semantics(
                  liveRegion: true,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      color: colors.surfaceContainerHigh,
                      boxShadow: const [
                        BoxShadow(blurRadius: 12, color: Color(0x26000000)),
                      ],
                    ),
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 8,
                      ),
                      onPressed: () {
                        hide();
                        RefugePreferences.of(context).reauthenticate();
                      },
                      child: Text(
                        english ? 'Session expired. Sign in' : '登录已失效，请重新登录',
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
