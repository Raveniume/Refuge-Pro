// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import '../app_api.dart';
import 'secondary_components.dart';
import 'secondary_data.dart';
import 'secondary_pages.dart' show TerminalPage;

class ErkulPartPage extends StatefulWidget {
  const ErkulPartPage({super.key, required this.args});
  final RecordMap args;
  @override
  State<ErkulPartPage> createState() => _ErkulPartPageState();
}

class _ErkulPartPageState extends State<ErkulPartPage> {
  late Future<RecordMap> component = appMap('erkul.component', widget.args);
  @override
  Widget build(BuildContext context) => FutureBuilder<RecordMap>(
    future: component,
    builder: (c, snapshot) {
      final data = snapshot.data;
      return SecondaryPage(
        title: '组件详情',
        back: true,
        slivers: [
          if (data == null)
            inset(
              RequestStatus(
                busy: snapshot.connectionState != ConnectionState.done,
                error: snapshot.hasError ? errorText(snapshot.error!) : null,
                onRetry: () => setState(
                  () => component = appMap('erkul.component', widget.args),
                ),
              ),
            ),
          if (data != null) ...[
            inset(SectionLabel(field(data, 'name'))),
            if (field(data, 'description').isNotEmpty)
              inset(
                DataGroup(children: [DataRowItem(field(data, 'description'))]),
              ),
            ...detailSections(data),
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
                          initialQuery: field(data, 'name'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      );
    },
  );
}

class ErkulPerformancePage extends StatefulWidget {
  const ErkulPerformancePage({super.key, required this.data});
  final RecordMap data;
  @override
  State<ErkulPerformancePage> createState() => _ErkulPerformancePageState();
}

class _ErkulPerformancePageState extends State<ErkulPerformancePage> {
  bool compare = false;
  @override
  Widget build(BuildContext c) {
    final data = widget.data;
    final weapons = records(data['weapons']);
    return SecondaryPage(
      title: '性能数据',
      back: true,
      slivers: [
        if (records(data['stock']).isNotEmpty)
          inset(
            DataGroup(
              children: [
                DataRowItem(
                  '对比原厂',
                  trailing: CupertinoSwitch(
                    value: compare,
                    onChanged: (v) => setState(() => compare = v),
                  ),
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
                    '${field(row, 'name')} · ${row['count']} 门',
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
      ],
    );
  }
}
