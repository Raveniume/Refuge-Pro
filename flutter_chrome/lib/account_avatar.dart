import 'interface_language.dart';
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'dart:async';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'app_api.dart';
import 'network_photo.dart';

class RefugeAccountState extends ChangeNotifier {
  RefugeAccountState() {
    cachedProfile = _load();
    unawaited(cachedProfile.then((_) => refreshPresence()));
  }

  Map<String, dynamic> profile = const {};
  late final Future<Map<String, dynamic>> cachedProfile;
  bool _disposed = false;
  bool _changingPresence = false;
  int _presenceRevision = -1;
  int _selectionRevision = 0;
  bool get changingPresence => _changingPresence;

  Future<Map<String, dynamic>> _load() async {
    try {
      final cached = await appMap('profile.get', {'cacheOnly': true});
      if (!_disposed) {
        // An online profile may already have arrived while disk IO was pending.
        acceptProfile({...cached, ...profile});
      }
    } catch (_) {
      // The profile route can still request a fresh copy.
    }
    return profile;
  }

  void acceptProfile(Map<String, dynamic> next) {
    if (_disposed) return;
    final revision = next['presenceRevision'] as int? ?? 0;
    final acceptPresence = revision >= _presenceRevision && !_changingPresence;
    profile = {
      ...profile,
      ...next,
      if (!acceptPresence) 'presence': profile['presence'],
    };
    if (acceptPresence) _presenceRevision = revision;
    notifyListeners();
  }

  Future<void>? _readingPresence;
  Future<void> refreshPresence() =>
      _readingPresence ??= _readPresence().whenComplete(() {
        _readingPresence = null;
      });

  Future<void> _readPresence() async {
    if (_disposed || _changingPresence) return;
    final selectedBeforeRead = _selectionRevision;
    try {
      final next = await appMap('profile.readPresence');
      if (selectedBeforeRead == _selectionRevision &&
          next['presence'] != null) {
        acceptProfile(next);
      }
    } on Exception {
      // Keep the saved status while Spectrum is unavailable.
    }
  }

  String? _pendingPresence;
  Future<bool>? _writingPresence;
  Future<bool> setPresence(String value) {
    if (_disposed) return Future.value(false);
    _selectionRevision++;
    _pendingPresence = value;
    _changingPresence = true;
    profile = {...profile, 'presence': value};
    notifyListeners();
    return _writingPresence ??= _flushPresence();
  }

  Future<bool> _flushPresence() async {
    var synced = false;
    try {
      while (!_disposed && _pendingPresence != null) {
        final value = _pendingPresence!;
        _pendingPresence = null;
        try {
          final response = await appMap('profile.presence', {'value': value});
          if (_disposed) break;
          _presenceRevision =
              response['presenceRevision'] as int? ?? _presenceRevision + 1;
          synced = response['synced'] == true;
        } on Exception {
          synced = false;
        }
      }
      return synced;
    } finally {
      _writingPresence = null;
      _changingPresence = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class RefugeAccountScope extends StatefulWidget {
  const RefugeAccountScope({super.key, required this.child});
  final Widget child;
  static RefugeAccountState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_AccountBinding>()?.notifier;
  static RefugeAccountState of(BuildContext context) => maybeOf(context)!;
  static RefugeAccountState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_AccountBinding>()!.notifier!;

  @override
  State<RefugeAccountScope> createState() => _ScopeState();
}

class _ScopeState extends State<RefugeAccountScope> {
  late final model = RefugeAccountState();
  @override
  Widget build(BuildContext context) =>
      _AccountBinding(notifier: model, child: widget.child);
  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }
}

class _AccountBinding extends InheritedNotifier<RefugeAccountState> {
  const _AccountBinding({required super.notifier, required super.child});
}

class RefugePresenceMenu extends StatelessWidget {
  const RefugePresenceMenu({
    super.key,
    required this.state,
    required this.builder,
  });
  final RefugeAccountState state;
  final Widget Function(VoidCallback? open) builder;
  static const labels = {
    'ONLINE': '在线',
    'AWAY': '离开',
    'DO_NOT_DISTURB': '勿扰',
    'PLAYING': '游戏中',
    'INVISIBLE': '隐身',
  };
  @override
  Widget build(BuildContext context) => prism.PopupAnchor(
    placement: prism.PopupPlacement.overAnchorStart,
    bare: true,
    targetBuilder: (open) => builder(open),
    popupBuilder: (_) => _PresenceChoices(state),
  );
}

class _PresenceChoices extends StatefulWidget {
  const _PresenceChoices(this.account);
  final RefugeAccountState account;
  @override
  State<_PresenceChoices> createState() => _PresenceChoicesState();
}

class _PresenceChoicesState extends State<_PresenceChoices> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.account.refreshPresence());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.account,
    builder: (_, _) => prism.PopupMenu(
      items: [
        for (final entry in RefugePresenceMenu.labels.entries)
          prism.PopupMenuItem(
            label: interfaceLabel(context, entry.value),
            checked: entry.key == widget.account.profile['presence'],
            onPressed: () => unawaited(widget.account.setPresence(entry.key)),
          ),
      ],
    ),
  );
}

class RefugeAccountAvatar extends StatelessWidget {
  const RefugeAccountAvatar({super.key});
  @override
  Widget build(BuildContext c) {
    final state = RefugeAccountScope.maybeOf(c);
    if (state == null) {
      // Standalone route previews have no authenticated tab tree.
      return const RefugeAccountScope(child: RefugeAccountAvatar());
    }
    final profile = state.profile;
    final colors = prism.Theme.of(c).colorScheme, url = profile['avatarUrl'];
    final dot = switch (profile['presence']) {
      'ONLINE' => CupertinoColors.systemGreen.resolveFrom(c),
      'AWAY' => CupertinoColors.systemOrange.resolveFrom(c),
      'DO_NOT_DISTURB' => CupertinoColors.systemRed.resolveFrom(c),
      'PLAYING' => colors.primary,
      _ => colors.onSurfaceVariant,
    };
    final fallback = ColoredBox(
      color: colors.surfaceContainerHigh,
      child: Center(
        child: Icon(
          CupertinoIcons.person_fill,
          color: colors.onSurfaceVariant,
          size: 26,
        ),
      ),
    );
    return RefugePresenceMenu(
      state: state,
      builder: (open) => Semantics(
        label: interfaceLabel(c, '在线状态'),
        value: interfaceLabel(
          c,
          RefugePresenceMenu.labels[profile['presence']] ?? '',
        ),
        button: true,
        child: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size.square(48),
          onPressed: open,
          child: SizedBox.square(
            dimension: 46,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: ClipOval(
                    child: url is String && url.startsWith('https://')
                        ? networkPhoto(
                            url,
                            avatarOwner: profile['handle'] as String? ?? '',
                            fit: BoxFit.cover,
                            cacheWidth: (46 * MediaQuery.devicePixelRatioOf(c))
                                .ceil(),
                            errorBuilder: (_, _, _) => fallback,
                            placeholder: fallback,
                          )
                        : fallback,
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: dot,
                      border: Border.all(
                        color: colors.surfaceContainerLowest,
                        width: 2,
                      ),
                    ),
                    child: const SizedBox.square(dimension: 13),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
