// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'app_api.dart';
import 'network_photo.dart';

class RefugeAccountState extends ChangeNotifier {
  RefugeAccountState() {
    cachedProfile = _load();
  }

  Map<String, dynamic> profile = const {};
  late final Future<Map<String, dynamic>> cachedProfile;
  bool _disposed = false;
  bool _changingPresence = false;
  String? _chosenPresence;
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
    profile = {
      ...profile,
      ...next,
      if (_chosenPresence != null) 'presence': _chosenPresence,
    };
    notifyListeners();
  }

  Future<bool> setPresence(String value) async {
    if (_disposed || _changingPresence) throw StateError('在线状态正在更新');
    _changingPresence = true;
    notifyListeners();
    try {
      final response = await appMap('profile.presence', {'value': value});
      if (!_disposed) {
        _chosenPresence = response['presence'] as String? ?? value;
        profile = {...profile, 'presence': _chosenPresence};
      }
      return response['synced'] == true;
    } finally {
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

class RefugeAccountAvatar extends StatelessWidget {
  const RefugeAccountAvatar({super.key});
  static const labels = {
    'ONLINE': '在线',
    'AWAY': '离开',
    'DO_NOT_DISTURB': '勿扰',
    'PLAYING': '游戏中',
    'INVISIBLE': '隐身',
  };
  Future<void> choose(BuildContext context, RefugeAccountState state) async {
    final selected = await showCupertinoModalPopup<String>(
      context: context,
      builder: (dialog) => CupertinoActionSheet(
        title: const Text('在线状态'),
        actions: [
          for (final e in labels.entries)
            CupertinoActionSheetAction(
              isDefaultAction: e.key == state.profile['presence'],
              onPressed: () => Navigator.pop(dialog, e.key),
              child: Text(e.value),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('取消'),
        ),
      ),
    );
    if (!context.mounted || selected == null) return;
    String message;
    try {
      if (await state.setPresence(selected)) return;
      message = '状态已在本机保存，尚未同步到 RSI。';
    } catch (_) {
      message = '无法更新在线状态，请稍后重试。';
    }
    if (!context.mounted) return;
    await showCupertinoDialog<void>(
      context: context,
      builder: (c) => CupertinoAlertDialog(
        title: const Text('在线状态'),
        content: Text(message),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(c),
            child: const Text('好'),
          ),
        ],
      ),
    );
  }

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
    return Semantics(
      label: '在线状态',
      value: labels[profile['presence']],
      button: true,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size.square(48),
        onPressed: state.changingPresence ? null : () => choose(c, state),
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
    );
  }
}
