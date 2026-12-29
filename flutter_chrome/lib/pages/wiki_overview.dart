part of 'secondary_pages.dart';

Color _modelPaint(RecordMap visuals) {
  if (visuals['modelId'] == 315) return const Color(0xff505862);
  return switch (field(visuals, 'manufacturer').toUpperCase()) {
    'ORIG' => const Color(0xffeee8d9),
    'ARGO' => const Color(0xffdd8037),
    'DRAK' => const Color(0xffae9e82),
    'CRUS' => const Color(0xffb8d5f5),
    'ANVL' => const Color(0xffa0b39e),
    _ => const Color(0xff93abc9),
  };
}

Widget _modelButton(
  BuildContext c, {
  required VoidCallback onOpen,
  required bool waiting,
  required bool retry,
}) {
  return CupertinoButton(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    onPressed: onOpen,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (waiting)
          const CupertinoActivityIndicator(radius: 9)
        else
          Icon(
            retry ? CupertinoIcons.refresh : CupertinoIcons.cube,
            size: 18,
            color: prism.Theme.of(c).colorScheme.primary,
          ),
        const SizedBox(width: 4),
        RefugeText(
          '3D',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: prism.Theme.of(c).colorScheme.primary,
            fontSize: 15,
          ),
        ),
      ],
    ),
  );
}

class _ExpandableProse extends StatefulWidget {
  const _ExpandableProse(this.text);
  final String text;
  @override
  State<_ExpandableProse> createState() => _ProseState();
}

class _ProseState extends State<_ExpandableProse> {
  bool expanded = false;
  @override
  Widget build(BuildContext c) {
    final long = widget.text.length > 120;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RefugeText(
          widget.text,
          maxLines: long && !expanded ? 4 : null,
          overflow: long && !expanded
              ? TextOverflow.ellipsis
              : TextOverflow.visible,
          style: TextStyle(
            height: 1.48,
            fontSize: 15,
            color: prism.Theme.of(c).colorScheme.onSurfaceVariant,
          ),
        ),
        if (long)
          CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => setState(() => expanded = !expanded),
            child: RefugeText(
              expanded ? '收起' : '展开介绍',
              style: const TextStyle(fontSize: 15),
            ),
          ),
      ],
    );
  }
}

List<RecordMap> _keyStats(RecordMap data) {
  final map = <String, RecordMap>{
    for (final g in records(data['sections']))
      for (final r in records(g['rows']))
        if (field(r, 'value').isNotEmpty && field(r, 'value') != '—')
          field(r, 'label'): r,
  };
  final names = data['category'] == 'VEHICLES'
      ? [
          '船体生命',
          '护盾容量',
          '装甲生命',
          '爆发 DPS',
          'SCM 速度',
          '最大航速',
          '货舱容量',
          '最高速度',
          '最大船员',
        ]
      : [
          '单发伤害',
          '爆发 DPS',
          '射速',
          '射程',
          '有效射程',
          '护盾容量',
          '护盾回复',
          '护盾恢复',
          '冷却能力',
          '冷却速率',
          '供电',
          '发电量',
          '散热',
          '量子速度',
          '量子燃耗',
          '瞄准辅助上限',
          '弹丸速度',
          if (field(data, 'rating').isNotEmpty) '组件生命值',
          if (field(data, 'rating').isEmpty) '等级',
          if (field(data, 'rating').isEmpty) '尺寸',
        ];
  return names.where(map.containsKey).take(4).map((k) => map[k]!).toList();
}

List<RecordMap> _remainingFacts(RecordMap data) {
  final stats = _keyStats(data).map((v) => field(v, 'label')).toSet();
  return [
    for (final section in records(data['sections']))
      {
        ...section,
        'rows': records(
          section['rows'],
        ).where((r) => !stats.contains(field(r, 'label'))).toList(),
      },
  ];
}

