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
  const SessionNoticeHost({super.key, this.recover, required this.child});
  final Future<String> Function()? recover;
  final Widget child;

  @override
  State<SessionNoticeHost> createState() => _SessionNoticeHostState();
}

class _SessionNoticeHostState extends State<SessionNoticeHost> {
  Timer? timer;
  bool expired = false;
  bool visible = false;

  int episode = 0;
  Timer? retry;
  String state = 'manual';

  bool onStatus(SessionReadStatus status) {
    if (expired == status.expired) return true;
    expired = status.expired;
    timer?.cancel();
    retry?.cancel();
    final ticket = ++episode;
    if (expired && widget.recover != null) {
      unawaited(restore(ticket));
    } else {
      if (expired)
        show('manual');
      else
        hide();
    }
    return true;
  }

  Future<void> restore(int ticket, {bool allowRetry = true}) async {
    hide();
    final result = await widget.recover!();
    if (!mounted || ticket != episode) return;
    if (result == 'ready' || result == 'changed') {
      expired = false;
      return;
    }
    show(result);
    if (allowRetry && (result == 'retry' || result == 'wait')) {
      retry = Timer(const Duration(seconds: 65), () {
        if (mounted &&
            ticket == episode &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          unawaited(restore(ticket, allowRetry: false));
        }
      });
    }
  }

  void show(String result) {
    timer?.cancel();
    setState(() {
      visible = true;
      state = result;
    });
    timer = Timer(const Duration(seconds: 6), hide);
  }

  void hide() {
    timer?.cancel();
    if (mounted && visible) setState(() => visible = false);
  }

  @override
  void dispose() {
    retry?.cancel();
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
                        retry?.cancel();
                        if ((state == 'retry' || state == 'wait') &&
                            widget.recover != null) {
                          unawaited(restore(++episode, allowRetry: false));
                        } else {
                          unawaited(
                            RefugePreferences.of(context).reauthenticate(),
                          );
                        }
                      },
                      child: Text(switch (state) {
                        'challenge' =>
                          english ? 'RSI verification required' : '继续完成 RSI 验证',
                        'wait' || 'retry' =>
                          english
                              ? 'Could not reconnect. Retry'
                              : '自动登录暂未完成，轻点重试',
                        _ =>
                          english ? 'Session expired. Sign in' : '登录已失效，请重新登录',
                      }),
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
