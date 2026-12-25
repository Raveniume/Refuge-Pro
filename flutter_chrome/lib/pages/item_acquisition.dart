part of 'secondary_pages.dart';

Widget _partThumb(
  String uri, {
  double size = 44,
  IconData icon = CupertinoIcons.cube,
}) {
  return SizedBox.square(
    dimension: size,
    child: ClipRSuperellipse(
      borderRadius: BorderRadius.circular(9),
      child: networkPhoto(
        uri,
        width: size,
        height: size,
        fit: BoxFit.contain,
        cacheWidth: (size * 3).round(),
        errorBuilder: (_, e, st) =>
            Icon(icon, size: 21, color: CupertinoColors.secondaryLabel),
      ),
    ),
  );
}

class _SideThumbnail extends StatefulWidget {
  const _SideThumbnail({super.key, required this.row});
  final RecordMap row;
  @override
  State<_SideThumbnail> createState() => _SideThumbnailState();
}

class _SideThumbnailState extends State<_SideThumbnail> {
  late final Future<Uint8List?> view = appCall<Uint8List?>(
    'terminal.weaponPreview',
    {'id': widget.row['id']},
  );
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: view,
    builder: (context, snap) {
      if (snap.data != null)
        return Image.memory(snap.data!, fit: BoxFit.contain, cacheWidth: 270);
      if (snap.connectionState != ConnectionState.done)
        return const SizedBox.shrink();
      return _partThumb(field(widget.row, 'imageUrl'));
    },
  );
}

