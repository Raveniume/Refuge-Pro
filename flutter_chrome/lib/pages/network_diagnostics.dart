// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import '../app_api.dart';
import '../interface_language.dart';
import 'secondary_components.dart';

class NetworkDiagnosticsPage extends StatefulWidget {
  const NetworkDiagnosticsPage({super.key});
  @override
  State<NetworkDiagnosticsPage> createState() => _DiagnosticsState();
}

class _DiagnosticsState extends State<NetworkDiagnosticsPage> {
  List<dynamic> results = const [];
  String report = '';
  String message = '';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    action('read');
  }

  Future<void> action(String name) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      if (name == 'test') results = await appCall<List>('diagnostics.check');
      if (name == 'clear') {
        await appCall('diagnostics.clear');
        results = const [];
      }
      if (name == 'export' && await appCall<bool>('diagnostics.export'))
        message = '日志已保存';
      report = await appCall<String>('diagnostics.lines');
      if (name == 'copy') {
        await Clipboard.setData(ClipboardData(text: report));
        message = '已复制';
      }
    } catch (_) {
      message = '操作失败，请重试';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final rows = report.split('\n');
    return SecondaryPage(
      title: '网络诊断',
      back: true,
      refresh: () => action('read'),
      slivers: [
        inset(
          DataGroup(
            children: [
              DataRowItem(
                '测试连接',
                subtitle: rows.first,
                leading: Icon(
                  CupertinoIcons.antenna_radiowaves_left_right,
                  color: cs.primary,
                ),
                trailing: busy
                    ? const CupertinoActivityIndicator()
                    : const Icon(CupertinoIcons.play_fill),
                onTap: busy ? null : () => action('test'),
              ),
              for (final r in results)
                DataRowItem(
                  r['name'],
                  leading: Icon(
                    r['ok'] == true
                        ? CupertinoIcons.check_mark_circled_solid
                        : CupertinoIcons.exclamationmark_triangle_fill,
                    color: r['ok'] == true
                        ? CupertinoColors.systemGreen
                        : CupertinoColors.systemOrange,
                  ),
                  value: "${r['status']}   ${r['ms']} ms",
                ),
            ],
          ),
        ),
        inset(const SectionLabel('连接记录')),
        inset(
          DataGroup(
            children: [
              DataRowItem(
                '导出日志',
                leading: const Icon(CupertinoIcons.share),
                onTap: busy ? null : () => action('export'),
              ),
              DataRowItem(
                '复制日志',
                leading: const Icon(CupertinoIcons.doc_on_doc),
                onTap: busy ? null : () => action('copy'),
              ),
              DataRowItem(
                '清空日志',
                leading: const Icon(CupertinoIcons.trash),
                onTap: busy ? null : () => action('clear'),
              ),
            ],
          ),
        ),
        inset(
          RefugeText(
            message.isNotEmpty ? message : '日志只含服务名、耗时和状态。保留最近 160 条，重启应用后清空。',
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
          ),
        ),
        if (rows.length > 1)
          inset(
            DataGroup(
              children: [
                for (final line
                    in rows
                        .skip(1)
                        .where((s) => s.isNotEmpty)
                        .toList()
                        .reversed
                        .take(32))
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 9,
                      horizontal: 14,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        line.replaceFirst('T', ' ').replaceFirst('Z  ', '\n'),
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: cs.onSurfaceVariant,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
