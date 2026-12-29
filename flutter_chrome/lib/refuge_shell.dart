import 'session_notice.dart';
// The Android module uses the Cupertino widgets shipped by the pinned SDK.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'dart:async';
import 'dart:ui' show FrameTiming, FramePhase;
import 'package:flutter/foundation.dart' as host show TargetPlatform;
import 'package:flutter/scheduler.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'refuge_glyphs.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'app_api.dart';
import 'app_update.dart';
import 'account_avatar.dart';
import 'pages/hangar_page.dart';
import 'pages/login_page.dart';
import 'pages/secondary_components.dart' show notice;
import 'pages/secondary_pages.dart';
import 'pages/store_page.dart';
import 'pages/store_controller.dart' show StoreController;
import 'refuge_preferences.dart';
import 'root_tab_actions.dart';
import 'strings.dart';
import 'interface_language.dart';
import 'local_typefaces.dart';

const refugeDestinations = [
  prism.NavigationDockDestination(
    label: '机库',
    glyph: RefugeGlyphs.home,
    iconSize: 17,
    selectedIconSize: 19.5,
    fillWhenSelected: false,
  ),
  prism.NavigationDockDestination(
    label: '商店',
    glyph: RefugeGlyphs.bag,
    iconSize: 16.5,
    selectedIconSize: 19,
    fillWhenSelected: false,
  ),
  prism.NavigationDockDestination(
    label: '终端',
    glyph: RefugeGlyphs.terminal,
    iconSize: 13.5,
    selectedIconSize: 16.5,
    fillWhenSelected: false,
  ),
  prism.NavigationDockDestination(
    label: '我的',
    glyph: RefugeGlyphs.person,
    iconSize: 18.5,
    selectedIconSize: 21.5,
    fillWhenSelected: false,
  ),
];

class RefugeShell extends StatefulWidget {
  const RefugeShell({super.key, required this.initial});
  final Map<String, dynamic> initial;
  @override
  State<RefugeShell> createState() => _RefugeShellState();
}

class _RefugeShellState extends State<RefugeShell> {
  final navigator = GlobalKey<NavigatorState>();
  final updates = AppUpdateChecker();
  int accountGeneration = 0;
  int dictionaryVersion = 0;
  late bool authenticated = widget.initial['authenticated'] == true;
  late Map<String, bool> prefs = {
    for (final key in [
      'dark',
      'glass',
      'doubleGlass',
      'motion',
      'translation',
      'english',
      'followSystem',
      'pureBlack',
    ])
      key:
          widget.initial[key] as bool? ??
          (key != 'dark' &&
              key != 'doubleGlass' &&
              key != 'english' &&
              key != 'followSystem'),
  };
  static prism.ThemeData theme(
    bool dark,
    RefugeAccent accent, {
    bool pureBlack = true,
  }) {
    final brightness = dark ? Brightness.dark : Brightness.light;
    // Keep the established Refuge palette on both the Flutter and Cupertino surfaces.
    final page = Color(
      dark ? (pureBlack ? 0xff000000 : 0xff141416) : 0xffeceef3,
    );
    final group = Color(dark ? 0xff1c1c1e : 0xfffafbfd);
    final text = Color(dark ? 0xfff5f5f7 : 0xff1c1c1e);
    final secondary = Color(dark ? 0xffb8b8be : 0xff636366);
    return prism.ThemeData(
      platform: host.TargetPlatform.iOS,
      fontFamily: refugeFontFamily,
      brightness: brightness,
      scaffoldBackgroundColor: page,
      colorScheme: prism
          .seededColorScheme(
            seedColor: Color(accent.light),
            brightness: brightness,
          )
          .copyWith(
            primary: Color(dark ? accent.dark : accent.light),
            surface: group,
            surfaceDim: page,
            surfaceBright: group,
            surfaceContainerLowest: page,
            surfaceContainerLow: group,
            surfaceContainer: group,
            surfaceContainerHigh: Color(dark ? 0xff2c2c2e : 0xfff4f5f9),
            onSurface: text,
            onSurfaceVariant: secondary,
            outline: Color(dark ? 0x29ffffff : 0x243c3c43),
            outlineVariant: Color(dark ? 0x1fffffff : 0x293c3c43),
          ),
    );
  }

