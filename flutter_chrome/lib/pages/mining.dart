part of 'secondary_pages.dart';

const _miningMethods = {
  '': '全部方式',
  'ship': '舰船采矿',
  'rover': '地面载具',
  'hand': '手持采矿',
};
const _systems = {'Stanton': '斯坦顿', 'Pyro': '派罗', 'Nyx': '尼克斯'};
const _surfaces = {
  'Grass_High': '高草地',
  'Grass_Low': '低草地',
  'LooseRock': '碎石坡',
  'Water_Stagnant': '积水区',
  'arid_01': '干旱区',
  'balanced_01': '混合区',
  'granite_01': '花岗岩 I',
  'granite_02': '花岗岩 II',
  'limestone_02': '石灰岩 II',
  'semi_arid_01': '半干旱区',
};
const _changeLabels = {
  'instability': '不稳定性',
  'optimalChargeWindowSize': '最佳充能区间',
  'resistance': '阻力',
  'shatterDamage': '爆裂伤害',
  'clusterFactor': '聚集系数',
  'optimalChargeRate': '最佳充能速率',
  'catastrophicChargeRate': '过载速率',
  'filter': '过滤',
  'miningDamageMultiplier': '采矿功率',
  'extractionMultiplier': '提取效率',
};

String _percent(num n) => '${n > 0 ? "+" : ""}${_count(n)}%';
Map<String, String> _systemChoices(Iterable<String> keys) => {
  '': '全星系',
  for (final k in keys) k: _systems[k] ?? k,
};

class _MiningPage extends StatefulWidget {
  const _MiningPage();
  @override
  State<_MiningPage> createState() => _MiningState();
}

class _MiningState extends _FieldState<_MiningPage> {
  int tab = 0;
  String method = '', system = '', type = 'lasers', sort = 'name';
  bool showProcesses = false;
  final expanded = <String>{};
  static const types = {
    'lasers': '采矿激光器',
    'modules': '采矿模组',
    'gadgets': '采矿工具',
  };
  static const sorts = {'name': '按名称排序', 'power': '功率优先', 'slots': '插槽优先'};
  @override
  String get endpoint =>
      const ['mining.list', 'mining.refineries', 'mining.equipment'][tab];
  @override
  RecordMap get parameters => {
    'method': method,
    'system': system,
    'type': type,
    'sort': sort,
  };

  Widget picker(
    String label,
    Map<String, String> values,
    String current,
    ValueChanged<String> set,
  ) {
    return _FilterButton(values[current] ?? label, () async {
      final v = await _pick(context, label, values, current);
      if (mounted && v != null && v != current) {
        set(v);
        select();
      }
    }, active: current.isNotEmpty && current != values.keys.first);
  }