List<Widget> _wikiOverview(
  BuildContext c,
  RecordMap data, {
  bool hideStats = false,
}) {
  final stats = _keyStats(data);
  final cs = prism.Theme.of(c).colorScheme;
  final variants = records(data['variants']);
  final equipment = records(data['factoryEquipment']);
  final stock = records(data['stockShips']);
  final offers = records(data['offers']);
  Widget tile(RecordMap row, int i) {
    final color = [
      cs.primary,
      const Color(0xff27b484),
      const Color(0xffdc963c),
      const Color(0xff8d85ed),
    ][i % 4];
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  height: 12,
                  width: 3,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: RefugeText(
                    field(row, 'label'),
                    style: TextStyle(
                      fontSize: 13,
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: RefugeText(
                field(row, 'value'),
                style: TextStyle(
                  color: cs.onSurface,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  final columns =
      MediaQuery.textScalerOf(c).scale(16) > 21 ||
          MediaQuery.sizeOf(c).width < 330
      ? 1
      : 2;
  return [
    if (variants.isNotEmpty) ...[
      inset(const SectionLabel('舰船版本')),
      inset(_RelatedRows(rows: variants, kind: 'variant'), top: 2),
    ],
    if (data['charts'] case final RecordMap info) ..._shipCharts(c, info),
    if (!hideStats && stats.isNotEmpty)
      inset(
        DataGroup(
          children: [
            for (int i = 0; i < stats.length; i += columns)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (int j = i; j < math.min(i + columns, stats.length); j++)
                    tile(stats[j], j),
                ],
              ),
          ],
        ),
        top: 14,
      ),
    if (data['armor'] case final RecordMap profile)
      inset(
        ArmorPanel(profile, key: ValueKey((data['id'], profile['version']))),
        top: 14,
      ),
    if (equipment.isNotEmpty) ...[
      inset(const SectionLabel('原厂配置')),
      inset(_RelatedRows(rows: equipment, kind: 'equipment'), top: 2),
    ],
    if (stock.isNotEmpty) ...[
      inset(const SectionLabel('原厂搭载舰船')),
      inset(_RelatedRows(rows: stock, kind: 'ships'), top: 2),
    ],
    for (final paint in [false, true])
      if (offers.any((r) => r['paint'] == paint)) ...[
        inset(SectionLabel(paint ? '适用涂装' : '在售商品')),
        inset(
          _RelatedRows(
            rows: offers.where((r) => r['paint'] == paint).toList(),
            kind: 'store',
          ),
          top: 2,
        ),
      ],
  ];
}

class _RelatedRows extends StatefulWidget {
  const _RelatedRows({required this.rows, required this.kind});
  final List<RecordMap> rows;
  final String kind;
  @override
  State<_RelatedRows> createState() => _RelatedRowsState();
}

class _RelatedRowsState extends State<_RelatedRows> {
  bool expanded = false;
  final openMakers = <String>{};
  @override
  Widget build(BuildContext c) {
    final cs = prism.Theme.of(c).colorScheme;
    final part = widget.kind == 'equipment', store = widget.kind == 'store';
    final rows = widget.rows;
    if (widget.kind == 'ships') {
      final groups = <String, List<RecordMap>>{};
      for (final row in rows) {
        (groups[field(row, 'manufacturer', '未知')] ??= []).add(row);
      }
      return DataGroup(
        children: [
          for (final group in groups.entries) ...[
            Semantics(
              expanded: openMakers.contains(group.key),
              child: DataRowItem(
                group.key,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RefugeText(
                      '${group.value.length}',
                      style: TextStyle(
                        color: cs.onSurfaceVariant,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      openMakers.contains(group.key)
                          ? CupertinoIcons.chevron_down
                          : CupertinoIcons.chevron_right,
                      size: 15,
                      color: cs.primary,
                    ),
                  ],
                ),
                onTap: () => setState(() {
                  if (!openMakers.add(group.key)) openMakers.remove(group.key);
                }),
              ),
            ),
            if (openMakers.contains(group.key))
              _RelatedRows(rows: group.value, kind: 'fleet'),
          ],
        ],
      );
    }
    final limit = widget.kind == 'fleet'
        ? rows.length
        : part
        ? 5
        : 3;
    final illustrated =
        !part && rows.any((r) => field(r, 'imageUrl').isNotEmpty);
    return DataGroup(
      dividerInset: illustrated ? 94 : 16,
      children: [
        for (final row in rows.take(expanded ? rows.length : limit))
          DataRowItem(
            field(row, 'name'),
            illustrated: illustrated,
            leading: part
                ? Container(
                    width: 42,
                    height: 39,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: .11),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: RefugeText(
                      row['size'] != null ? 'S${row['size']}' : '—',
                      style: TextStyle(
                        fontSize: 14,
                        color: cs.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                : illustrated
                ? _OfferPreview(field(row, 'imageUrl'))
                : null,
            subtitle: part
                ? [
                    interfaceLabel(c, field(row, 'group')),
                    field(row, 'rating'),
                  ].where((v) => v.isNotEmpty).join('  ')
                : widget.kind == 'fleet'
                ? null
                : field(row, 'manufacturer'),
            value: part ? '×${row['count']}' : field(row, 'price'),
            trailing: row['selected'] == true
                ? Icon(CupertinoIcons.check_mark, color: cs.primary)
                : null,
            onTap: row['selected'] == true || field(row, 'id').isEmpty
                ? null
                : () {
                    if (store) {
                      openCatalogProduct(c, field(row, 'id'));
                      return;
                    }
                    openPage(
                      c,
                      RecordDetailPage(
                        kind: 'terminal',
                        id: field(row, 'id'),
                        title: field(row, 'name'),
                        seed: {
                          ...row,
                          'title': field(row, 'name'),
                          if (!part) 'category': 'VEHICLES',
                        },
                      ),
                    );
                  },
          ),
        if (rows.length > limit)
          CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => setState(() => expanded = !expanded),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                RefugeText(
                  expanded ? '收起' : '查看全部',
                  style: const TextStyle(fontSize: 15),
                ),
                if (!expanded)
                  RefugeText(
                    '  ${rows.length}',
                    style: const TextStyle(fontSize: 15),
                  ),
                const SizedBox(width: 6),
                Icon(
                  expanded
                      ? CupertinoIcons.chevron_up
                      : CupertinoIcons.chevron_down,
                  size: 14,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _OfferPreview extends StatelessWidget {
  const _OfferPreview(this.url);
  final String url;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: cs.surfaceContainerHigh,
      child: Center(
        child: Icon(CupertinoIcons.cube, size: 20, color: cs.onSurfaceVariant),
      ),
    );
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(9),
      child: SizedBox(
        width: 66,
        height: 44,
        child: url.isEmpty
            ? placeholder
            : networkPhoto(
                url,
                fit: BoxFit.cover,
                cacheWidth: (MediaQuery.devicePixelRatioOf(context) * 84)
                    .ceil(),
                placeholder: placeholder,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}
