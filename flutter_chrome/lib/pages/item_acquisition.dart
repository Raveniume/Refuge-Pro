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

class _InventoryPhoto extends StatelessWidget {
  const _InventoryPhoto(this.row, {required this.pixels});
  final RecordMap row;
  final int pixels;
  @override
  Widget build(BuildContext context) {
    final key = field(row, 'photo');
    Widget remote() => networkPhoto(
      field(row, 'imageUrl'),
      fit: BoxFit.contain,
      cacheWidth: pixels,
      placeholder: const PhotoLoading(),
      errorBuilder: (_, _, _) => const Icon(
        CupertinoIcons.photo,
        color: CupertinoColors.secondaryLabel,
      ),
    );
    if (key.isEmpty) return remote();
    return Image.asset(
      'assets/inventory/$key.webp',
      fit: BoxFit.contain,
      cacheWidth: math.min(512, pixels),
      filterQuality: FilterQuality.high,
      frameBuilder: (_, child, frame, sync) =>
          sync || frame != null ? child : const PhotoLoading(),
      errorBuilder: (_, _, _) => remote(),
    );
  }
}

class _PaintStrip extends StatelessWidget {
  const _PaintStrip(this.rows);
  final List<RecordMap> rows;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    return SizedBox(
      height: 108,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: rows.length,
        separatorBuilder: (_, index) => const SizedBox(width: 8),
        itemBuilder: (_, index) {
          final row = rows[index];
          final name = field(row, 'name');
          final craft = records(row["plans"]).isNotEmpty;
          final paint =
              RegExp('[“"「]([^”"」]+)[”"」]').firstMatch(name)?.group(1) ?? name;
          return Semantics(
            button: true,
            label: craft ? "$name, ${interfaceLabel(context, '制造蓝图')}" : name,
            excludeSemantics: true,
            child: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () =>
                  _fullScreen(context, _FinishPreview(rows, index)),
              child: Container(
                width: 110,
                padding: const EdgeInsets.fromLTRB(7, 5, 7, 7),
                decoration: BoxDecoration(
                  color: cs.surface,
                  border: Border.all(
                    color: craft
                        ? CupertinoColors.systemGreen.resolveFrom(context)
                        : const Color(0x00000000),
                    width: 1.5,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: SizedBox.expand(
                        child: _InventoryPhoto(row, pixels: 260),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      paint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: cs.onSurface,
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

class _FinishPreview extends StatefulWidget {
  const _FinishPreview(this.rows, this.start);
  final List<RecordMap> rows;
  final int start;
  @override
  State<_FinishPreview> createState() => _FinishPreviewState();
}

class _FinishPreviewState extends State<_FinishPreview> {
  late int index = widget.start;
  late final pages = PageController(initialPage: index);
  bool zoomed = false;
  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    return SafeArea(
      child: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: pages,
              physics: zoomed ? const NeverScrollableScrollPhysics() : null,
              itemCount: rows.length,
              onPageChanged: (i) => setState(() => index = i),
              itemBuilder: (c, i) => _ZoomPhoto(rows[i], (value) {
                if (i == index && value != zoomed)
                  setState(() => zoomed = value);
              }),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 5, 20, 9),
            child: Text(
              field(rows[index], 'name'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: CupertinoColors.white,
              ),
            ),
          ),
          for (final plan in records(rows[index]['plans']))
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              onPressed: () => openPage(
                context,
                RecordDetailPage(
                  kind: 'blueprints',
                  id: field(plan, 'id'),
                  title: field(plan, 'name'),
                  seed: plan,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(CupertinoIcons.hammer, size: 17),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      records(rows[index]['plans']).length == 1
                          ? interfaceLabel(context, '制造蓝图')
                          : field(plan, 'name'),
                    ),
                  ),
                  const Icon(CupertinoIcons.chevron_forward, size: 15),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              '${index + 1} / ${rows.length}',
              style: const TextStyle(fontSize: 13, color: Color(0xffb9bec5)),
            ),
          ),
        ],
      ),
    );
  }
}

class _ZoomPhoto extends StatefulWidget {
  const _ZoomPhoto(this.row, this.onZoom);
  final RecordMap row;
  final ValueChanged<bool> onZoom;
  @override
  State<_ZoomPhoto> createState() => _ZoomPhotoState();
}

class _ZoomPhotoState extends State<_ZoomPhoto> {
  final transform = TransformationController();
  bool zoomed = false;
  @override
  void dispose() {
    transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: RadialGradient(
        radius: .94,
        colors: [Color(0xff28323f), Color(0xff0e131a), Color(0xff000000)],
      ),
    ),
    child: InteractiveViewer(
      transformationController: transform,
      minScale: 1,
      maxScale: 4,
      panEnabled: zoomed,
      onInteractionEnd: (_) {
        final enlarged = transform.value.getMaxScaleOnAxis() > 1.01;
        if (enlarged != zoomed) {
          setState(() => zoomed = enlarged);
          widget.onZoom(enlarged);
        }
      },
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: _InventoryPhoto(widget.row, pixels: 1120),
      ),
    ),
  );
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
  const _FalloffPainter(
    this.points,
    this.tint,
    this.track,
    this.progress, {
    this.cursor,
    this.endFraction = .86,
  });
  final double? cursor;
  final double endFraction;
  final double progress;
  final List<double> points;
  final Color tint, track;
  @override
  void paint(Canvas canvas, Size size) {
    final bottom = size.height - 1, span = bottom - 8;
    final x2 = size.width * endFraction, x1 = x2 * points[1] / points[3];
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
    // Mark the scale break on rifles whose constant tail is compressed.
    if (endFraction == .80) {
      final mark = Paint()
        ..color = tint.withValues(alpha: .7)
        ..strokeWidth = 1.3;
      for (final dx in [-2.0, 2.0]) {
        final x = size.width * .9 + dx;
        canvas.drawLine(
          Offset(x - 2, bottom + 3),
          Offset(x + 2, bottom - 5),
          mark,
        );
      }
    }
    if (progress <= 0 || size.isEmpty) return;
    // Reveal only the traced arc. Axes, grid and typography never move.
    final path = Path()
      ..moveTo(0, 6)
      ..lineTo(x1, 6)
      ..lineTo(x2, y2)
      ..lineTo(size.width, y2);
    final metric = path.computeMetrics().first;
    final distance = metric.length * progress;
    final head =
        metric.getTangentForOffset(distance)?.position ?? const Offset(0, 6);
    final line = metric.extractPath(0, distance);
    final fill = Path.from(line)
      ..lineTo(head.dx, bottom)
      ..lineTo(0, bottom)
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
      if (dot.dx <= head.dx) canvas.drawCircle(dot, 3.5, Paint()..color = tint);
    }
    if (cursor != null && progress >= 1) {
      final x = size.width * cursor!;
      final y =
          6 + (y2 - 6) * ((x - x1) / math.max(.0001, x2 - x1)).clamp(0, 1);
      canvas.drawLine(
        Offset(x, y),
        Offset(x, bottom),
        Paint()
          ..color = tint.withValues(alpha: .65)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(Offset(x, y), 5, Paint()..color = tint);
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
      cursor != old.cursor ||
      endFraction != old.endFraction ||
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
