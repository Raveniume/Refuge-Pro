// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import '../app_api.dart';
import '../catalog_controls.dart';
import 'dart:async';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'secondary_components.dart';
import 'secondary_data.dart';
import 'secondary_pages.dart' show TerminalPage, RecordDetailPage;

class ErkulPartPage extends StatefulWidget {
  const ErkulPartPage({super.key, required this.args});
  final RecordMap args;
  @override
  State<ErkulPartPage> createState() => _ErkulPartPageState();
}

class _ErkulPartPageState extends State<ErkulPartPage> {
  RecordMap? data;
  bool busy = false, buying = false;
  String? error;
  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (data == null) {
        final cached = await appMap('erkul.component', {
          ...widget.args,
          'cacheOnly': true,
        });
        if (!mounted) return;
        setState(() => data = cached);
      }
    } catch (_) {
      // A new installation can have no local manifest.
    }
    if (!mounted) return;
    try {
      final fresh = await appMap('erkul.component', {
        ...widget.args,
        'refresh': true,
      });
      if (mounted) setState(() => data = fresh);
    } catch (e) {
      if (mounted && data == null) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final data = this.data;
    return SecondaryPage(
      title: '组件详情',
      back: true,
      refresh: load,
      slivers: [
        if (data == null)
          inset(RequestStatus(busy: busy, error: error, onRetry: load)),
        if (data != null) ...[
          inset(
            DataGroup(
              children: [
                DataRowItem(
                  field(data, 'name'),
                  subtitle: [
                    if (data['size'] != null) 'S${data['size']}',
                    if (field(data, 'grade').isNotEmpty) field(data, 'grade'),
                    if (field(data, 'maker').isNotEmpty) field(data, 'maker'),
                  ].join('  '),
                ),
              ],
            ),
          ),
          if (field(data, 'finderUrl').isNotEmpty)
            inset(
              RefugeSegments(
                value: buying ? 1 : 0,
                labels: const ['参数', '购买地点'],
                onChanged: (v) => setState(() => buying = v == 1),
              ),
            ),
          if (!buying && field(data, 'description').isNotEmpty)
            inset(
              DataGroup(children: [DataRowItem(field(data, 'description'))]),
            ),
          if (buying)
            ...detailSections({'sections': data['shopSections']})
          else
            ...detailSections(data),
          if (buying && records(data['shopSections']).isEmpty)
            inset(const SectionLabel('暂无商店报价')),
          if (!buying && data['canReplace'] == true)
            inset(
              DataGroup(
                children: [
                  DataRowItem('更换组件', onTap: () => Navigator.pop(c, true)),
                ],
              ),
            ),
          if (field(data, 'finderUrl').isNotEmpty)
            inset(
              DataGroup(
                children: [
                  DataRowItem(
                    'Erkul Finder',
                    onTap: () async {
                      try {
                        await appCall('app.openUrl', {
                          'url': data['finderUrl'],
                        });
                      } catch (e) {
                        if (c.mounted) await notice(c, '无法打开链接', errorText(e));
                      }
                    },
                  ),
                ],
              ),
            ),
          if (field(data, 'className').isNotEmpty)
            inset(
              DataGroup(
                children: [
                  DataRowItem(
                    '组件百科',
                    onTap: () => openPage(
                      c,
                      RecordDetailPage(
                        kind: 'terminal',
                        id: field(data, 'className'),
                        title: field(data, 'name'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (data['blueprint'] == true)
            inset(
              DataGroup(
                children: [
                  DataRowItem(
                    '查看制造蓝图与获取任务',
                    onTap: () => openPage(
                      c,
                      TerminalPage(
                        kind: 'blueprints',
                        root: false,
                        initialQuery: field(
                          data,
                          'originalName',
                          field(data, 'name'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

List<Widget> performanceSections(
  BuildContext c,
  RecordMap data,
  bool compare,
  ValueChanged<bool> setCompare,
) {
  final weapons = records(data['weapons']);
  return [
    if (records(data['stock']).isNotEmpty)
      inset(
        DataGroup(
          children: [
            DataRowItem(
              '对比原厂',
              trailing: prism.Switch(value: compare, onChanged: setCompare),
            ),
          ],
        ),
      ),
    if (weapons.isNotEmpty) ...[
      inset(const SectionLabel('武器来源')),
      inset(
        DataGroup(
          children: [
            for (final row in weapons)
              DataRowItem(
                '${field(row, 'name')}  ${row['count']} 门',
                subtitle: [
                  if (row['alpha'] != null) '齐射 ${row['alpha']}',
                  '持续 DPS ${row['sustained']}',
                  '爆发 DPS ${row['burst']}',
                ].join('　'),
              ),
          ],
        ),
      ),
    ],
    ...detailSections(data),
    if (records(data['signatures']).isNotEmpty) ...[
      inset(const SectionLabel('信号特征')),
      inset(
        DataGroup(
          children: [
            for (final entry in records(data['signatures']))
              DataRowItem(
                field(entry, 'name'),
                value: field(entry, 'value'),
                leading: Image.asset(
                  'assets/erkul_power/erkul_power_${entry['icon']}.png',
                  width: 24,
                  height: 24,
                  excludeFromSemantics: true,
                  color: CupertinoColors.secondaryLabel.resolveFrom(c),
                ),
              ),
          ],
        ),
      ),
    ],
    if (compare) ...detailSections({'sections': data['stock']}),
    if (records(data['sections']).isEmpty)
      inset(const RequestStatus(empty: true)),
  ];
}