  Widget oreRow(BuildContext c, RecordMap row) {
    final scan = row['scan'];
    final locations = row['sites'] as int;
    final name = field(row, 'name'), en = field(row, 'originalName');
    final tag = locations > 0
        ? '$locations ${_label(c, '处矿点')}'
        : '${row["facilities"]} ${_label(c, "座精炼厂")}';
    return CupertinoButton(
      padding: const EdgeInsets.fromLTRB(15, 13, 14, 13),
      onPressed: () =>
          openPage(c, _OrePage(row, method: method, system: system)),
      child: Row(
        children: [
          _OreCode(row),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: _value(c)),
                if (name != en) ...[
                  const SizedBox(height: 4),
                  Text(en, style: _small(c)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _Tag(tag),
              if (scan is num) ...[
                const SizedBox(height: 4),
                Text('RS  ${scan.toInt()}', style: _small(c)),
              ],
            ],
          ),
          const SizedBox(width: 10),
          Icon(
            CupertinoIcons.chevron_forward,
            size: 14,
            color: prism.Theme.of(c).colorScheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }

  Widget refinery(BuildContext c, RecordMap row) {
    final all = records(row['bonuses']), name = field(row, 'name');
    final open = expanded.contains(name);
    final cs = prism.Theme.of(c).colorScheme;
    return _block(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(name, style: _value(c, size: 16))),
              const SizedBox(width: 9),
              _Tag(_systems[row['system']] ?? field(row, 'system')),
            ],
          ),
          const SizedBox(height: 10),
          for (final v in all.take(open ? all.length : 3))
            CupertinoButton(
              padding: EdgeInsets.zero,
              alignment: Alignment.centerLeft,
              onPressed: () => openPage(c, _OrePage(v)),
              child: Row(
                children: [
                  Expanded(
                    child: Text(field(v, 'name'), style: _value(c, size: 15)),
                  ),
                  const SizedBox(width: 9),
                  Text(
                    _percent(v['bonus']),
                    style: _value(
                      c,
                      size: 15,
                      color: v['bonus'] > 0 ? _gain(c) : _risk(c),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    CupertinoIcons.chevron_forward,
                    size: 13,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          if (all.length > 3)
            Center(
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () => setState(() {
                  if (open) {
                    expanded.remove(name);
                  } else {
                    expanded.add(name);
                  }
                }),
                child: Text(
                  open
                      ? _label(c, '收起')
                      : '${_label(c, '全部矿物')}  ${all.length}',
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 15, 15, 7),
    );
  }

  Widget equipment(BuildContext c, RecordMap row) {
    final stats = row['changes'] as RecordMap;
    final name = field(
      row,
      'name',
    ).replaceFirst(RegExp(r' (Mining Laser|Module)$'), '');
    final cs = prism.Theme.of(c).colorScheme;
    final id = '$type/$name/${row["builtIn"]}';
    final detailed = expanded.contains(id);
    return _block(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (row['size'] != null) ...[
                _Tag('S${row["size"]}', color: cs.primary),
                const SizedBox(width: 10),
              ],
              Expanded(child: Text(name, style: _value(c))),
              if (row['type'] != null)
                _Tag(row['type'] == 'active' ? '主动' : '被动'),
              if (stats.length > 3) ...[
                const SizedBox(width: 10),
                Icon(
                  detailed
                      ? CupertinoIcons.chevron_up
                      : CupertinoIcons.chevron_down,
                  size: 15,
                  color: cs.primary,
                ),
              ],
            ],
          ),
          if (row['builtIn'] != null) ...[
            const SizedBox(height: 6),
            Text(field(row, 'builtIn'), style: _small(c)),
          ],
          if (row['power'] != null) ...[
            const SizedBox(height: 14),
            _stats([
              _Stat('采矿功率', _count(row['power'])),
              _Stat('满功率距离', '${_count(row["range"])} m'),
              _Stat('模组插槽', '${row["slots"]}'),
            ]),
          ],
          if (row['type'] == 'active') ...[
            const SizedBox(height: 14),
            _stats([
              _Stat('使用次数', field(row, 'charges', '—')),
              _Stat(
                '持续时间',
                row['duration'] == null ? '—' : '${_count(row["duration"])} s',
              ),
            ]),
          ],
          if (stats.isNotEmpty) ...[
            const SizedBox(height: 13),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final pair in stats.entries.take(
                  detailed ? stats.length : 3,
                ))
                  _Tag(
                    '${_label(c, _changeLabels[pair.key] ?? pair.key)}  ${_percent(pair.value)}',
                  ),
                if (!detailed && stats.length > 3)
                  _Tag('+${stats.length - 3}', color: cs.primary),
              ],
            ),
          ],
        ],
      ),
      tap: stats.length <= 3
          ? null
          : () => setState(() {
              if (detailed) {
                expanded.remove(id);
              } else {
                expanded.add(id);
              }
            }),
    );
  }

  Widget processes(BuildContext c) {
    final cs = prism.Theme.of(c).colorScheme;
    Widget rating(int level, bool cost) => Expanded(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < 3; i++)
            Container(
              width: 9,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                color: i < level
                    ? (cost ? _risk(c) : cs.primary)
                    : cs.outlineVariant,
              ),
            ),
        ],
      ),
    );
    return _block(
      Column(
        children: [
          Row(
            children: [
              Expanded(child: RefugeText('精炼工艺', style: _value(c))),
              Icon(
                showProcesses
                    ? CupertinoIcons.chevron_up
                    : CupertinoIcons.chevron_down,
                size: 16,
                color: cs.primary,
              ),
            ],
          ),
          if (showProcesses) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                const Spacer(flex: 2),
                for (final name in ['产率', '速度', '成本'])
                  Expanded(
                    child: RefugeText(
                      name,
                      style: _small(c),
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
            ),
            for (final proc in records(info['processes']))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Semantics(
                  label:
                      '${_label(c, "产率")} ${proc["yield"]}. ${_label(c, "速度")} ${proc["speed"]}. ${_label(c, "成本")} ${proc["cost"]}.',
                  child: Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: Text(
                          field(proc, 'name'),
                          style: TextStyle(fontSize: 13, color: cs.onSurface),
                        ),
                      ),
                      rating(proc['yield'], false),
                      rating(proc['speed'], false),
                      rating(proc['cost'], true),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
      tap: () => setState(() => showProcesses = !showProcesses),
    );
  }

  @override
  Widget build(BuildContext context) {
    final systems =
        (info['systems'] as List?)?.whereType<String>() ?? _systems.keys;
    return SecondaryPage(
      title: '矿物精炼',
      back: true,
      controller: scroll,
      searchLabel: '矿物、地点或设备',
      onQuery: search,
      slivers: [
        inset(
          RefugeSegments(
            labels: const ['矿物', '精炼厂', '设备'],
            value: tab,
            onChanged: (n) {
              tab = n;
              select();
            },
          ),
          top: 2,
        ),
        inset(
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (tab < 2)
                picker(
                  '星系',
                  _systemChoices(systems),
                  system,
                  (n) => system = n,
                ),
              if (tab == 0)
                picker('采矿方式', _miningMethods, method, (n) => method = n),
              if (tab == 2) ...[
                picker('设备类型', types, type, (n) {
                  type = n;
                  sort = 'name';
                }),
                if (type == 'lasers')
                  picker('排序', sorts, sort, (n) => sort = n),
              ],
            ],
          ),
          top: 6,
          bottom: 5,
        ),
        if (tab == 1) inset(processes(context), top: 0, bottom: 10),
        ...result(switch (tab) {
          0 => oreRow,
          1 => refinery,
          _ => equipment,
        }, cards: tab != 0),
      ],
    );
  }
}

