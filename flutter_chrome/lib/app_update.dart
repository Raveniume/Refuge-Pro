import 'interface_language.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import 'app_api.dart';
import 'refuge_dialogs.dart';

enum _UpdateAction { releasePage, install }

class AppUpdateChecker {
  Future<Map<String, dynamic>>? _lookup;
  int _request = 0;
  bool _presenting = false;

  void invalidate() => _request++;

  Future<void> check(BuildContext context, {bool automatic = false}) async {
    if (_presenting) return;
    final request = ++_request;
    late final Map<String, dynamic> release;
    try {
      release = await (_lookup ??= appMap('settings.checkUpdate').whenComplete(
        () {
          _lookup = null;
        },
      ));
    } on Exception {
      if (!automatic && context.mounted && request == _request) {
        await refugeNotice(context, '检查更新', '暂时无法连接 GitHub。');
      }
      return;
    }
    if (!context.mounted || request != _request) return;
    final url = release['url'] as String?;
    if (url == null || url.isEmpty) {
      if (!automatic) await refugeNotice(context, '检查更新', '已是最新版本');
      return;
    }
    _presenting = true;
    try {
      final version = release['version'] as String;
      final hasApk = release['hasApk'] == true;
      final action = await prism.showFloatingDialog<_UpdateAction>(
        context: context,
        child: Builder(
          builder: (dialog) => prism.AlertDialog(
            title: '发现新版本',
            child: RefugeText('Refuge Pro $version'),
            actions: [
              prism.TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const RefugeText('稍后'),
              ),
              if (!automatic || !hasApk)
                prism.TextButton(
                  onPressed: () =>
                      Navigator.pop(dialog, _UpdateAction.releasePage),
                  child: const RefugeText('查看更新'),
                ),
              if (hasApk)
                prism.TextButton(
                  onPressed: () => Navigator.pop(dialog, _UpdateAction.install),
                  child: const RefugeText('更新'),
                ),
            ],
          ),
        ),
      );
      if (action == null || !context.mounted || request != _request) return;
      if (action == _UpdateAction.releasePage) {
        await appCall<void>('app.openUrl', {'url': url});
      } else {
        final result = await appMap('settings.install', {'version': version});
        if (context.mounted && result['permissionRequired'] == true) {
          await refugeNotice(context, '安装权限', '允许安装后，请在设置中再次点「检查更新」。');
        }
      }
    } on PlatformException catch (error) {
      if (context.mounted)
        await refugeNotice(context, '更新失败', error.message ?? '请稍后再试。');
    } finally {
      _presenting = false;
    }
  }
}