class _PaintStrip extends StatelessWidget {
  const _PaintStrip(this.rows, this.select);
  final List<RecordMap> rows;
  final ValueChanged<RecordMap> select;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    return SizedBox(
      height: 82,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: rows.length,
        separatorBuilder: (_, index) => const SizedBox(width: 8),
        itemBuilder: (_, index) {
          final row = rows[index], active = row['selected'] == true;
          final name = field(row, 'name');
          final paint =
              RegExp('[“"「]([^”"」]+)[”"」]').firstMatch(name)?.group(1) ?? name;
          return Semantics(
            selected: active,
            button: true,
            label: name,
            child: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: active ? null : () => select(row),
              child: Container(
                width: 99,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                decoration: BoxDecoration(
                  color: active
                      ? cs.primary.withValues(alpha: .12)
                      : cs.surface,
                  border: Border.all(
                    width: 1.2,
                    color: active ? cs.primary : cs.outlineVariant,
                  ),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 88,
                      height: 44,
                      child: row['rendered'] == true
                          ? _SideThumbnail(key: ValueKey(row['id']), row: row)
                          : networkPhoto(
                              field(row, 'imageUrl'),
                              fit: BoxFit.contain,
                              cacheWidth: 260,
                              errorBuilder: (_, e, s) => Icon(
                                CupertinoIcons.paintbrush,
                                color: cs.onSurfaceVariant,
                                size: 19,
                              ),
                            ),
                    ),
                    const SizedBox(height: 4),
                    Flexible(
                      child: Text(
                        paint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: active ? cs.primary : cs.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _WeaponPerformance extends StatelessWidget {
  const _WeaponPerformance({required this.data, this.curve});
  final RecordMap data;
  final List<double>? curve;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final points = curve;
    final stats = _keyStats(data);
    final dps = (data['weaponView'] as RecordMap?)?['dps'] as num?;
    String fmt(num n) => n.toStringAsFixed(
      n == n.round()
          ? 0
          : (n * 10).round() == n * 10
          ? 1
          : 2,
    );
    final fields = <String, String>{
      if (dps != null && !stats.any((v) => field(v, 'label').contains('DPS')))
        'DPS': fmt(dps),
      for (final v in stats)
        if (points == null ||
            field(v, 'label') != '单发伤害' ||
            double.tryParse(field(v, 'value').replaceAll(',', '')) != points[0])
          field(v, 'label'): field(v, 'value'),
    };
    if (points == null && fields.isEmpty) return const SizedBox.shrink();
    Widget stat(
      String label,
      String value, {
      bool end = false,
      bool large = false,
    }) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: end
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontSize: large ? 22 : 16,
              fontWeight: FontWeight.w600,
              color: cs.onSurface,
            ),
          ),
        ),
      ],
    );
    return DataGroup(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(15, 13, 15, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (points != null) ...[
                Row(
                  children: [
                    const Expanded(
                      child: RefugeText(
                        '伤害衰减',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '−${((1 - points[2] / points.first) * 100).toStringAsFixed(1)}%',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: cs.primary,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Row(
                  children: [
                    Expanded(
                      child: stat(
                        '${interfaceLabel(context, '单发伤害')}   0–${fmt(points[1])} m',
                        fmt(points.first),
                        large: true,
                      ),
                    ),
                    Expanded(
                      child: stat(
                        '≥ ${fmt(points[3])} m',
                        fmt(points[2]),
                        large: true,
                        end: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                TweenAnimationBuilder<double>(
                  key: ValueKey(data['id']),
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 850),
                  curve: const Cubic(.30, .04, .18, 1),
                  builder: (context, progress, _) => SizedBox(
                    height: 73,
                    child: CustomPaint(
                      painter: _FalloffPainter(
                        points,
                        cs.primary,
                        cs.outlineVariant,
                        progress,
                      ),
                    ),
                  ),
                ),
                if (fields.isNotEmpty) const SizedBox(height: 12),
              ],
              LayoutBuilder(
                builder: (context, b) {
                  final columns =
                      MediaQuery.textScalerOf(context).scale(15) > 19 ||
                          b.maxWidth < 264
                      ? 2
                      : fields.length == 3
                      ? 3
                      : fields.length == 4
                      ? 4
                      : 2;
                  return Wrap(
                    runSpacing: 10,
                    children: [
                      for (final field in fields.entries)
                        SizedBox(
                          width: b.maxWidth / columns,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: stat(
                              interfaceLabel(context, field.key),
                              field.value,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FalloffPainter extends CustomPainter {
  const _FalloffPainter(this.points, this.tint, this.track, this.progress);
  final double progress;
  final List<double> points;
  final Color tint, track;
  @override
  void paint(Canvas canvas, Size size) {
    final bottom = size.height - 1, span = bottom - 8;
    final x2 = size.width * .86, x1 = x2 * points[1] / points[3];
    final y2 = 6 + span * (1 - points[2] / points[0]);
    final grid = Paint()
      ..color = track
      ..strokeWidth = .7;
    for (final y in [6.0, 6 + span / 2, bottom]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (final x in [x1, x2]) {
      canvas.drawLine(Offset(x, 6), Offset(x, bottom), grid);
    }
    if (progress <= 0 || size.isEmpty) return;
    // Reveal only the traced arc. Axes, grid and typography never move.
    final path = Path()
      ..moveTo(size.width, y2)
      ..lineTo(x2, y2)
      ..lineTo(x1, 6)
      ..lineTo(0, 6);
    final metric = path.computeMetrics().first;
    final distance = metric.length * progress;
    final head =
        metric.getTangentForOffset(distance)?.position ?? const Offset(0, 6);
    final line = metric.extractPath(0, distance);
    final fill = Path.from(line)
      ..lineTo(head.dx, bottom)
      ..lineTo(size.width, bottom)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, bottom), [
          tint.withValues(alpha: .28),
          tint.withValues(alpha: .015),
        ]),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = tint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round,
    );
    for (final dot in [Offset(x1, 6), Offset(x2, y2)]) {
      if (dot.dx >= head.dx) canvas.drawCircle(dot, 3.5, Paint()..color = tint);
    }
    if (progress < 1) {
      final f = math.min(1.0, (1 - progress) * 12);
      canvas.drawCircle(
        head,
        8 * f,
        Paint()..color = tint.withValues(alpha: .16),
      );
      canvas.drawCircle(head, 4 * f, Paint()..color = tint);
    }
  }

  @override
  bool shouldRepaint(_FalloffPainter old) =>
      progress != old.progress ||
      old.points != points ||
      old.tint != tint ||
      old.track != track;
}

class _LocationsPage extends StatefulWidget {
  const _LocationsPage(this.label, this.rows);
  final String label;
  final List<RecordMap> rows;
  @override
  State<_LocationsPage> createState() => _LocationsState();
}

class _LocationsState extends State<_LocationsPage> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final rows = widget.rows
        .where((r) => field(r, 'label').toLowerCase().contains(query))
        .toList();
    return SecondaryPage(
      title: widget.label,
      back: true,
      searchLabel: '搜索地点',
      onQuery: (q) => setState(() => query = q.trim().toLowerCase()),
      slivers: [
        if (rows.isEmpty) inset(const SectionLabel('暂无结果')),
        SliverList.builder(
          itemCount: rows.length,
          itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _locationRow(rows[i]),
          ),
        ),
      ],
    );
  }
}

Widget _locationRow(RecordMap row) {
  final bits = field(row, 'label').split('\n');
  return DataRowItem(
    bits.first,
    subtitle: bits.length > 1 ? bits.last : null,
    value: field(row, 'value'),
  );
}

List<Widget> _acquisition(BuildContext context, List<RecordMap> groups) => [
  for (final group in groups)
    if (records(group['rows']).isNotEmpty) ...[
      inset(SectionLabel(field(group, 'title'))),
      inset(
        DataGroup(
          children: [
            for (final row in records(group['rows']).take(4)) _locationRow(row),
            if (records(group['rows']).length > 4)
              DataRowItem(
                '查看全部',
                value: records(group['rows']).length.toString(),
                onTap: () => openPage(
                  context,
                  _LocationsPage(field(group, 'title'), records(group['rows'])),
                ),
              ),
          ],
        ),
        top: 2,
      ),
    ],
];