class _OrePage extends StatefulWidget {
  const _OrePage(this.item, {this.system = '', this.method = ''});
  final RecordMap item;
  final String system, method;
  @override
  State<_OrePage> createState() => _OreState();
}

class _OreState extends _FieldState<_OrePage> with _SavedReference<_OrePage> {
  late String system = widget.system, method = widget.method;
  bool showAll = false;
  @override
  String get endpoint => 'mining.ore';
  @override
  String get libraryKind => 'minerals';
  @override
  RecordMap get parameters => {'id': widget.item['id']};

  @override
  void initState() {
    super.initState();
    unawaited(register(field(widget.item, 'id')));
  }

  // One set of measurements can apply to many moons. Do not combine different
  // mining methods or terrain, even when the rounded numbers look identical.
  List<RecordMap> groupSites(List<RecordMap> shown) {
    final matched = (widget.item['matched'] as List?)?.toSet() ?? const {};
    final groups = <Record, List<RecordMap>>{};
    for (final row in shown) {
      final key = (
        row['system'],
        row['method'],
        row['terrain'],
        row['min'],
        row['max'],
        row['weight'],
      );
      (groups[key] ??= []).add(row);
    }
    final ordered = [
      for (final sites in groups.values)
        {
          ...sites.first,
          'matches': sites.any((v) => matched.contains(v['alias'])),
          'sites': sites,
        },
    ];
    return [
      ...ordered.where((group) => group['matches'] == true),
      ...ordered.where((group) => group['matches'] != true),
    ];
  }

