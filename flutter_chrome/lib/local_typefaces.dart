import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter/services.dart';

const refugeFontFamily = 'PingFang SC';

/// The local font installer publishes a complete family with an atomic pointer.
/// Public APKs contain no user-supplied typeface files.
Future<void> loadLocalTypefaces(String? directory, Locale locale) async {
  if (directory == null) return;
  final pointer = File('$directory/active');
  if (!await pointer.exists()) return;
  final version = (await pointer.readAsString()).trim();
  if (!RegExp(r'^[a-f0-9]{16}$').hasMatch(version)) return;
  final traditional =
      locale.languageCode == 'zh' &&
      (locale.scriptCode == 'Hant' ||
          {'HK', 'MO', 'TW'}.contains(locale.countryCode));
  for (final region in traditional ? ['TC', 'SC'] : ['SC', 'TC']) {
    final loader = FontLoader(refugeFontFamily);
    var count = 0;
    for (final weight in [100, 200, 300, 400, 500, 600, 700]) {
      final file = File('$directory/$version/$region-$weight.ttf');
      if (await file.exists()) {
        loader.addFont(file.readAsBytes().then(ByteData.sublistView));
        count++;
      }
    }
    if (count > 0) {
      await loader.load();
      return;
    }
  }
}
