import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter/services.dart';

const refugeFontFamily = 'PingFang SC';

/// Personal builds include the selected private faces in a variant-only asset directory.
/// Public APKs contain no user-supplied typeface files.
Future<void> loadLocalTypefaces(String? directory, Locale locale, {bool bundled = false}) async {
  final traditional =
      locale.languageCode == 'zh' &&
      (locale.scriptCode == 'Hant' ||
          {'HK', 'MO', 'TW'}.contains(locale.countryCode));
  if (bundled) {
    final region = traditional ? 'TC' : 'SC';
    final loader = FontLoader(refugeFontFamily);
    for (final weight in traditional ? [400, 500, 600] : [400, 500, 600, 700]) {
      loader.addFont(rootBundle.load('personal_fonts/$region-$weight.ttf'));
    }
    await loader.load();
    return;
  }
  if (directory == null) return;
  final pointer = File('$directory/active');
  if (!await pointer.exists()) return;
  final version = (await pointer.readAsString()).trim();
  if (!RegExp(r'^[a-f0-9]{16}$').hasMatch(version)) return;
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
