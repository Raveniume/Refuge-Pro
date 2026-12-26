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
  int health = 100;
  bool tuning = false;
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
    final estimate = mode.estimate(health, distance, next: next);
    final cap = mode.falloff
        ? mode.curve.last / .86
        : math.max(1.0, mode.reach);
    final seconds = estimate.seconds;
    final shots = estimate.shots;
    String label(FireMode m) => switch (m.kind) {
      'beam' => tr('光束', 'Beam'),
      'charge' => tr('蓄力', 'Charged'),
      'discharge' => tr('热能射击', 'Discharge'),
      'burst' => tr('${m.count} 连发', '${m.count}-shot'),
      'single' => tr('单发', 'Single'),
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
                fontSize: 19,
                fontWeight: FontWeight.w600,
                color: accent ? cs.primary : cs.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
    Widget selector(int i) {
      final m = modes[i];
      final active = i == selected;
      final ink = active ? cs.primary : cs.onSurfaceVariant;
      return Semantics(
        selected: active,
        button: true,
        child: CupertinoButton(
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(vertical: 3),
          onPressed: () => setState(() => current = i),
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              color: active
                  ? cs.primary.withValues(alpha: .12)
                  : const Color(0x00000000),
              borderRadius: BorderRadius.circular(11),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                CustomPaint(
                  size: const Size(22, 16),
                  painter: _FireGlyph(m.kind, m.count, ink),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label(m),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    String? hint;
    if (mode.switchAt > 0 && next != null) {
      hint = tr(
        '第 ${mode.switchAt} 发后切换为${label(next)}',
        '${label(next)} after ${mode.switchAt} shots',
      );
    } else if (mode.heatCost > 0) {
      hint = tr(
        '每发消耗 ${fmt(mode.heatCost)}% 热量',
        'Uses ${fmt(mode.heatCost)}% heat per shot',
      );
    } else if (mode.threshold > 0) {
      hint = tr(
        '热量达到 ${fmt(mode.threshold)}% 时启用',
        'Activates at ${fmt(mode.threshold)}% heat',
      );
    } else if (mode.charge > 0) {
      hint = tr(
        '满蓄力 ${fmt(mode.charge)} 秒',
        'Full charge in ${fmt(mode.charge)} s',
      );
    } else if (mode.pellets > 1) {
      hint = tr(
        '每发 ${mode.pellets} 枚弹丸，全命中',
        'All ${mode.pellets} pellets hit',
      );
    } else if (mode.pause > 0) {
      hint = tr(
        '每组间隔 ${fmt(mode.pause)} 秒',
        '${fmt(mode.pause)} s between bursts',
      );
    }
    final fullTime = seconds == null ? '—' : '${(seconds * 1000).round()} ms';
    final wide =
        MediaQuery.textScalerOf(context).scale(14) > 17 ||
        MediaQuery.sizeOf(context).width < 350;
    return DataGroup(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (modes.length == 1 || wide || modes.length > 3)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 3,
                    children: [
                      for (int i = 0; i < modes.length; i++) selector(i),
                    ],
                  ),
                )
              else
                Row(
                  children: [
                    for (int i = 0; i < modes.length; i++)
                      Expanded(child: selector(i)),
                  ],
                ),
              if (hint != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(hint, style: caption),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  metric(
                    mode.beam ? 'DPS' : tr('单发伤害', 'Damage'),
                    fmt(estimate.damage),
                  ),
                  if (!mode.beam)
                    metric(tr('射速', 'Rate'), '${fmt(mode.rate)} RPM'),
                  if (!mode.beam)
                    metric(
                      'DPS',
                      fmt(mode.dps * estimate.damage / mode.damage),
                    ),
                  if (mode.beam)
                    metric(tr('射程', 'Range'), '${fmt(mode.reach)} m'),
                ],
              ),
              if (mode.falloff) ...[
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(tr('伤害衰减', 'Damage falloff'), style: caption),
                    Text(
                      '−${fmt((1 - mode.curve[2] / mode.curve[0]) * 100)}%',
                      style: caption.copyWith(color: cs.primary),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                LayoutBuilder(
                  builder: (ctx, b) {
                    void move(Offset p) => setState(
                      () => distance = (p.dx / b.maxWidth * cap)
                          .clamp(0.0, math.min(cap, mode.reach))
                          .roundToDouble(),
                    );
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (e) => move(e.localPosition),
                      onHorizontalDragUpdate: (e) => move(e.localPosition),
                      child: TweenAnimationBuilder<double>(
                        key: ValueKey(selected),
                        tween: Tween(begin: 0.0, end: 1.0),
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 800),
                        curve: const Cubic(.25, .02, .20, 1),
                        builder: (_, progress, _) => SizedBox(
                          width: b.maxWidth,
                          height: 64,
                          child: CustomPaint(
                            painter: _FalloffPainter(
                              mode.curve,
                              cs.primary,
                              cs.outlineVariant,
                              progress,
                              cursor: distance > 0 && distance <= cap
                                  ? distance / cap
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 4),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 7,
                  children: [
                    Text(
                      '${fmt(mode.curve.first)}  /  0–${fmt(mode.curve[1])} m',
                      style: caption,
                    ),
                    Text(
                      '${fmt(mode.curve[2])}  /  ${fmt(mode.curve.last)} m',
                      style: caption,
                    ),
                  ],
                ),
              ],
              if (mode.capacity > 0 || (!mode.beam && mode.reach > 0)) ...[
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    if (mode.capacity > 0)
                      Text(
                        tr(
                          '弹匣  ${mode.capacity} 发',
                          'Capacity  ${mode.capacity}',
                        ),
                        style: caption,
                      ),
                    if (!mode.beam && mode.reach > 0)
                      Text(
                        tr(
                          '射程  ${fmt(mode.reach)} m',
                          'Range  ${fmt(mode.reach)} m',
                        ),
                        style: caption,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            children: [
              CupertinoButton(
                padding: const EdgeInsets.symmetric(vertical: 6),
                onPressed: () => setState(() => tuning = !tuning),
                child: Row(
                  children: [
                    metric(tr('理论 TTK', 'Ideal TTK'), fullTime, accent: true),
                    if (!mode.beam)
                      metric(
                        tr('命中次数', 'Hits'),
                        shots == null
                            ? '—'
                            : estimate.transition
                            ? tr('$shots 发 + 光束', '$shots + beam')
                            : '$shots',
                      ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('$health HP', style: caption),
                        Text('${fmt(distance)} m', style: caption),
                      ],
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      tuning
                          ? CupertinoIcons.chevron_up
                          : CupertinoIcons.slider_horizontal_3,
                      size: 17,
                      color: cs.primary,
                    ),
                  ],
                ),
              ),
              if (tuning) ...[
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<int>(
                    groupValue: health,
                    children: {
                      for (final hp in [100, 150, 200])
                        hp: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Text(
                            '$hp HP',
                            style: TextStyle(fontSize: 13, color: cs.onSurface),
                          ),
                        ),
                    },
                    onValueChanged: (v) {
                      if (v != null) setState(() => health = v);
                    },
                  ),
                ),
                Row(
                  children: [
                    Text('0 m', style: caption),
                    Expanded(
                      child: CupertinoSlider(
                        value: distance.clamp(0.0, math.max(1.0, mode.reach)),
                        max: math.max(1.0, mode.reach),
                        onChanged: (v) =>
                            setState(() => distance = v.roundToDouble()),
                      ),
                    ),
                    Text('${fmt(mode.reach)} m', style: caption),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      tr(
                        '按标称伤害全命中计算，从首发命中计时。忽略护甲和换弹，热能射击按满热起算。',
                        'Nominal damage, all hits from first impact. No armor or reloads. Discharge starts fully heated.',
                      ),
                      style: caption,
                    ),
                  ),
                ),
              ],
              if (seconds == null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    estimate.damage <= 0
                        ? tr('超出射程', 'Out of range')
                        : tr(
                            '需换弹、散热或重新蓄热',
                            'Reload, cooling or more heat needed',
                          ),
                    style: caption,
                  ),
                ),
            ],
          ),
        ),
      ],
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