  Widget location(BuildContext c, RecordMap row) {
    final cs = prism.Theme.of(c).colorScheme;
    final matched = (widget.item['matched'] as List?)?.toSet() ?? const {};
    final detail = [
      _label(c, _systems[row['system']] ?? field(row, 'system')),
      _miningSiteCaption(c, row),
    ].join(' / ');
    final members = records(row['sites']);
    return Padding(
      padding: const EdgeInsets.fromLTRB(15, 13, 15, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(detail, style: _value(c, size: 14))),
              const SizedBox(width: 10),
              Flexible(child: _OreYield(row)),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 7,
            runSpacing: 0,
            children: [
              for (final place in members)
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: () => openPage(c, _SitePage(place)),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color:
                          (matched.contains(place['alias'])
                                  ? cs.primary
                                  : cs.onSurface)
                              .withValues(
                                alpha: matched.contains(place['alias'])
                                    ? .18
                                    : .065,
                              ),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      child: Text(
                        field(place, 'name'),
                        style: _value(c, size: 14, color: cs.primary),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget refinery(BuildContext c, RecordMap row) {
    final value = row['bonus'] as num;
    return DataRowItem(
      field(row, 'name'),
      subtitle: _systems[row['system']] ?? field(row, 'system'),
      trailing: _Tag(_percent(value), color: value > 0 ? _gain(c) : _risk(c)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context, cs = prism.Theme.of(c).colorScheme;
    final title = field(info, 'name', field(widget.item, 'name'));
    final key = field(info, 'originalName');
    final shops = records(info['goods']);
    final sites = records(info['locations']);
    final grades =
        (info['grades'] as List?)?.whereType<int>().toList() ?? const <int>[];
    final places = records(info['refineries']);
    final use = info['recipes'] as int? ?? 0;
    final shown = sites
        .where(
          (o) =>
              (system.isEmpty || o['system'] == system) &&
              (method.isEmpty || o['method'] == method),
        )
        .toList();
    final systems = _systemChoices(
      (info['systems'] as List?)?.whereType<String>() ?? [],
    );
    final methods = {
      '': _miningMethods['']!,
      for (final k
          in (info['methods'] as List?)?.whereType<String>() ?? <String>[])
        k: _miningMethods[k] ?? k,
    };
    final scans = [
      if (info['scan'] is num)
        _Stat('扫描信号', 'RS ${(info["scan"] as num).toInt()}'),
      if (info['ground'] is num)
        _Stat('地面信号', 'RS ${(info["ground"] as num).toInt()}'),
    ];
    final stats = [
      if (info['density'] is num) _Stat('密度', _count(info['density'])),
      if (info['instability'] is num)
        _Stat('不稳定性', _count(info['instability'])),
      if (info['resistance'] is num)
        _Stat('阻力', '${_count(info['resistance'])}%'),
    ];
    return SecondaryPage(
      title: title,
      back: true,
      controller: scroll,
      actions: saveActions,
      slivers: [
        if (feed.busy || feed.error != null)
          inset(
            RequestStatus(
              empty: true,
              busy: feed.busy,
              error: feed.error,
              onRetry: feed.relabel,
            ),
          ),
        if (info.isNotEmpty) ...[
          if (scans.isNotEmpty || stats.isNotEmpty)
            inset(
              _block(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != key) ...[
                      Text(key, style: _small(c)),
                      const SizedBox(height: 10),
                    ],
                    if (scans.isNotEmpty) _stats(scans),
                    if (scans.isNotEmpty && stats.isNotEmpty)
                      const SizedBox(height: 14),
                    if (stats.isNotEmpty) _stats(stats),
                    if (grades.isNotEmpty) ...[
                      const SizedBox(height: 13),
                      RefugeText('矿物品质', style: _small(c)),
                      const SizedBox(height: 7),
                      Wrap(
                        runSpacing: 6,
                        spacing: 6,
                        children: [
                          for (final grade in grades)
                            _Tag(
                              '$grade',
                              color: grade == 1000 ? _gain(c) : null,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (shops.isNotEmpty || use > 0)
            inset(
              DataGroup(
                children: [
                  for (final g in shops)
                    DataRowItem(
                      field(g, 'name'),
                      leading: Icon(
                        CupertinoIcons.chart_bar,
                        color: cs.primary,
                      ),
                      caption: g['sell'] is num
                          ? Text(
                              '${_label(c, '最高卖价')}  ${_auec(g["sell"], withUnit: true)} / SCU',
                              style: _small(c),
                            )
                          : null,
                      onTap: () => openPage(c, _CargoPage(g)),
                    ),
                  if (use > 0)
                    DataRowItem(
                      '使用此材料的蓝图',
                      leading: Icon(CupertinoIcons.hammer, color: cs.primary),
                      value: '$use',
                      onTap: () => openPage(c, _UsesPage(key, title)),
                    ),
                ],
              ),
            ),
          if (places.isNotEmpty) ...[
            inset(const SectionLabel('精炼产率加成')),
            inset(
              DataGroup(
                children: [
                  for (final row in places.take(showAll ? places.length : 3))
                    refinery(c, row),
                  if (places.length > 3)
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => setState(() => showAll = !showAll),
                      child: Text(
                        showAll
                            ? _label(c, '收起')
                            : '${_label(c, '全部精炼厂')}  ${places.length}',
                        style: const TextStyle(fontSize: 15),
                      ),
                    ),
                ],
              ),
              top: 0,
            ),
          ],
          if (sites.isNotEmpty) ...[
            inset(
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const SectionLabel('矿点'),
                  if (systems.length > 2)
                    _FilterButton(systems[system] ?? '全星系', () async {
                      final result = await _pick(c, '星系', systems, system);
                      if (mounted && result != null)
                        setState(() => system = result);
                    }, active: system.isNotEmpty),
                  if (methods.length > 2)
                    _FilterButton(methods[method] ?? '全部方式', () async {
                      final result = await _pick(c, '采矿方式', methods, method);
                      if (mounted && result != null)
                        setState(() => method = result);
                    }, active: method.isNotEmpty),
                ],
              ),
            ),
            inset(
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.centerRight,
                onPressed: () => notice(
                  context,
                  '矿点数据',
                  _label(
                    context,
                    '上方是单块矿石的含量范围。蓝色数值是该地点同一采矿方式下，含此矿物的岩石类型占比，按区域权重计算。',
                  ),
                ),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  children: [
                    RefugeText('矿物含量', style: _small(c)),
                    RefugeText(
                      '含矿矿型占比',
                      style: _small(c).copyWith(color: cs.primary),
                    ),
                    Icon(
                      CupertinoIcons.info_circle,
                      size: 16,
                      color: cs.primary,
                    ),
                  ],
                ),
              ),
              top: 0,
            ),
            if (shown.isEmpty)
              inset(
                _FieldMessage(
                  '当前条件下没有矿点',
                  action: '清除筛选',
                  retry: () => setState(() {
                    method = '';
                    system = '';
                  }),
                ),
              ),
            _groupSliver(groupSites(shown), location),
          ],
        ],
      ],
    );
  }
}

class _UsesPage extends StatefulWidget {
  const _UsesPage(this.id, this.title);
  final String id, title;
  @override
  State<_UsesPage> createState() => _UsesState();
}

class _UsesState extends _FieldState<_UsesPage> {
  @override
  String get endpoint => 'mining.recipes';
  @override
  RecordMap get parameters => {'id': widget.id};
  @override
  Widget build(BuildContext context) => SecondaryPage(
    title: widget.title,
    back: true,
    controller: scroll,
    onQuery: search,
    searchLabel: '搜索蓝图',
    slivers: [
      inset(SectionLabel('${_label(context, "使用此材料的蓝图")}  ${feed.total}')),
      ...result(
        (c, plan) => _ReferenceTile({
          ...plan,
          'subtitle': _label(c, _blueprintCategory(field(plan, 'subtitle'))),
        }, onTap: () => _openReference(c, plan)),
      ),
    ],
  );
}

/// Commodity symbols remain legible offline and match the market search codes.
class _OreCode extends StatelessWidget {
  const _OreCode(this.item);
  final RecordMap item;
  @override
  Widget build(BuildContext context) {
    final theme = prism.Theme.of(context);
    final code = field(item, 'code');
    final dark = theme.brightness == Brightness.dark;
    final color = switch (code) {
      'GOLD' ||
      'COPP' ||
      'HEPH' ||
      'BORA' ||
      'TUNG' ||
      'AGRI' => dark ? const Color(0xffffc889) : const Color(0xff864003),
      'HADA' ||
      'GLAC' ||
      'FEYN' ||
      'APHO' ||
      'SADA' ||
      'CARI' ||
      'JANA' ||
      'TERA' => dark ? const Color(0xffceb7fb) : const Color(0xff674697),
      'DOLI' ||
      'BERY' ||
      'BEXA' ||
      'LARA' ||
      'QUAN' ||
      'JACL' ||
      'SILI' => _gain(context),
      _ => theme.colorScheme.primary,
    };
    return SizedBox.square(
      dimension: 44,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          color: color.withValues(alpha: dark ? .13 : .09),
        ),
        child: code.isEmpty
            ? Icon(CupertinoIcons.hexagon, color: color, size: 19)
            : Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      code,
                      style: _value(context, size: 12, color: color),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

String _miningSiteCaption(BuildContext c, RecordMap row) {
  final surface = field(row, 'terrain');
  return [
    _label(c, _miningMethods[row['method']] ?? field(row, 'method')),
    if (surface.isNotEmpty) _label(c, _surfaces[surface] ?? surface),
  ].join(' / ');
}

class _OreYield extends StatelessWidget {
  const _OreYield(this.row);
  final RecordMap row;
  @override
  Widget build(BuildContext context) {
    final maximum = _count(row['max']), minimum = _count(row['min']);
    final color = prism.Theme.of(context).colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            minimum == maximum ? '$maximum%' : '$minimum–$maximum%',
            style: _value(context, size: 15),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '${_count(row["weight"])}%',
          style: _small(context).copyWith(color: color),
        ),
      ],
    );
  }
}

class _SitePage extends StatefulWidget {
  const _SitePage(this.place);
  final RecordMap place;
  @override
  State<_SitePage> createState() => _SiteState();
}

class _SiteState extends _FieldState<_SitePage> {
  late String method = field(widget.place, 'method');
  @override
  String get endpoint => 'mining.list';
  @override
  RecordMap get parameters => {
    'place': widget.place['alias'],
    'system': widget.place['system'],
    'method': method,
  };
  List<String> methods = [];
  @override
  void changed() {
    if (info['methods'] is List)
      methods = (info['methods'] as List).whereType<String>().toList();
    super.changed();
  }

  @override
  Widget build(BuildContext context) {
    final place = widget.place, c = context;
    final system = field(place, 'system');
    final cs = prism.Theme.of(context).colorScheme;
    final choices = {
      '': _miningMethods['']!,
      for (final k in methods) k: _miningMethods[k] ?? k,
    };
    return SecondaryPage(
      title: field(info, 'name', field(place, 'name')),
      controller: scroll,
      back: true,
      slivers: [
        inset(
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Tag(_systems[system] ?? system),
              if (methods.length > 1)
                _FilterButton(choices[method] ?? _miningMethods['']!, () async {
                  final next = await _pick(context, '采矿方式', choices, method);
                  if (mounted && next != null && next != method) {
                    method = next;
                    select();
                  }
                }, active: method.isNotEmpty)
              else if (method.isNotEmpty)
                _Tag(_miningMethods[method] ?? method),
            ],
          ),
        ),
        inset(
          Wrap(
            spacing: 12,
            alignment: WrapAlignment.end,
            children: [
              RefugeText('矿物含量', style: _small(c)),
              RefugeText(
                '含矿矿型占比',
                style: _small(c).copyWith(color: cs.primary),
              ),
            ],
          ),
          top: 3,
          bottom: 10,
        ),
        ...result(
          (context, row) => CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
            onPressed: () => openPage(
              c,
              _OrePage(
                {
                  ...row,
                  'matched': [place['alias']],
                },
                method: field(row, 'method'),
                system: system,
              ),
            ),
            child: Row(
              children: [
                _OreCode(row),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(field(row, 'name'), style: _value(c, size: 15)),
                      const SizedBox(height: 4),
                      Text(_miningSiteCaption(c, row), style: _small(c)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(flex: 2, child: _OreYield(row)),
                const SizedBox(width: 6),
                Icon(
                  CupertinoIcons.chevron_forward,
                  size: 14,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ),
          insetBy: 72,
        ),
      ],
    );
  }
}
