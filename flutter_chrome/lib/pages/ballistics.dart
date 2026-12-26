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
  ArmorPreset armor = ArmorPreset.medium;
  String fmt(num v) => v.toStringAsFixed(
    v == v.round()
        ? 0
        : v * 10 == (v * 10).round()
        ? 1
        : 2,
  );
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
    final meters = math.min(distance, cap);
    final estimate = mode.estimate(100, meters, next: next, armor: armor);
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
    final damage = mode.at(meters);
    final hitLabel = alt != null
        ? '${fmt(damage)} / ${fmt(alt.at(meters))}'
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
                    metric('DPS', fmt(mode.dpsAt(meters))),
                  if (mode.beam) metric(tr('射程', 'Range'), '${fmt(cap)} m'),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      mode.falloff
                          ? tr('伤害衰减', 'Falloff')
                          : tr('恒定伤害', 'Flat damage'),
                      style: caption,
                    ),
                  ),
                  if (mode.falloff)
                    Text(
                      '${fmt(points[1])}–${fmt(points[3])} m    −${fmt((1 - points[2] / points[0]) * 100)}%',
                      style: caption,
                    ),
                ],
              ),
              const SizedBox(height: 6),
              _RangePlot(
                key: ValueKey(selected),
                points: points,
                limit: cap,
                distance: meters,
                onChanged: (d) => setState(() => distance = d),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('0 m', style: caption),
                  Text('${fmt(cap)} m', style: caption),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  metric(tr('距离', 'Distance'), '${fmt(meters)} m'),
                  if (mode.beam)
                    metric(tr('躯干 DPS', 'Torso DPS'), fmt(estimate.damage))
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

// Keep short-range breakpoints usable even on a rifle with a kilometre-long
// constant tail. The cursor, drag rail and plotted points share this map.
class _RangePlot extends StatefulWidget {
  const _RangePlot({
    super.key,
    required this.points,
    required this.limit,
    required this.distance,
    required this.onChanged,
  });
  final List<double> points;
  final double limit, distance;
  final ValueChanged<double> onChanged;
  @override
  State<_RangePlot> createState() => _RangePlotState();
}

class _RangePlotState extends State<_RangePlot> {
  bool pressed = false;
  bool interacted = false;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final end = widget.points[3], limit = widget.limit, d = widget.distance;
    final split = math.min(1.0, math.max(.80, end / limit));
    final fraction = d <= end || end >= limit
        ? d / end * split
        : split + (d - end) / (limit - end) * (1 - split);
    void step(int n) => widget.onChanged((d + n).clamp(0.0, limit));
    return Semantics(
      slider: true,
      label: interfaceLabel(context, '距离'),
      value: '${d.round()} m',
      increasedValue: d < limit ? '${math.min(limit, d + 1).round()} m' : null,
      decreasedValue: d > 0 ? '${math.max(0, d - 1).round()} m' : null,
      onIncrease: d < limit ? () => step(1) : null,
      onDecrease: d > 0 ? () => step(-1) : null,
      child: LayoutBuilder(
        builder: (c, b) {
          const inset = 13.0;
          final width = math.max(1.0, b.maxWidth - 2 * inset);
          void scrub(Offset p) {
            final x = ((p.dx - inset) / width).clamp(0.0, 1.0);
            final meters = x <= split
                ? end * x / split
                : end + (limit - end) * (x - split) / (1 - split);
            if (!interacted) setState(() => interacted = true);
            widget.onChanged(meters.roundToDouble().clamp(0.0, limit));
          }

          return GestureDetector(
            key: const ValueKey('range-plot'),
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (e) => scrub(e.localPosition),
            onHorizontalDragStart: (e) {
              setState(() => pressed = true);
              scrub(e.localPosition);
            },
            onHorizontalDragUpdate: (e) => scrub(e.localPosition),
            onHorizontalDragEnd: (_) => setState(() => pressed = false),
            onHorizontalDragCancel: () => setState(() => pressed = false),
            child: SizedBox(
              height: 100,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: inset,
                    right: inset,
                    top: 4,
                    bottom: 19,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 780),
                      curve: const Cubic(.30, .04, .18, 1),
                      builder: (context, progress, _) => CustomPaint(
                        painter: _FalloffPainter(
                          widget.points,
                          cs.primary,
                          cs.outlineVariant,
                          interacted ? 1 : progress,
                          cursor: fraction,
                          endFraction: split,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: inset,
                    right: inset,
                    bottom: 15,
                    child: Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: cs.outlineVariant,
                        borderRadius: BorderRadius.circular(3),
                      ),
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: fraction,
                        child: ColoredBox(
                          color: cs.primary,
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: fraction * width,
                    bottom: 4,
                    width: 26,
                    height: 26,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: RefugeSegmentSurface.lens(
                            radius: 13,
                            pressed: pressed,
                          ),
                        ),
                        Icon(
                          CupertinoIcons.circle_fill,
                          color: cs.primary,
                          size: 10,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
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
