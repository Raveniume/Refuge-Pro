part of 'secondary_pages.dart';

List<Widget> _shipCharts(BuildContext c, RecordMap data) {
  final boxes =
      (data['boxes'] as List?)
          ?.whereType<List>()
          .map((v) => _Carton.fromList(v))
          .toList() ??
      [];
  final speed = data['speed'] as List? ?? const [];
  final acceleration = data['acceleration'] as List? ?? const [];
  final turn = data['turn'] as List? ?? const [];
  return [
    if (boxes.isNotEmpty) ...[
      inset(
        DataGroup(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 7, 10, 10),
              child: _CargoGrid(
                key: ValueKey(data['capacity']),
                boxes: boxes,
                total: data['capacity'] as int,
              ),
            ),
          ],
        ),
        top: 14,
      ),
    ],
    if (speed.isNotEmpty || acceleration.isNotEmpty || turn.isNotEmpty) ...[
      inset(const SectionLabel('飞行包线')),
      inset(
        _FlightEnvelope(speed: speed, acceleration: acceleration, turn: turn),
        top: 2,
      ),
    ],
  ];
}

// All axes in a group share a scale. Keep their labels and numbers fixed
// while the two coloured traces grow from the same zero.
class _FlightEnvelope extends StatelessWidget {
  const _FlightEnvelope({
    required this.speed,
    required this.acceleration,
    required this.turn,
  });

