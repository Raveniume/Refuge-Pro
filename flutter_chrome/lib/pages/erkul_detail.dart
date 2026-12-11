// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import '../app_api.dart';
import '../interface_language.dart';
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
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final data = this.data;
    final specifications = <RecordMap>[];
    final identifiers = <RecordMap>[];
    for (final section in records(data?['sections'])) {
      final rows = <RecordMap>[];
      for (final row in records(section['rows'])) {
        if (const {'UUID', 'ClassName'}.contains(row['label'])) {
          identifiers.add(row);
        } else {
          rows.add(row);
        }
      }
      if (rows.isNotEmpty) specifications.add({...section, 'rows': rows});
    }
    return SecondaryPage(
      title: '组件详情',
      back: true,
      refresh: load,
      slivers: [
        if (data == null || error != null)
          inset(RequestStatus(busy: busy, error: error, onRetry: load)),
        if (data != null) ...[
          inset(
            DataGroup(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      RefugeText(
                        field(data, 'name'),
                        style: const TextStyle(
                          fontSize: 22,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (field(data, 'originalName').isNotEmpty &&
                          field(data, 'originalName') != field(data, 'name'))
                        RefugeText(
                          field(data, 'originalName'),
                          style: TextStyle(
                            color: prism.Theme.of(
                              c,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      if (field(data, 'maker').isNotEmpty) ...[
                        const SizedBox(height: 4),
                        RefugeText(
                          field(data, 'maker'),
                          style: TextStyle(
                            fontSize: 14,
                            color: prism.Theme.of(
                              c,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (!specifications.any(
                            (section) => records(
                              section['rows'],
                            ).any((r) => r['label'] == '规格'),
                          ) &&
                          (data['size'] != null ||
                              field(data, 'grade').isNotEmpty))
                        RefugeText(
                          [
                            if (data['size'] != null) 'S${data['size']}',
                            field(data, 'grade'),
                          ].where((s) => s.isNotEmpty).join('  '),
                        ),
                    ],
                  ),
                ),
                if (!buying && data['canReplace'] == true)
                  DataRowItem('更换组件', onTap: () => Navigator.pop(c, true)),
              ],
            ),
          ),
          if (field(data, 'finderUrl').isNotEmpty ||
              records(data['shopSections']).isNotEmpty)
            inset(
              RefugeSegments(
                value: buying ? 1 : 0,
                labels: const ['参数', '购买地点'],
                onChanged: (v) => setState(() => buying = v == 1),
              ),
            ),
          if (!buying && field(data, 'description').isNotEmpty)
            inset(
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: RefugeText(
                  field(data, 'description'),
                  style: const TextStyle(fontSize: 15, height: 1.45),
                ),
              ),
            ),
          if (buying) ...[
            ...detailSections({'sections': data['shopSections']}),
            if (records(data['shopSections']).isEmpty)
              inset(const SectionLabel('暂无商店报价')),
          ] else
            ...detailSections({...data, 'sections': specifications}),
          if (field(data, 'finderUrl').isNotEmpty ||
              field(data, 'className').isNotEmpty ||
              data['blueprint'] == true)
            inset(
              DataGroup(
                children: [
                  if (field(data, 'className').isNotEmpty)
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
                  if (data['blueprint'] == true)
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
                  if (field(data, 'finderUrl').isNotEmpty)
                    DataRowItem(
                      'Erkul Finder',
                      onTap: () async {
                        try {
                          await appCall('app.openUrl', {
                            'url': data['finderUrl'],
                          });
                        } catch (e) {
                          if (c.mounted)
                            await notice(c, '无法打开链接', errorText(e));
                        }
                      },
                    ),
                ],
              ),
            ),
          if (!buying && identifiers.isNotEmpty)
            ...detailSections({
              'sections': [
                {'title': '物品编号', 'rows': identifiers},
              ],
            }),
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
