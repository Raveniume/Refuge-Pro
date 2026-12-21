import 'package:flutter/widgets.dart';

class RefugeAccent {
  const RefugeAccent(this.name, this.label, this.light, this.dark);
  static const blue = RefugeAccent('blue', '蓝色', 0xff0066d6, 0xff64b5ff);
  static const values = [
    RefugeAccent('sky', '天蓝色', 0xff3878b4, 0xffa2caff),
    blue,
    RefugeAccent('purple', '紫色', 0xff7545b6, 0xffbe97ff),
    RefugeAccent('pink', '粉色', 0xffb71d67, 0xffff6cae),
    RefugeAccent('red', '红色', 0xffbd3432, 0xffff7370),
    RefugeAccent('orange', '琥珀色', 0xff9c4c00, 0xffffad42),
    RefugeAccent('yellow', '黄色', 0xff846500, 0xffffd84b),
    RefugeAccent('green', '绿色', 0xff08744c, 0xff45d699),
    RefugeAccent('gray', '灰色', 0xff62646a, 0xffb0b2ba),
  ];

  static RefugeAccent? parse(String? key) {
    if (key == null) return null;
    for (final value in values) {
      if (value.name == key) return value;
    }
    if (!RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(key)) return null;
    final color = Color(0xff000000 | int.parse(key.substring(1), radix: 16));
    int readable(Brightness background) {
      final lightBackground = background == Brightness.light;
      final surface = lightBackground
          ? const Color(0xffffffff)
          : const Color(0xff000000);
      final target = lightBackground
          ? const Color(0xff000000)
          : const Color(0xffffffff);
      var result = color;
      for (var i = 1; i <= 10; i++) {
        final high = lightBackground ? surface : result;
        final low = lightBackground ? result : surface;
        if ((high.computeLuminance() + .05) / (low.computeLuminance() + .05) >=
            4.5)
          break;
        result = Color.lerp(color, target, i / 10)!;
      }
      return result.toARGB32();
    }

    final hex = key.toUpperCase();
    return RefugeAccent(
      hex,
      hex,
      readable(Brightness.light),
      readable(Brightness.dark),
    );
  }

  final String name, label;
  final int light, dark;
}

class RefugePreferences extends InheritedWidget {
  const RefugePreferences({
    super.key,
    required this.values,
    required this.change,
    this.accent = RefugeAccent.blue,
    this.setAccent,
    this.dictionaryVersion = 0,
    this.customColors = const [],
    this.editColor,
    this.checkForUpdates,
    required this.logout,
    required this.reauthenticate,
    this.enableAutoLogin,
    this.manualLogin,
    required super.child,
  });
  final Future<void> Function(BuildContext)? checkForUpdates;
  final RefugeAccent accent;
  final int dictionaryVersion;
  final List<String> customColors;
  final Future<void> Function(String? previous, String? next)? editColor;
  final Future<void> Function(RefugeAccent)? setAccent;
  final Map<String, bool> values;
  final Future<void> Function(String key, bool value) change;
  final Future<void> Function() logout;
  final Future<void> Function() reauthenticate;
  final Future<void> Function()? enableAutoLogin;
  final Future<void> Function()? manualLogin;

  static RefugePreferences of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RefugePreferences>()!;
  @override
  bool updateShouldNotify(RefugePreferences old) =>
      dictionaryVersion != old.dictionaryVersion ||
      values != old.values ||
      accent != old.accent ||
      customColors != old.customColors;
}
