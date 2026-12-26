part of 'secondary_pages.dart';

class _Ballistics extends StatefulWidget {
  const _Ballistics({super.key, required this.modes});
  final List<RecordMap> modes;
  @override
  State<_Ballistics> createState() => _BallisticsState();
}

class _BallisticsState extends State<_Ballistics> {
  int current = 0;
  double distance = 0;
  HitRegion region = HitRegion.torso;
  bool fullRange = false;
  ArmorPreset armor = ArmorPreset.medium;
  String fmt(num v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final en = Localizations.maybeLocaleOf(context)?.languageCode == 'en';
    String tr(String cn, String english) => en ? english : cn;
    final modes = widget.modes.map(FireMode.new).toList();
    final selected = math.min(current, modes.length - 1);
    final mode = modes[selected];
    final next = selected + 1 < modes.length ? modes[selected + 1] : null;
    final cap = mode.reach > 0
        ? mode.reach
        : mode.falloff
        ? mode.curve.last
        : 1.0;
    final focus = mode.falloff
        ? math.min(cap, (mode.curve.last * 1.2).ceilToDouble())
        : cap;
    final extent = fullRange ? cap : focus;
    final meters = math.min(distance, extent);
    final estimate = mode.estimate(
      100,
      meters,
      next: next,
      armor: armor,
      region: region,
    );
    final factor = armor.multiplier * region.multiplier;
    final seconds = estimate.seconds;
    final shots = estimate.shots;
    String label(FireMode m) => switch (m.kind) {
      'alternating' => tr('实弹 / 激光交替', 'Ballistic / laser'),
      'standard' => tr('射击', 'Fire'),
      'beam' => tr('光束', 'Beam'),
      'charge' => tr('蓄力', 'Charged'),
      'discharge' => tr('热能射击', 'Discharge'),
      'burst' => tr('${m.count} 连发', '${m.count}-shot'),
      'single' => m.pellets > 1 ? tr('霰弹', 'Buckshot') : tr('单发', 'Single'),
      _ =>
        modes.where((v) => v.kind == 'rapid').length > 1
            ? '${fmt(m.rate)} RPM'
            : tr('全自动', 'Auto'),
    };
    final caption = TextStyle(
      color: cs.onSurfaceVariant,
      fontSize: 12,
      height: 1.25,
    );
    Widget metric(String name, String value, {bool accent = false}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: caption),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontFeatures: const [ui.FontFeature.tabularFigures()],
                fontSize: 19,
                fontWeight: FontWeight.w600,
                color: accent ? cs.primary : cs.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
    final accent = cs.primary;
    final alt = mode.alternate;
    final description = mode.switchAt > 0 && next != null
        ? tr(
            '第 ${mode.switchAt} 发后切换为${label(next)}',
            '${label(next)} after ${mode.switchAt} shots',
          )
        : mode.heatCost > 0
        ? tr(
            '每发消耗 ${fmt(mode.heatCost)}% 热量',
            '${fmt(mode.heatCost)}% heat per shot',
          )
        : mode.threshold > 0
        ? tr(
            '启动热量 ${fmt(mode.threshold)}%',
            'Starts at ${fmt(mode.threshold)}% heat',
          )
        : mode.pause > 0
        ? tr('组间隔 ${fmt(mode.pause)} s', 'Burst delay ${fmt(mode.pause)} s')
        : mode.pellets > 1
        ? tr('每发 ${mode.pellets} 枚弹丸', '${mode.pellets} pellets')
        : '';
    final time = seconds != null
        ? '${(seconds * 1000).round()} ms'
        : estimate.damage <= 0
        ? tr('超出射程', 'Out of range')
        : mode.switchAt > 0 && next != null && meters > next.reach
        ? tr('光束超距', 'Beyond beam')
        : mode.heatCost > 0 || mode.heat > 0
        ? tr('需散热', 'Heat limit')
        : tr('需换弹', 'Reload');
    final points = mode.falloff
        ? mode.curve
        : [mode.damage, 0.0, mode.damage, cap];
    final damage = estimate.damage;
    final hitLabel = alt != null
        ? '${fmt(damage)} / ${fmt(alt.at(meters) * factor)}'
        : fmt(damage);
    return DataGroup(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (modes.length > 1)
                RefugeSegments(
                  value: selected,
                  labels: modes.map(label).toList(),
                  onChanged: (i) => setState(() {
                    current = i;
                    distance = math.min(meters, modes[i].reach);
                    fullRange =
                        distance >
                        (modes[i].falloff
                            ? modes[i].curve.last * 1.2
                            : modes[i].reach);
                  }),
                )
              else
                Row(
                  children: [
                    CustomPaint(
                      size: const Size(22, 16),
                      painter: _FireGlyph(mode.kind, mode.count, accent),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        label(mode),
                        style: TextStyle(
                          color: cs.onSurface,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (description.isNotEmpty)
                      Flexible(child: Text(description, style: caption)),
                  ],
                ),
              if (modes.length > 1 && description.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(description, style: caption),
                ),
              const SizedBox(height: 14),
              Row(
                children: [
                  metric(mode.beam ? 'DPS' : tr('单发伤害', 'Damage'), hitLabel),
                  if (!mode.beam)
                    metric(tr('射速', 'Rate'), '${fmt(mode.rate)} RPM'),
                  if (!mode.beam && mode.rate > 0)
                    metric('DPS', fmt(mode.dpsAt(meters) * factor)),
                  if (mode.beam) metric(tr('射程', 'Range'), '${fmt(cap)} m'),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      mode.falloff
                          ? "${tr('伤害衰减', 'Falloff')}   ${fmt(points[1])}–${fmt(points[3])} m"
                          : tr('恒定伤害', 'Flat damage'),
                      style: caption,
                    ),
                  ),
                  if (focus < cap)
                    CupertinoButton(
                      padding: const EdgeInsets.only(left: 5),
                      onPressed: () => setState(() {
                        fullRange = !fullRange;
                        distance = math.min(distance, fullRange ? cap : focus);
                      }),
                      child: Text(
                        fullRange
                            ? tr('放大衰减段', 'Zoom in')
                            : tr('全射程', 'Full range'),
                        style: TextStyle(
                          color: cs.primary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              _RangePlot(
                key: ValueKey(selected),
                points: points,
                limit: extent,
                armor: armor,
                region: region,
                onRegion: (v) => setState(() => region = v),
                distance: meters,
                onChanged: (d) => setState(() => distance = d),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('0 m', style: caption),
                  Text('${fmt(extent)} m', style: caption),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  metric(tr('距离', 'Distance'), '${fmt(meters)} m'),
                  if (mode.beam)
                    metric(tr('基础 DPS', 'Base DPS'), fmt(mode.damage))
                  else
                    metric(
                      tr('命中次数', 'Hits'),
                      shots == null
                          ? '—'
                          : estimate.transition
                          ? tr('$shots + 光束', '$shots + beam')
                          : tr('$shots 发', '$shots'),
                    ),
                  metric(tr('理论 TTK', 'Ideal TTK'), time, accent: true),
                ],
              ),
              const SizedBox(height: 12),
              RefugeSegments(
                labels: [
                  tr('轻甲', 'Light'),
                  tr('中甲', 'Medium'),
                  tr('重甲', 'Heavy'),
                ],
                value: armor.index,
                onChanged: (i) => setState(() => armor = ArmorPreset.values[i]),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RangePlot extends StatefulWidget {
  const _RangePlot({
    super.key,
    required this.points,
    required this.limit,
    required this.distance,
    required this.armor,
    required this.region,
    required this.onRegion,
    required this.onChanged,
  });
  final List<double> points;
  final double limit, distance;
  final ArmorPreset armor;
  final HitRegion region;
  final ValueChanged<HitRegion> onRegion;
  final ValueChanged<double> onChanged;
  @override
  State<_RangePlot> createState() => _RangePlotState();
}

class _RangePlotState extends State<_RangePlot> {
  bool touched = false;
  void move(double meters) {
    if (!touched) setState(() => touched = true);
    widget.onChanged(meters.roundToDouble().clamp(0, widget.limit));
  }

  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final en = Localizations.localeOf(context).languageCode == 'en';
    final colors = [
      CupertinoColors.systemOrange.resolveFrom(context),
      cs.primary,
      CupertinoColors.systemTeal.resolveFrom(context),
    ];
    final d = widget.distance, limit = widget.limit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final region in HitRegion.values)
              Expanded(
                child: Semantics(
                  selected: widget.region == region,
                  child: CupertinoButton(
                    key: ValueKey('region-${region.name}'),
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    onPressed: () => widget.onRegion(region),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            widget.region == region
                                ? CupertinoIcons.checkmark_circle_fill
                                : CupertinoIcons.circle_fill,
                            size: widget.region == region ? 15 : 8,
                            color: colors[region.index],
                          ),
                          const SizedBox(width: 4),
                          Text(
                            (en
                                ? ['Head', 'Torso', 'Limbs']
                                : ['头部', '躯干', '四肢'])[region.index],
                            style: TextStyle(
                              fontSize: 13,
                              color: widget.region == region
                                  ? cs.onSurface
                                  : cs.onSurfaceVariant,
                              fontWeight: widget.region == region
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '×${region.multiplier == 1 ? '1' : region.multiplier}',
                            style: TextStyle(
                              color: cs.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        // Match the optical thumb centre of the shared prism slider.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: LayoutBuilder(
            builder: (c, box) {
              void select(Offset offset) =>
                  move(limit * offset.dx / box.maxWidth);
              return GestureDetector(
                key: const ValueKey('range-plot'),
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapUp: (e) => select(e.localPosition),
                onHorizontalDragStart: (e) => select(e.localPosition),
                onHorizontalDragUpdate: (e) => select(e.localPosition),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  curve: const Cubic(.30, .04, .18, 1),
                  duration: MediaQuery.disableAnimationsOf(c)
                      ? Duration.zero
                      : const Duration(milliseconds: 780),
                  builder: (_, t, _) => SizedBox(
                    height: 80,
                    width: box.maxWidth,
                    child: CustomPaint(
                      painter: _DamageChart(
                        widget.points,
                        limit,
                        d,
                        widget.armor,
                        widget.region,
                        colors,
                        cs.outlineVariant,
                        touched ? 1 : t,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Semantics(
          slider: true,
          label: en ? 'Distance' : '距离',
          value: '${d.round()} m',
          onIncrease: d < limit ? () => move(d + 1) : null,
          onDecrease: d > 0 ? () => move(d - 1) : null,
          increasedValue: d < limit
              ? '${math.min(limit, d + 1).round()} m'
              : null,
          decreasedValue: d > 0 ? '${math.max(0, d - 1).round()} m' : null,
          child: ExcludeSemantics(
            child: prism.Slider(
              key: const ValueKey('range-slider'),
              liquid: true,
              min: 0,
              max: limit,
              divisions: math.max(1, limit.round()),
              value: d,
              onChanged: move,
            ),
          ),
        ),
      ],
    );
  }
}

class _DamageChart extends CustomPainter {
  const _DamageChart(
    this.values,
    this.limit,
    this.meters,
    this.armor,
    this.region,
    this.colors,
    this.grid,
    this.progress,
  );
  final List<double> values;
  final double limit, meters, progress;
  final ArmorPreset armor;
  final HitRegion region;
  final List<Color> colors;
  final Color grid;

  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) return;
    final height = size.height - 7;
    final x = size.width * meters / limit;
    final a = size.width * values[1] / limit;
    final b = size.width * values[3] / limit;
    final axis = Paint()
      ..color = grid
      ..strokeWidth = .7;
    for (final f in [0.0, .5, 1.0]) {
      c.drawLine(
        Offset(0, 6 + height * f),
        Offset(size.width, 6 + height * f),
        axis,
      );
    }
    for (final dx in [a, b]) {
      if (dx > 0 && dx < size.width)
        c.drawLine(Offset(dx, 6), Offset(dx, size.height), axis);
    }
    if (progress <= 0) return;
    // Same vertical scale for every armor class, so resistance moves the curves.
    final maxDamage =
        values[0] * ArmorPreset.light.multiplier * HitRegion.head.multiplier;
    for (final part in [
      ...HitRegion.values.where((e) => e != region),
      region,
    ]) {
      final active = part == region;
      final ink = colors[part.index];
      double y(double damage) =>
          6 +
          height *
              (1 - damage * armor.multiplier * part.multiplier / maxDamage);
      final y1 = y(values[0]), y2 = y(values[2]);
      double at(double pos) =>
          y1 + (y2 - y1) * ((pos - a) / math.max(.0001, b - a)).clamp(0, 1);
      final edge = size.width * progress;
      final line = Path()..moveTo(0, y1);
      if (edge > a) line.lineTo(a, y1);
      if (edge > b) line.lineTo(b, y2);
      line.lineTo(edge, at(edge));
      if (active) {
        final fill = Path.from(line)
          ..lineTo(edge, size.height)
          ..lineTo(0, size.height)
          ..close();
        c.drawPath(
          fill,
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(0, y1),
              Offset(0, size.height),
              [ink.withValues(alpha: .16), ink.withValues(alpha: .01)],
            ),
        );
      }
      c.drawPath(
        line,
        Paint()
          ..color = ink.withValues(alpha: active ? 1 : .67)
          ..strokeWidth = active ? 2.5 : 1.4
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
      final cursor = progress < 1 ? edge : x;
      if (active && progress >= 1)
        c.drawLine(
          Offset(x, at(x)),
          Offset(x, size.height),
          Paint()..color = ink.withValues(alpha: .6),
        );
      c.drawCircle(
        Offset(cursor, at(cursor)),
        active ? 4.4 : 2.6,
        Paint()..color = ink,
      );
    }
  }

  @override
  bool shouldRepaint(_DamageChart old) =>
      old.meters != meters ||
      old.progress != progress ||
      old.limit != limit ||
      old.armor != armor ||
      old.region != region ||
      old.grid != grid ||
      old.colors[1] != colors[1] ||
      old.values != values;
}

class _FireGlyph extends CustomPainter {
  const _FireGlyph(this.kind, this.count, this.ink);
  final String kind;
  final int count;
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = ink
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    if (kind == 'beam') {
      canvas.drawCircle(const Offset(3, 8), 2.4, p);
      canvas.drawLine(const Offset(5, 8), const Offset(21, 8), p);
      for (final y in [4.0, 12.0])
        canvas.drawLine(Offset(7, y), Offset(16, y), p..strokeWidth = 1);
    } else if (kind == 'charge' || kind == 'discharge') {
      canvas.drawPath(
        Path()
          ..moveTo(12, 0)
          ..lineTo(4, 9)
          ..lineTo(10, 9)
          ..lineTo(9, 16)
          ..lineTo(19, 6)
          ..lineTo(12, 6)
          ..close(),
        p,
      );
    } else {
      final n = kind == 'single'
          ? 1
          : kind == 'rapid'
          ? 4
          : count.clamp(1, 5);
      final step = n >= 4 ? 4.0 : 5.0;
      for (int i = 0; i < n; i++) {
        final x = 11 + (i - (n - 1) / 2) * step;
        canvas.drawLine(
          Offset(x - 1.8, 12),
          Offset(x + 1.8, 4),
          p..strokeWidth = 2.5,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_FireGlyph old) =>
      old.kind != kind || old.count != count || old.ink != ink;
}
