import 'dart:async';
import 'package:flutter/widgets.dart';

/// Each tab owns its scroll position and refresh callback for a repeated tap.
class RootTabController {
  ScrollPosition? position;
  Future<void> Function()? refresh;
  Future<void> Function()? onReturn;
  Future<void>? _refreshing;

  void revisit() => unawaited((onReturn ?? refresh)?.call());

  void reselect({required bool reduceMotion}) {
    final scroll = position;
    if (scroll != null &&
        scroll.hasContentDimensions &&
        scroll.pixels > scroll.minScrollExtent + 1) {
      if (reduceMotion) {
        scroll.jumpTo(scroll.minScrollExtent);
      } else {
        unawaited(
          scroll.animateTo(
            scroll.minScrollExtent,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    } else if (_refreshing == null && refresh != null) {
      _refreshing = refresh!().whenComplete(() => _refreshing = null);
    }
  }
}

class RootTabScope extends InheritedWidget {
  const RootTabScope({
    super.key,
    required this.controller,
    required super.child,
  });
  final RootTabController controller;
  @override
  bool updateShouldNotify(RootTabScope old) => old.controller != controller;
}

class RootTabActions extends StatefulWidget {
  const RootTabActions({
    super.key,
    required this.onRefresh,
    this.onReturn,
    required this.child,
  });
  final Future<void> Function() onRefresh;
  // A switch back to this tab, distinct from reselecting it or pulling down.
  final Future<void> Function()? onReturn;
  final Widget child;
  @override
  State<RootTabActions> createState() => _RootTabActionsState();
}

class _RootTabActionsState extends State<RootTabActions> {
  RootTabController? _owner;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _owner = context
        .dependOnInheritedWidgetOfExactType<RootTabScope>()
        ?.controller;
    _bind();
  }

  void _bind() {
    _owner?.refresh = widget.onRefresh;
    _owner?.onReturn = widget.onReturn;
  }

  @override
  void didUpdateWidget(RootTabActions old) {
    super.didUpdateWidget(old);
    _bind();
  }

  @override
  void dispose() {
    if (_owner?.refresh == widget.onRefresh) {
      _owner?.refresh = null;
      _owner?.onReturn = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      VisiblePageRefresh(onRefresh: widget.onRefresh, child: widget.child);
}

/// Revalidates visible data at the next wall-clock hour. An inactive route,
/// hidden tab or suspended app owns no timer. First entry loads in its owner.
class VisiblePageRefresh extends StatefulWidget {
  const VisiblePageRefresh({
    super.key,
    this.clock = DateTime.now,
    required this.onRefresh,
    required this.child,
  });
  final Future<void> Function() onRefresh;
  final DateTime Function() clock;
  final Widget child;
  @override
  State<VisiblePageRefresh> createState() => _VisiblePageRefreshState();
}

class _VisiblePageRefreshState extends State<VisiblePageRefresh>
    with WidgetsBindingObserver {
  Timer? timer;
  bool visible = false, running = false, queued = false;
  bool foreground = true;
  static int localHour(DateTime now) => now
      .subtract(
        Duration(
          minutes: now.minute,
          seconds: now.second,
          milliseconds: now.millisecond,
          microseconds: now.microsecond,
        ),
      )
      .millisecondsSinceEpoch;
  late int lastHour = localHour(widget.clock());
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    foreground = state == null || state == AppLifecycleState.resumed;
  }

  bool get active => visible && foreground;
  void schedule() {
    timer?.cancel();
    if (!active) return;
    final now = widget.clock();
    final hour = localHour(now);
    if (lastHour != hour) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && active) unawaited(refresh());
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    lastHour = hour;
    final next = now.add(
      Duration(
        hours: 1,
        minutes: -now.minute,
        seconds: -now.second,
        milliseconds: -now.millisecond,
        microseconds: -now.microsecond,
      ),
    );
    timer = Timer(next.difference(now), schedule);
  }

  Future<void> refresh() async {
    if (running) {
      queued = true;
      return;
    }
    running = true;
    try {
      do {
        queued = false;
        await widget.onRefresh();
      } while (queued && mounted && active);
    } finally {
      running = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next =
        (ModalRoute.isCurrentOf(context) ?? true) &&
        TickerMode.valuesOf(context).enabled;
    if (next == visible) return;
    visible = next;
    schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    schedule();
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
