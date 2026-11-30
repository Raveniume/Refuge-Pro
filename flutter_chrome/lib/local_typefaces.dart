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
  final region = traditional ? 'TC' : 'SC';
  final weights = traditional ? [500, 600] : [500, 600, 700];
  final loader = FontLoader(refugeFontFamily);
  for (final weight in weights) {
    final file = File('$directory/$version/$region-$weight.ttf');
    loader.addFont(file.readAsBytes().then(ByteData.sublistView));
  }
  await loader.load();
}
