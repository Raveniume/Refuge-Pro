import 'package:flutter/widgets.dart';

enum RefugeAccent {
  blue('蓝色', 0xff0066d6, 0xff64b5ff),
  orange('琥珀色', 0xff9c4c00, 0xffffad42),
  green('绿色', 0xff08744c, 0xff45d699),
  purple('紫色', 0xff7545b6, 0xffbe97ff);

  const RefugeAccent(this.label, this.light, this.dark);
  final String label;
  final int light, dark;
}

class RefugePreferences extends InheritedWidget {
  const RefugePreferences({
    super.key,
    required this.values,
    required this.change,
    this.accent = RefugeAccent.blue,
    this.setAccent,
    this.checkForUpdates,
    required this.logout,
    required this.reauthenticate,
    required super.child,
  });
  final Future<void> Function(BuildContext)? checkForUpdates;
  final RefugeAccent accent;
  final Future<void> Function(RefugeAccent)? setAccent;
  final Map<String, bool> values;
  final Future<void> Function(String key, bool value) change;
  final Future<void> Function() logout;
  final Future<void> Function() reauthenticate;

  static RefugePreferences of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RefugePreferences>()!;
  @override
  bool updateShouldNotify(RefugePreferences old) =>
      values != old.values || accent != old.accent;
}