  late RefugeAccent accent =
      RefugeAccent.parse(widget.initial['accent'] as String?) ??
      RefugeAccent.blue;
  late List<String> customColors =
      (widget.initial['customColors'] as List? ?? const [])
          .whereType<String>()
          .where((s) => s.startsWith('#') && RefugeAccent.parse(s) != null)
          .toSet()
          .toList();
  late var light = theme(false, accent),
      dark = theme(true, accent, pureBlack: prefs['pureBlack']!);
  Future<void> colorWrite = Future.value();
  late RefugeAccent persistedAccent;
  late List<String> persistedPalette;
  int paletteRevision = 0;
  Future<void> applyPalette(RefugeAccent next, List<String> palette) {
    final revision = ++paletteRevision;
    setState(() {
      accent = next;
      customColors = palette;
      light = theme(false, next);
      dark = theme(true, next, pureBlack: prefs['pureBlack']!);
    });
    final write = colorWrite.then((_) async {
      try {
        await appCall('app.settings', {
          'accent': next.name,
          'customColors': palette,
        });
        persistedAccent = next;
        persistedPalette = palette;
      } catch (_) {
        if (mounted && revision == paletteRevision) {
          setState(() {
            accent = persistedAccent;
            customColors = persistedPalette;
            light = theme(false, accent);
            dark = theme(true, accent, pureBlack: prefs['pureBlack']!);
          });
        }
        rethrow;
      }
    });
    colorWrite = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write.then<void>((_) {});
  }

  Future<void> setAccent(RefugeAccent next) => applyPalette(next, customColors);
  Future<void> editColor(String? previous, String? next) {
    final palette = [...customColors];
    if (previous != null) palette.remove(previous);
    if (next != null && !palette.contains(next)) palette.add(next);
    final selected = next == null
        ? (accent.name == previous ? RefugeAccent.blue : accent)
        : RefugeAccent.parse(next)!;
    return applyPalette(selected, palette);
  }

  @override
  void initState() {
    super.initState();
    persistedAccent = accent;
    persistedPalette = customColors;
    refugeApi.setMethodCallHandler((call) async {
      if ((call.method, call.arguments) case (
        'hangar.reclaimProgress',
        [final int id, final int step],
      )) {
        reclaimProgress.value = (id: id, step: step);
      }
      if (call.method == 'store.publicCatalog' && call.arguments is String) {
        StoreController.restrictToPublic(call.arguments as String);
      }
      if (mounted &&
          call.method == 'dictionary.updated' &&
          call.arguments is int) {
        setState(() => dictionaryVersion = call.arguments as int);
      }
    });
    if (widget.initial['benchmark'] == true)
      SchedulerBinding.instance.addTimingsCallback(_record);
  }

  void _record(List<FrameTiming> frames) {
    for (var start = 0; start < frames.length; start += 32) {
      final batch = frames
          .skip(start)
          .take(32)
          .map(
            (f) => [
              f.timestampInMicroseconds(FramePhase.vsyncStart),
              f.buildDuration.inMicroseconds,
              f.rasterDuration.inMicroseconds,
              f.totalSpan.inMicroseconds,
              f.vsyncOverhead.inMicroseconds,
              f.frameNumber,
            ].join(','),
          )
          .join(';');
      unawaited(appCall<void>('app.frameTimings', {'samples': batch}));
    }
  }