  final List speed, acceleration, turn;

  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final boost = prism.Theme.of(context).brightness == Brightness.dark
        ? const Color(0xffffaf65)
        : const Color(0xffab4d08);
    final colors = [cs.primary, boost, cs.onSurfaceVariant];
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    const digits = [ui.FontFeature.tabularFigures()];
    final caption = TextStyle(
      color: cs.onSurfaceVariant,
      fontSize: 12,
      fontWeight: FontWeight.w500,
    );
    Widget bar(num value, double max, Color tint, {double height = 3.2}) =>
        ClipRRect(
          borderRadius: BorderRadius.circular(height / 2),
          child: ColoredBox(
            color: cs.onSurface.withValues(alpha: .075),
            child: SizedBox(
              height: height,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: (value / max).clamp(0.0, 1.0),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tint,
                      borderRadius: BorderRadius.circular(height / 2),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        );

    final speeds = <(String, num, Color)>[
      for (var i = 0; i < math.min(3, speed.length); i++)
        if (speed[i] case final num value when value.isFinite && value > 0)
          (const ['SCM', '加力', 'NAV'][i], value, colors[i]),
    ];
    Widget speedStrip() {
      final max = speeds.map((entry) => entry.$2.toDouble()).reduce(math.max);
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, entry) in speeds.indexed) ...[
              if (i > 0) const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RefugeText(entry.$1, style: caption),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text.rich(
                        TextSpan(
                          text: entry.$2.round().toString(),
                          style: TextStyle(
                            color: cs.onSurface,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            fontFeatures: digits,
                          ),
                          children: [
                            TextSpan(
                              text: ' m/s',
                              style: caption.copyWith(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    MeterEntrance(
                      child: bar(entry.$2, max, entry.$3, height: 4),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    }

    Widget? axes(String title, List<String> names, List values) {
      final rows = <(String, num, num?)>[];
      for (var i = 0; i < math.min(names.length, values.length); i++) {
        final raw = values[i];
        if (raw is! List || raw.isEmpty) continue;
        final base = raw.first, extra = raw.length > 1 ? raw[1] : null;
        if (base is! num || !base.isFinite || base < 0) continue;
        rows.add((
          names[i],
          base,
          extra is num && extra.isFinite && extra >= 0 ? extra : null,
        ));
      }
      if (rows.isEmpty) return null;
      final max = rows.fold(
        0.001,
        (m, r) => math.max(m, math.max(r.$2, r.$3 ?? 0).toDouble()),
      );
      final columns = rows.any((r) => r.$3 != null) ? 2 : 1;
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
        child: LayoutBuilder(
          builder: (context, box) {
            final columnWidth = math.min(57.0 * scale, box.maxWidth * .275);
            final labelWidth = math.max(38.0, 36 * scale);
            final space = box.maxWidth - columnWidth * columns;
            final barsFit = space > labelWidth + 46;
            final radar =
                rows.length == 6 && scale <= 1.3 && box.maxWidth >= 245;
            Widget numberCell(int i, String value, {bool header = false}) =>
                SizedBox(
                  width: columnWidth,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 5),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: RefugeText(
                        value,
                        style: TextStyle(
                          fontSize: header ? 12 : 14,
                          color: value == '—' ? cs.onSurfaceVariant : colors[i],
                          fontWeight: header
                              ? FontWeight.w500
                              : FontWeight.w600,
                          fontFeatures: digits,
                        ),
                      ),
                    ),
                  ),
                );
            return Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: RefugeText(
                        title,
                        style: TextStyle(
                          fontSize: 13,
                          color: cs.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (radar)
                      for (var i = 0; i < columns; i++) ...[
                        const SizedBox(width: 12),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors[i],
                            shape: BoxShape.circle,
                          ),
                          child: const SizedBox.square(dimension: 6),
                        ),
                        const SizedBox(width: 4),
                        RefugeText(i == 0 ? '常规' : '加力', style: caption),
                      ]
                    else ...[
                      numberCell(0, '常规', header: true),
                      if (columns == 2) numberCell(1, '加力', header: true),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                if (radar)
                  _ThrustPlot(rows, max, cs.primary, boost)
                else
                  for (final (name, normal, boosted) in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          SizedBox(
                            width: barsFit ? labelWidth : space,
                            child: RefugeText(
                              name,
                              style: caption.copyWith(fontSize: 13),
                            ),
                          ),
                          if (barsFit)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(right: 5),
                                child: MeterEntrance(
                                  child: Column(
                                    children: [
                                      bar(normal, max, colors[0]),
                                      if (boosted != null) ...[
                                        const SizedBox(height: 2),
                                        bar(boosted, max, colors[1]),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          numberCell(0, normal.toStringAsFixed(1)),
                          if (columns == 2)
                            numberCell(1, boosted?.toStringAsFixed(1) ?? '—'),
                        ],
                      ),
                    ),
              ],
            );
          },
        ),
      );
    }

    final accelerationRows = axes('各向加速度 (G)', const [
      '主推',
      '反推',
      '左',
      '右',
      '上',
      '下',
    ], acceleration);
    final turnRows = axes('角速度 (°/s)', const ['俯仰', '偏航', '滚转'], turn);
    return DataGroup(
      key: const ValueKey('flight-envelope'),
      dividerInset: 14,
      children: [
        if (speeds.isNotEmpty) speedStrip(),
        ?accelerationRows,
        ?turnRows,
      ],
    );
  }
}

/// Opposite thrust directions share a diameter. The two sides of the graph
/// show the exact value for each ray in the same order as its endpoints.
class _ThrustPlot extends StatelessWidget {
  const _ThrustPlot(this.axes, this.limit, this.normal, this.boost);

  final List<(String, num, num?)> axes;
  final double limit;
  final Color normal, boost;

  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
    final boosted = axes.any((a) => a.$3 != null);
    Widget side(List<int> indices) => Expanded(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final i in indices)
            Builder(
              builder: (c) {
                final (name, base, extra) = axes[i];
                final direction = interfaceLabel(
                  c,
                  const ['前', '后', '左', '右', '上', '下'][i],
                );
                Widget value(num? n, Color color) => FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    n?.toStringAsFixed(1) ?? '—',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: n == null ? cs.onSurfaceVariant : color,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                );
                return Semantics(
                  label: [
                    interfaceLabel(c, name),
                    '${interfaceLabel(c, '常规')} ${base.toStringAsFixed(1)} G',
                    if (extra != null)
                      '${interfaceLabel(c, '加力')} ${extra.toStringAsFixed(1)} G',
                  ].join(', '),
                  excludeSemantics: true,
                  child: Row(
                    children: [
                      Expanded(
                        flex: direction.length > 1 ? 4 : 2,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            direction,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 3),
                      Expanded(flex: 4, child: value(base, normal)),
                      if (boosted) ...[
                        const SizedBox(width: 5),
                        Expanded(flex: 4, child: value(extra, boost)),
                      ],
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
    Widget draw(double progress) => CustomPaint(
      key: const ValueKey('flight-thrust-plot'),
      painter: _ThrustPainter(
        axes,
        limit,
        normal,
        boost,
        cs.onSurface,
        progress,
      ),
    );
    return LayoutBuilder(
      builder: (c, bounds) {
        final width = (bounds.maxWidth * .36).clamp(83.0, 128.0);
        final height = (width * .82).clamp(82.0, 108.0) * scale.clamp(1.0, 1.2);
        return SizedBox(
          height: height,
          child: Row(
            children: [
              side(const [0, 2, 5]),
              SizedBox(
                width: width,
                height: height,
                child: RepaintBoundary(
                  child: MediaQuery.disableAnimationsOf(c)
                      ? draw(1)
                      : TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0.0, end: 1.0),
                          duration: const Duration(milliseconds: 620),
                          curve: Curves.easeOutCubic,
                          builder: (_, progress, _) => draw(progress),
                        ),
                ),
              ),
              side(const [4, 3, 1]),
            ],
          ),
        );
      },
    );
  }
}

class _ThrustPainter extends CustomPainter {
  const _ThrustPainter(
    this.axes,
    this.limit,
    this.normal,
    this.boost,
    this.ink,
    this.progress,
  );
  final List<(String, num, num?)> axes;
  final double limit, progress;
  final Color normal, boost, ink;

  // Clockwise from screen right: right / aft / down / left / forward / up.
  static const order = [3, 1, 5, 2, 0, 4];
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(
      size.width / 2 - 8,
      (size.height - 18) / math.sqrt(3),
    );
    Offset point(int i, double factor) =>
        center + Offset.fromDirection(i * math.pi / 3, radius * factor);
    final frame = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..color = ink.withValues(alpha: .14);
    for (final tick in const [1 / 3, 2 / 3, 1.0]) {
      canvas.drawPath(
        Path()..addPolygon([for (var i = 0; i < 6; i++) point(i, tick)], true),
        frame,
      );
    }
    for (var i = 0; i < 3; i++) {
      canvas.drawLine(point(i, 1), point(i + 3, 1), frame);
    }
    for (var i = 0; i < 6; i++) {
      final tip = point(i, 1);
      final side = tip.dx < center.dx ? 1.0 : -1.0;
      canvas.drawLine(
        tip,
        Offset(side > 0 ? 4 : size.width - 4, tip.dy),
        frame,
      );
    }
    void series(bool afterburner, Color tint) {
      final points = <Offset?>[];
      for (var i = 0; i < 6; i++) {
        final row = axes[order[i]];
        final value = afterburner ? row.$3 : row.$2;
        points.add(value == null ? null : point(i, progress * value / limit));
      }
      final pen = Paint()
        ..color = tint
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 1.55;
      if (!points.contains(null)) {
        final path = Path()..addPolygon(points.cast<Offset>(), true);
        canvas.drawPath(path, Paint()..color = tint.withValues(alpha: .13));
        canvas.drawPath(path, pen..style = PaintingStyle.stroke);
      } else {
        // Missing thrust measurements are gaps, never zero-length vectors.
        for (var i = 0; i < 6; i++) {
          final a = points[i], b = points[(i + 1) % 6];
          if (a != null && b != null) canvas.drawLine(a, b, pen);
        }
      }
      pen.style = PaintingStyle.fill;
      for (final p in points.whereType<Offset>()) {
        canvas.drawCircle(p, 2.05 * progress, pen);
      }
    }

    series(true, boost);
    series(false, normal);
  }

  @override
  bool shouldRepaint(_ThrustPainter old) =>
      old.progress != progress ||
      old.axes != axes ||
      old.limit != limit ||
      old.normal != normal ||
      old.boost != boost ||
      old.ink != ink;
}

// Width, length and height are measured in 1.25 m grid cells. One object is
// one physical crate, including those hidden by higher stacks.
class _Carton {
  const _Carton(this.x, this.z, this.y, this.w, this.l, this.h);
  factory _Carton.fromList(List row) =>
      _Carton(row[0], row[1], row[2], row[3], row[4], row[5]);
  final int x, z, y, w, l, h;
  int get size => w * l * h;
  _Carton turn() => _Carton(z, -x - w, y, l, w, h);
}

const _crateColors = {
  32: Color(0xff83afe9),
  24: Color(0xffb5c78b),
  16: Color(0xff6cccc1),
  8: Color(0xffedb979),
  4: Color(0xffed9999),
  2: Color(0xffaa9bea),
  1: Color(0xffabb9c5),
};

class _CargoGrid extends StatefulWidget {
  const _CargoGrid({
    super.key,
    required this.boxes,
    required this.total,
    this.expanded = false,
    this.angle = 0,
    this.highlight,
  });
  final List<_Carton> boxes;
  final int total, angle;
  final bool expanded;
  final int? highlight;
  @override
  State<_CargoGrid> createState() => _CargoGridState();
}

class _CargoGridState extends State<_CargoGrid> {
  late int angle = widget.angle;
  late int? highlight = widget.highlight;
  final camera = TransformationController();
  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = prism.Theme.of(context);
    final dark = widget.expanded || theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;
    final ink = widget.expanded ? CupertinoColors.white : cs.onSurface;
    final subtle = widget.expanded
        ? const Color(0xffb8c5d6)
        : cs.onSurfaceVariant;
    final accent = widget.expanded ? const Color(0xff78bcff) : cs.primary;
    final counts = <int, int>{};
    for (final b in widget.boxes) {
      counts[b.size] = (counts[b.size] ?? 0) + 1;
    }
    final sizes = _crateColors.keys.where(counts.containsKey);
    final single = sizes.length == 1;
    final title = highlight == null
        ? '${widget.total} SCU'
        : '${counts[highlight]} × $highlight SCU';
    void showLarge() => _fullScreen(
      context,
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 48, 12, 10),
          child: _CargoGrid(
            boxes: widget.boxes,
            total: widget.total,
            expanded: true,
            angle: angle,
            highlight: highlight,
          ),
        ),
      ),
      animateTurn: false,
    );
    Widget control(IconData icon, String name, VoidCallback action) =>
        CupertinoButton(
          minimumSize: const Size(44, 44),
          padding: EdgeInsets.zero,
          onPressed: action,
          child: Icon(
            icon,
            size: 19,
            color: accent,
            semanticLabel: interfaceLabel(context, name),
          ),
        );
    final header = Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 9,
            runSpacing: 1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              RefugeText(
                '货物网格',
                style: TextStyle(
                  color: ink,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Semantics(
                label:
                    "${interfaceLabel(context, '货箱总数')} ${widget.boxes.length}",
                child: RefugeText(
                  title,
                  style: TextStyle(
                    color: subtle,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
        control(
          CupertinoIcons.arrow_clockwise,
          '旋转货舱',
          () => setState(() {
            angle = (angle + 1) % 4;
            camera.value = Matrix4.identity();
          }),
        ),
        if (!widget.expanded)
          control(
            CupertinoIcons.arrow_up_left_arrow_down_right,
            '放大货舱',
            showLarge,
          ),
      ],
    );
    final graphic = RepaintBoundary(
      child: CustomPaint(
        painter: _CargoPainter(
          widget.boxes,
          angle,
          highlight,
          dark,
          widget.total == 456,
        ),
        child: const SizedBox.expand(),
      ),
    );
    final legend = Wrap(
      alignment: widget.expanded ? WrapAlignment.start : WrapAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final size in sizes)
          Builder(
            builder: (c) {
              final selected = highlight == size;
              final tint = _crateColors[size]!;
              final box = widget.boxes.firstWhere((b) => b.size == size);
              final axes = [box.l, box.w, box.h]
                ..sort((a, b) => b.compareTo(a));
              return Semantics(
                selected: selected,
                button: true,
                child: CupertinoButton(
                  minimumSize: const Size(44, 44),
                  padding: EdgeInsets.zero,
                  onPressed: () =>
                      setState(() => highlight = selected ? null : size),
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(c)
                        ? Duration.zero
                        : const Duration(milliseconds: 130),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? tint.withValues(alpha: dark ? .17 : .22)
                          : ink.withValues(
                              alpha: single
                                  ? 0
                                  : dark
                                  ? .05
                                  : .035,
                            ),
                      border: Border.all(
                        color: selected
                            ? tint.withValues(alpha: .68)
                            : const Color(0x00000000),
                        width: .8,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CustomPaint(
                          size: const Size(19, 20),
                          painter: _CrateKey(tint),
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: single ? 250 : 88,
                            ),
                            child: Wrap(
                              direction: Axis.horizontal,
                              crossAxisAlignment: single
                                  ? WrapCrossAlignment.center
                                  : WrapCrossAlignment.start,
                              spacing: single ? 12 : 1,
                              children: [
                                RefugeText(
                                  '$size SCU × ${counts[size]}',
                                  style: TextStyle(
                                    color: ink,
                                    fontWeight: FontWeight.w500,
                                    fontSize: 13,
                                  ),
                                ),
                                RefugeText(
                                  axes.join(' × '),
                                  style: TextStyle(
                                    color: subtle,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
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
      ],
    );
    if (widget.expanded) {
      return LayoutBuilder(
        builder: (c, rect) {
          final chart = InteractiveViewer(
            transformationController: camera,
            minScale: 1,
            maxScale: 7,
            child: graphic,
          );
          final tools = SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [header, const SizedBox(height: 12), legend],
            ),
          );
          if (rect.maxWidth > rect.maxHeight)
            return Row(
              children: [
                Expanded(child: chart),
                SizedBox(width: 215, child: tools),
              ],
            );
          return Column(
            children: [
              Expanded(child: chart),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: rect.maxHeight * .38),
                child: tools,
              ),
            ],
          );
        },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: showLarge,
          child: AspectRatio(
            aspectRatio: widget.boxes.length == 1
                ? 2.1
                : single && widget.boxes.length < 20
                ? 1.55
                : 1.38,
            child: graphic,
          ),
        ),
        legend,
      ],
    );
  }
}

class _CrateKey extends CustomPainter {
  const _CrateKey(this.tint);
  final Color tint;
  @override
  void paint(Canvas canvas, Size size) {
    const top = Offset(9.5, 0),
        l = Offset(1, 5),
        r = Offset(18, 5),
        mid = Offset(9.5, 10),
        v = Offset(0, 9.5);
    void face(List<Offset> points, double light) {
      canvas.drawPath(
        Path()..addPolygon(points, true),
        Paint()..color = _crateShade(tint, light),
      );
    }

    face([top, r, mid, l], .33);
    face([l, mid, mid + v, l + v], .04);
    face([mid, r, r + v, mid + v], -.20);
  }

  @override
  bool shouldRepaint(_CrateKey old) => old.tint != tint;
}

Color _crateShade(Color base, double light) => Color.lerp(
  base,
  light > 0 ? const Color(0xffffffff) : const Color(0xff1d2950),
  light.abs(),
)!;

class _CargoPainter extends CustomPainter {
  _CargoPainter(
    this.boxes,
    this.turns,
    this.selected,
    this.dark,
    this.frontView,
  );
  final List<_Carton> boxes;
  final int turns;
  final int? selected;
  final bool dark, frontView;

  // Draw occluded crates before their neighbours. A separating plane is
  // sufficient for two non-intersecting, axis-aligned boxes in this projection.
  List<_Carton> order(List<_Carton> items) {
    final sorted = List<_Carton>.of(items);
    int distance(_Carton b) => 2 * (b.x + b.y - b.z) + b.w + b.h - b.l;
    sorted.sort((a, b) => distance(a).compareTo(distance(b)));
    final visited = List.filled(sorted.length, false);
    final result = <_Carton>[];
    void add(int i) {
      if (visited[i]) return;
      visited[i] = true;
      final a = sorted[i];
      for (int j = 0; j < sorted.length; j++) {
        if (visited[j]) continue;
        final b = sorted[j];
        if (b.x >= a.x + a.w || b.z + b.l <= a.z || b.y >= a.y + a.h) continue;
        if (b.x + b.w <= a.x || b.z >= a.z + a.l || b.y + b.h <= a.y) add(j);
      }
      result.add(a);
    }

    for (int i = 0; i < sorted.length; i++) add(i);
    return result;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (boxes.isEmpty || size.isEmpty) return;
    final items = boxes.map((b) {
      for (int i = 0; i < turns; i++) {
        b = b.turn();
      }
      return b;
    }).toList();
    // The Carrack has a clear three-by-three layout in a ramp-facing view.
    final across = frontView ? const Offset(1, 0) : const Offset(.866, .50);
    final along = frontView
        ? const Offset(.55, -.56)
        : const Offset(.866, -.50);
    const up = Offset(0, -1);
    Offset origin(_Carton b) =>
        across * b.x.toDouble() + along * b.z.toDouble() + up * b.y.toDouble();
    Rect? frame;
    for (final b in items) {
      final p = origin(b);
      final bounds = Rect.fromPoints(
        p + along * b.l.toDouble() + up * b.h.toDouble(),
        p + across * b.w.toDouble(),
      );
      final rect = Rect.fromLTRB(
        p.dx,
        bounds.top,
        p.dx + across.dx * b.w + along.dx * b.l,
        bounds.bottom,
      );
      frame = frame?.expandToInclude(rect) ?? rect;
    }
    final scale = math.min(
      (size.width - 14) / frame!.width,
      (size.height - 28) / frame.height,
    );
    if (scale <= 0) return;
    final base = size.center(Offset.zero) - frame.center * scale;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = (scale * .046).clamp(.42, .82);
    final surface = Paint();
    final ordered = order(items);
    // A single floor shadow keeps abutting crates free of dark double strokes.
    final ground = Path();
    for (final b in items.where((b) => b.y == 0)) {
      final p = base + origin(b) * scale + const Offset(0, 4);
      final a = across * (b.w * scale), v = along * (b.l * scale);
      ground.addPolygon([p, p + a, p + a + v, p + v], true);
    }
    canvas.drawPath(
      ground,
      Paint()
        ..color = Color(dark ? 0x55000000 : 0x2913234c)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    final mixed = boxes.any((b) => b.size != boxes.first.size);
    for (final b in ordered) {
      final tint = _crateColors[b.size]!;
      final visible = selected == null || selected == b.size;
      final p = base + origin(b) * scale;
      final x = across * (b.w * scale),
          z = along * (b.l * scale),
          y = up * (b.h * scale);
      void face(Offset at, Offset a, Offset v, double light) {
        final path = Path()..addPolygon([at, at + a, at + a + v, at + v], true);
        final tone = _crateShade(tint, light);
        if (visible) {
          // The opaque under-stroke fills antialiasing cracks. Every seam is
          // tinted from its own face, independent of the card behind it.
          canvas.drawPath(path, line..color = tone);
          surface.shader = ui.Gradient.linear(at + v, at, [
            _crateShade(tone, .10),
            _crateShade(tone, -.045),
          ]);
          canvas.drawPath(path, surface);
        }
        line.color = visible
            ? _crateShade(tone, light > .2 ? -.17 : -.20)
            : tint.withValues(alpha: dark ? .23 : .27);
        canvas.drawPath(path, line);
      }

      face(p + x, z, y, dark ? -.20 : -.11);
      face(p, x, y, dark ? .015 : .17);
      face(p + y, x, z, dark ? .32 : .43);
      if (mixed &&
          visible &&
          b.h * scale >= 12 &&
          b.w * scale * across.dx >= 15) {
        final text = TextPainter(
          text: TextSpan(
            text: '${b.size}',
            style: TextStyle(
              fontFamily: 'PingFang SC',
              fontSize: math.min(
                13,
                math.min(scale * b.h * .70, scale * b.w * .56),
              ),
              fontWeight: FontWeight.w600,
              color: const Color(0xc31a3052),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final center = p + (x + y) * .5;
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.skew(0, across.dy / across.dx);
        text.paint(canvas, Offset(-text.width / 2, -text.height / 2));
        canvas.restore();
        text.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(_CargoPainter old) =>
      old.turns != turns ||
      old.selected != selected ||
      old.boxes != boxes ||
      old.dark != dark ||
      old.frontView != frontView;
}
