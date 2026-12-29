import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;

const refugeApi = MethodChannel('refuge/app');
final reclaimProgress = ValueNotifier<({int id, int step})?>(null);

// Only the installed application reports startup. A data-bearing frame (or a
// completed empty/error state) is more meaningful than the Android splash.
bool trackFirstContent = false;
void markFirstContentReady() {
  if (!trackFirstContent) return;
  trackFirstContent = false;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    refugeApi.invokeMethod<void>('app.firstContent');
  });
}

dynamic _decode(dynamic value) {
  if (value is Uint8List) return value;
  if (value is Map) {
    return {for (final e in value.entries) e.key.toString(): _decode(e.value)};
  }
  if (value is List) return value.map(_decode).toList();
  return value;
}

Future<T> appCall<T>(
  String method, [
  Map<String, dynamic> args = const {},
]) async => _decode(await refugeApi.invokeMethod<dynamic>(method, args)) as T;

Future<Map<String, dynamic>> appMap(
  String method, [
  Map<String, dynamic> args = const {},
]) => appCall<Map<String, dynamic>>(method, args);