  @override
  void dispose() {
    if (widget.initial['benchmark'] == true)
      SchedulerBinding.instance.removeTimingsCallback(_record);
    refugeApi.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> change(String key, bool value) async {
    final changes = {key: value, if (key == 'dark') 'followSystem': false};
    await appCall('app.settings', changes);
    if (mounted)
      setState(() {
        prefs = {...prefs, ...changes};
        if (key == 'pureBlack') dark = theme(true, accent, pureBlack: value);
      });
  }

  Future<void> logout() async {
    updates.invalidate();
    await appCall('app.logout');
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    navigator.currentState?.popUntil((r) => r.isFirst);
    setState(() => authenticated = false);
  }

  Future<String>? pendingRecovery;
  int recoveryRevision = 0;
  bool showingLogin = false;

  Future<String> recoverSession() {
    if (!authenticated || showingLogin) return Future.value('changed');
    return pendingRecovery ??= tryRecovery().whenComplete(
      () => pendingRecovery = null,
    );
  }

  Future<String> tryRecovery() async {
    final generation = accountGeneration;
    try {
      final result = await appCall<String>('app.recoverSession');
      if (!mounted || generation != accountGeneration || !authenticated)
        return 'changed';
      if (result == 'ready') setState(() => recoveryRevision++);
      return result;
    } catch (_) {
      return 'retry';
    }
  }

  Future<void> reauthenticate({
    bool enableAutoLogin = false,
    bool manual = false,
  }) async {
    if (showingLogin) return;
    var settings = await appMap('app.settings');
    if (!mounted || !authenticated || showingLogin) return;
    if (!manual &&
        !enableAutoLogin &&
        settings['remember'] == true &&
        settings['recoveryStep'] == null) {
      final status = await recoverSession();
      if (!mounted ||
          !authenticated ||
          status == 'ready' ||
          status == 'changed')
        return;
      if (status == 'retry' || status == 'wait') {
        final c = navigator.currentState?.overlay?.context;
        if (c != null) await notice(c, '自动登录失败', '稍后再试，或前往设置重新验证账户。');
        return;
      }
      settings = await appMap('app.settings');
    }
    final nav = navigator.currentState;
    if (!mounted || !authenticated || nav == null || showingLogin) return;
    showingLogin = true;
    updates.invalidate();
    final confirmed = await nav
        .push<bool>(
          prism.CardPageRoute<bool>(
            builder: (context) => LoginPage(
              emailDraft: settings['emailDraft'] as String? ?? '',
              recoveryStep: settings['recoveryStep'] as String?,
              remember: enableAutoLogin || settings['remember'] == true,
              onAuthenticated: () => Navigator.pop(context, true),
              onCancel: () => Navigator.pop(context, false),
            ),
          ),
        )
        .whenComplete(() => showingLogin = false);
    if (!mounted || confirmed != true) return;
    // A successful login can switch account. Retire every widget that held
    // the previous inventory or checkout state, including offstage tabs.
    nav.popUntil((r) => r.isFirst);
    setState(() => accountGeneration++);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = prefs['followSystem']!
        ? MediaQuery.platformBrightnessOf(context) == Brightness.dark
        : prefs['dark']!;
    final colors = (isDark ? dark : light).colorScheme;
    return prism.PrismApp(
      navigatorKey: navigator,
      title: 'Refuge Pro',
      debugShowCheckedModeBanner: false,
      theme: light,
      darkTheme: dark,
      themeMode: isDark ? prism.ThemeMode.dark : prism.ThemeMode.light,
      locale: prefs['english']! ? const Locale('en') : const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
      localizationsDelegates: const [
        RefugeStringsDelegate(), GlobalWidgetsLocalizations.delegate,
        // ignore: deprecated_member_use
        GlobalCupertinoLocalizations.delegate,
        // ignore: deprecated_member_use
        GlobalMaterialLocalizations.delegate,
      ],
      liquidGlass: !prefs['glass']!
          ? null
          : prefs['doubleGlass']!
          ? prism.LiquidGlassQuality.ultra
          : prism.LiquidGlassQuality.standard,
      builder: (context, child) {
        final viewSize = MediaQuery.sizeOf(context);
        final text = CupertinoTextThemeData(primaryColor: colors.primary);
        final shell = CupertinoTheme(
          data: CupertinoThemeData(
            brightness: colors.brightness,
            primaryColor: colors.primary,
            textTheme: text.copyWith(
              textStyle: text.textStyle.copyWith(
                fontFamily: refugeFontFamily,
                color: colors.onSurface,
              ),
              actionTextStyle: text.actionTextStyle.copyWith(
                fontFamily: refugeFontFamily,
              ),
              actionSmallTextStyle: text.actionSmallTextStyle.copyWith(
                fontFamily: refugeFontFamily,
              ),
              tabLabelTextStyle: text.tabLabelTextStyle.copyWith(
                fontFamily: refugeFontFamily,
              ),
              navTitleTextStyle: text.navTitleTextStyle.copyWith(
                fontFamily: refugeFontFamily,
              ),
              navLargeTitleTextStyle: text.navLargeTitleTextStyle.copyWith(
                fontFamily: refugeFontFamily,
              ),
              navActionTextStyle: text.navActionTextStyle.copyWith(
                fontFamily: refugeFontFamily,
              ),
              pickerTextStyle: text.pickerTextStyle.copyWith(
                fontFamily: refugeFontFamily,
              ),
              dateTimePickerTextStyle: text.dateTimePickerTextStyle.copyWith(
                fontFamily: refugeFontFamily,
              ),
            ),
            scaffoldBackgroundColor:
                (isDark ? dark : light).scaffoldBackgroundColor,
          ),
          child: DefaultTextStyle(
            style: (isDark ? dark : light).bodyTextStyle.copyWith(
              color: colors.onSurface,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
            child: RefugePreferences(
              values: {
                ...prefs,
                'translation': !prefs['english']! && prefs['translation']!,
              },
              accent: accent,
              dictionaryVersion: dictionaryVersion,
              setAccent: setAccent,
              customColors: customColors,
              editColor: editColor,
              checkForUpdates: updates.check,
              change: change,
              logout: logout,
              reauthenticate: reauthenticate,
              manualLogin: () => reauthenticate(manual: true),
              enableAutoLogin: () => reauthenticate(enableAutoLogin: true),
              child: prism.ViewScope(
                size: viewSize,
                isMobile: true,
                child: child!,
              ),
            ),
          ),
        );
        if (prefs['motion']!) return shell;
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: shell,
        );
      },
      home: authenticated
          ? _RootTabs(
              key: ValueKey(accountGeneration),
              recoverSession: recoverSession,
              recoveryRevision: recoveryRevision,
              refreshOnOpen: true,
              updates: updates,
            )
          : LoginPage(
              emailDraft: widget.initial['emailDraft'] as String? ?? '',
              onAuthenticated: () => setState(() {
                authenticated = true;
                accountGeneration++;
              }),
            ),
    );
  }
}

class _RootTabs extends StatefulWidget {
  const _RootTabs({
    super.key,
    required this.recoverSession,
    required this.recoveryRevision,
    required this.refreshOnOpen,
    required this.updates,
  });
  final AppUpdateChecker updates;
  final Future<String> Function() recoverSession;
  final int recoveryRevision;
  final bool refreshOnOpen;
  @override
  State<_RootTabs> createState() => _RootTabsState();
}

class _RootTabsState extends State<_RootTabs>
    with SingleTickerProviderStateMixin {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.updates.check(context, automatic: true));
    });
  }

  late final slide =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 260),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed && outgoing != null)
          setState(() => outgoing = null);
      });
  int? outgoing;
  double direction = 1;
  @override
  void dispose() {
    slide.dispose();
    super.dispose();
  }

  late final pages = [
    HangarPage(refreshOnOpen: widget.refreshOnOpen),
    const StorePage(),
    const TerminalPage(),
    const ProfilePage(),
  ];
  final visited = <int>{0};
  final controllers = List.generate(4, (_) => RootTabController());
  int current = 0;
  @override
  void didUpdateWidget(_RootTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recoveryRevision != widget.recoveryRevision) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(controllers[current].refresh?.call());
      });
    }
  }

  void navigate(int index) {
    if (index == current) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final returning = visited.contains(index);
    setState(() {
      outgoing = MediaQuery.disableAnimationsOf(context) ? null : current;
      direction = index > current ? 1 : -1;
      visited.add(index);
      current = index;
    });
    if (outgoing != null) slide.forward(from: 0);
    if (returning) controllers[index].revisit();
  }

  @override
  Widget build(BuildContext context) {
    final theme = prism.Theme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final content = ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final i in visited)
            Offstage(
              key: ValueKey(i),
              offstage: i != current && i != outgoing,
              child: AnimatedBuilder(
                animation: slide,
                builder: (context, child) {
                  final moving =
                      outgoing != null && (i == outgoing || i == current);
                  final t = Curves.easeOutCubic.transform(slide.value);
                  return FractionalTranslation(
                    translation: Offset(
                      moving ? direction * (i == current ? 1 - t : -t) : 0,
                      0,
                    ),
                    child: child,
                  );
                },
                child: ExcludeSemantics(
                  excluding: i != current,
                  child: IgnorePointer(
                    ignoring: i != current,
                    child: TickerMode(
                      enabled: i == current,
                      child: RootTabScope(
                        controller: controllers[i],
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (n) {
                            if (n.depth == 0 &&
                                n.metrics.axis == Axis.vertical &&
                                n.context != null) {
                              controllers[i].position = Scrollable.maybeOf(
                                n.context!,
                              )?.position;
                            }
                            return false;
                          },
                          child: RepaintBoundary(child: pages[i]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (MediaQuery.viewInsetsOf(context).bottom == 0)
            Align(
              alignment: Alignment.bottomCenter,
              child: prism.NavigationDock(
                destinations: [
                  for (final d in refugeDestinations)
                    prism.NavigationDockDestination(
                      label: interfaceLabel(context, d.label),
                      glyph: d.glyph,
                      iconSize: d.iconSize,
                      selectedIconSize: d.selectedIconSize,
                      fillWhenSelected: d.fillWhenSelected,
                    ),
                ],
                selectedIndex: current,
                onSelected: navigate,
                onReselected: (i) =>
                    controllers[i].reselect(reduceMotion: reduced),
              ),
            ),
        ],
      ),
    );
    final cover = reduced
        ? kAlwaysDismissedAnimation
        : prism.sheetCoverOf(context);
    return ColoredBox(
      color: const Color(0xff000000),
      child: AnimatedBuilder(
        animation: cover,
        child: RefugeAccountScope(
          child: SessionNoticeHost(
            recover: widget.recoverSession,
            child: content,
          ),
        ),
        builder: (context, child) {
          final t = cover.value.clamp(0.0, 1.0);
          return Transform.scale(
            scale: 1 - (1 - prism.stackedSheetScale) * t,
            alignment: Alignment.topCenter,
            child: Transform.translate(
              offset: Offset(0, 10 * t),
              child: ClipRSuperellipse(
                borderRadius: BorderRadius.circular(30 * t),
                clipBehavior: t == 0 ? Clip.none : Clip.antiAlias,
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }
}
