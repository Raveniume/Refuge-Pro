part of 'secondary_pages.dart';

List<Widget> _shipCharts(BuildContext c, RecordMap data) {
  final boxes =
      (data['boxes'] as List?)
          ?.whereType<List>()
          .map((v) => _Carton.fromList(v))
          .toList() ??
      [];
  final speed = (data['speed'] as List?)?.cast<num>() ?? [];
  final cs = prism.Theme.of(c).colorScheme;
  final accent = cs.primary;
  final secondary = prism.Theme.of(c).brightness == Brightness.dark
      ? const Color(0xffffae62)
      : const Color(0xffb8550c);
  Widget line(String title, num value, num max, Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        SizedBox(
          width: 58,
          child: RefugeText(title, style: const TextStyle(fontSize: 13)),
        ),
        Expanded(child: _Bar(value / max, color, cs.outlineVariant)),
        const SizedBox(width: 10),
        RefugeText(
          '${value.round()} m/s',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
  Widget card(Widget body) => inset(
    DataGroup(
      children: [Padding(padding: const EdgeInsets.all(16), child: body)],
    ),
    top: 2,
  );
  final acceleration = data['acceleration'] as List?;
  final turn = data['turn'] as List?;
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
    if (speed.length == 3 || acceleration != null || turn != null) ...[
      inset(const SectionLabel('飞行包线')),
      card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (speed.length == 3) ...[
              for (int i = 0; i < 3; i++)
                line(
                  const ['SCM', '加力', 'NAV'][i],
                  speed[i],
                  speed.reduce(math.max),
                  [accent, secondary, cs.onSurfaceVariant][i],
                ),
              const SizedBox(height: 16),
            ],
            if (acceleration != null || turn != null) ...[
              Row(
                children: [
                  for (final pair in [('常规', accent), ('加力', secondary)]) ...[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: pair.$2,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    RefugeText(
                      pair.$1,
                      style: TextStyle(
                        color: cs.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(width: 16),
                  ],
                ],
              ),
              if (acceleration != null)
                _FlightDiagram(
                  values: acceleration,
                  rotation: false,
                  accent: accent,
                  boost: secondary,
                ),
              if (turn != null)
                _FlightDiagram(
                  values: turn,
                  rotation: true,
                  accent: accent,
                  boost: secondary,
                ),
              if (acceleration != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: RefugeText(
                    '按原厂整备质量和喷口推力估算',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ),
            ],
          ],
        ),
      ),
    ],
  ];
}

class _Bar extends StatelessWidget {
  const _Bar(this.value, this.tint, this.track);
  final double value;
  final Color tint, track;
  @override
  Widget build(BuildContext c) => Container(
    height: 7,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: track.withValues(alpha: .5),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Align(
      alignment: Alignment.centerLeft,
      child: MeterEntrance(
        child: FractionallySizedBox(
          widthFactor: value.clamp(0, 1),
          child: ColoredBox(color: tint, child: const SizedBox.expand()),
        ),
      ),
    ),
  );
}

class _FlightDiagram extends StatelessWidget {
  const _FlightDiagram({
    required this.values,
    required this.rotation,
    required this.accent,
    required this.boost,
  });
  final List values;
  final bool rotation;
  final Color accent, boost;
  @override
  Widget build(BuildContext c) {
    final cs = prism.Theme.of(c).colorScheme;
    final names = rotation
        ? ['俯仰', '偏航', '滚转']
        : ['主推', '反推', '左', '右', '上', '下'];
    final limit = values
        .whereType<List>()
        .expand((r) => r.whereType<num>())
        .fold<double>(.001, (a, v) => math.max(a, v.toDouble()));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 17, bottom: 10),
          child: RefugeText(
            rotation ? '角速度 (°/s)' : '各向加速度 (G)',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
        ),
        LayoutBuilder(
          builder: (c, box) {
            final scale = MediaQuery.textScalerOf(c).scale(13) / 13;
            final width = math.min(137.0, box.maxWidth * .40);
            final diagram = SizedBox.square(
              dimension: width,
              child: CustomPaint(
                painter: _Axes(
                  values,
                  rotation,
                  limit,
                  accent,
                  boost,
                  cs.outlineVariant,
                ),
              ),
            );
            final details = Column(
              children: [
                for (int i = 0; i < values.length; i++)
                  if (values[i] case final List row)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 4,
                            child: RefugeText(
                              names[i],
                              style: TextStyle(
                                fontSize: 13,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                          for (int j = 0; j < 2; j++)
                            Expanded(
                              flex: 5,
                              child: RefugeText(
                                row[j] is num
                                    ? (row[j] as num).toStringAsFixed(1)
                                    : '—',
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: j == 0 ? accent : boost,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
              ],
            );
            return box.maxWidth < 245 * scale
                ? Column(children: [diagram, details])
                : Row(
                    children: [
                      diagram,
                      const SizedBox(width: 16),
                      Expanded(child: details),
                    ],
                  );
          },
        ),
      ],
    );
  }
}

class _Axes extends CustomPainter {
  _Axes(
    this.values,
    this.rotation,
    this.limit,
    this.accent,
    this.boost,
    this.line,
  );
  final List values;
  final bool rotation;
  final double limit;
  final Color accent, boost, line;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero), r = size.width * .44;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final f in [.33, .67, 1.0])
      canvas.drawCircle(
        center,
        r * f,
        pen
          ..color = line
          ..strokeWidth = .7,
      );
    final axes = rotation
        ? [-math.pi / 2, 0.0, math.pi / 2, math.pi]
        : [-2.53, .611, 2.9, -.242, -math.pi / 2, math.pi / 2];
    for (int i = 0; i < axes.length; i++) {
      final index = rotation ? i % 2 : i;
      final direction = Offset.fromDirection(axes[i]);
      canvas.drawLine(
        center,
        center + direction * r,
        pen
          ..color = line
          ..strokeWidth = 1,
      );
      if (values[index] case final List pair) {
        for (final k in [1, 0]) {
          if (pair[k] is! num) continue;
          final at = center + direction * (r * (pair[k] as num) / limit);
          canvas.drawLine(
            center,
            at,
            pen
              ..color = k == 0 ? accent : boost
              ..strokeWidth = k == 0 ? 2 : 4,
          );
          canvas.drawCircle(at, k == 0 ? 2 : 2.5, Paint()..color = pen.color);
        }
      }
    }
    if (rotation)
      for (final j in [1, 0]) {
        final v = values[2][j];
        if (v is num)
          canvas.drawArc(
            Rect.fromCircle(center: center, radius: r + 4),
            -math.pi / 2,
            math.pi * 1.96 * v / limit,
            false,
            pen
              ..color = j == 1 ? boost : accent
              ..strokeWidth = 3,
          );
      }
    canvas.drawCircle(center, 4, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(_Axes old) =>
      old.values != values || old.accent != accent || old.line != line;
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
