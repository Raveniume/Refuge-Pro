import 'dart:convert';
import 'dart:io';
import 'local_typefaces.dart';
import 'app_api.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'refuge_shell.dart';

Future<void> main(List<String> args) async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'FlClash',
      'prism_ui',
    ], await rootBundle.loadString('LICENSE'));
    yield LicenseEntryWithLineBreaks([
      'prism_ui',
    ], await rootBundle.loadString('vendor/prism_ui/NOTICE'));
  });
  final initial = args.isEmpty
      ? <String, dynamic>{}
      : Map<String, dynamic>.from(jsonDecode(args.first) as Map);
  trackFirstContent = true;
  try {
    await loadLocalTypefaces(
      initial['localFontDirectory'] as String?,
      binding.platformDispatcher.locale,
      bundled: initial['bundledTypefaces'] == true,
    );
  } on FileSystemException {
    // A removed device font pack should not prevent the hangar from opening.
  }
  runApp(RefugeShell(initial: initial));
}
