part of 'secondary_pages.dart';

String _metres(double v) =>
    '${v.toString().replaceFirst(RegExp(r"\.0$"), "")} m';

/// The diagram, the render and the rulers share a projection. Never skew the
/// artwork to force a ship silhouette to fill its bounding volume.
class _MeasuredShip extends StatefulWidget {
  const _MeasuredShip({
    required this.dims,
    required this.render,
    required this.alternate,
    required this.expanded,
    this.gridOnly = false,
    this.hull,
  });
  final List<double> dims;
  final RecordMap? render, alternate;
  final bool expanded, gridOnly;
  final List<double>? hull;

  @override
  State<_MeasuredShip> createState() => _MeasuredShipState();
}

class _MeasuredShipState extends State<_MeasuredShip> {
  int attempt = 0;
  @override
  Widget build(BuildContext context) {
    final dims = widget.dims,
        render = widget.render,
        alternate = widget.alternate,
        expanded = widget.expanded;
    final theme = prism.Theme.of(context);
    final dark = expanded || theme.brightness == Brightness.dark;
    final tint = Color.lerp(
      dark ? const Color(0xff82caff) : const Color(0xff206a9b),
      theme.colorScheme.primary,
      .24,
    )!;
    final ink = dark ? const Color(0xffeff6ff) : const Color(0xff132943);

    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (c, box) {
          final bounds = box.biggest;
          final scale = MediaQuery.textScalerOf(c).scale(13) / 13;
          final layout = _ShipProjection(
            bounds,
            dims,
            scale,
            (render?['isoToTop'] as num?)?.toDouble(),
            hull: widget.hull,
          );
          Widget scene(Widget? image) {
            final empty = image == null && !widget.gridOnly;
            return Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _ProjectionFloor(layout, tint, dark, empty),
                ),
                // Drafting marks belong to the grid. The opaque hull occludes them.
                CustomPaint(painter: _RulerLines(layout, tint, dark)),
                if (image != null)
                  Positioned.fromRect(
                    rect: layout.artwork,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Transform.translate(
                          offset: Offset(0, layout.lift),
                          child: ImageFiltered(
                            imageFilter: ui.ImageFilter.blur(
                              sigmaX: 6,
                              sigmaY: 6,
                            ),
                            child: ColorFiltered(
                              colorFilter: ColorFilter.mode(
                                Color.fromRGBO(0, 8, 18, dark ? .76 : .38),
                                BlendMode.srcIn,
                              ),
                              child: image,
                            ),
                          ),
                        ),
                        image,
                      ],
                    ),
                  ),
                for (final (i, key) in ['长', '宽', '高'].indexed)
                  _measurement(c, layout, i, key, ink),
              ],
            );
          }

          Widget placeholder({bool retry = false}) => Stack(
            fit: StackFit.expand,
            children: [
              scene(null),
              Center(
                child: retry
                    ? CupertinoButton(
                        onPressed: () async {
                          for (final row in [render, alternate]) {
                            if (row == null) continue;
                            final url = field(row, 'preview');
                            if (url.startsWith('https://'))
                              await photoProvider(url, 1000).evict();
                          }
                          if (mounted) setState(() => attempt++);
                        },
                        child: const RefugeText('重新加载'),
                      )
                    : const PhotoLoading(),
              ),
            ],
          );
          Widget load(RecordMap? record, {RecordMap? fallback}) {
            final url = record == null ? '' : field(record, 'preview');
            if (url.isEmpty)
              return fallback == null ? scene(null) : load(fallback);
            return networkPhoto(
              url,
              cacheWidth: 1000,
              fit: BoxFit.contain,
              frameBuilder: (_, child, frame, sync) =>
                  frame == null && !sync ? placeholder() : scene(child),
              errorBuilder: (_, _, _) =>
                  fallback == null ? placeholder(retry: true) : load(fallback),
            );
          }

          if (widget.gridOnly) return scene(null);
          return KeyedSubtree(
            key: ValueKey(attempt),
            child: load(render, fallback: alternate),
          );
        },
      ),
    );
  }

  Widget _measurement(
    BuildContext c,
    _ShipProjection layout,
    int i,
    String name,
    Color ink,
  ) {
    final anchor = layout.labels[i];
    final width = i == 2 ? layout.heightLabelWidth : layout.labelWidth;
    final factor = (MediaQuery.textScalerOf(c).scale(13) / 13).clamp(1.0, 1.4);
    final label = interfaceLabel(c, name);
    return Positioned(
      left: anchor.dx - width / 2,
      top: anchor.dy - 19 * factor,
      width: width,
      height: 38 * factor,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RefugeText(
              label,
              style: TextStyle(
                color: ink.withValues(alpha: .77),
                fontSize: 11,
                height: 1.18,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 2),
            RefugeText(
              _metres(widget.dims[i]),
              style: TextStyle(
                fontSize: widget.expanded ? 16 : 14,
                height: 1.16,
                color: ink,
                fontWeight: FontWeight.w700,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShipProjection {
  _ShipProjection(
    this.size,
    List<double> dimensions,
    double textScale,
    double? isoToTop, {
    List<double>? hull,
  }) {
    // The label values are the catalog measurements. Fit the guides to
    // the actual deployed hull and its XYZ extents in the same camera.
    final [length, width, height] = hull == null
        ? dimensions
        : [hull[2], hull[0], hull[1]];
    final scale = textScale.clamp(1.0, 1.4);
    labelWidth = math.min(size.width * .265, 76 * scale);
    heightLabelWidth = math.min(
      labelWidth,
      math.max(48.0, _metres(dimensions[2]).length * 9.5) * scale,
    );
    // Symmetric ground axes match the bow-left fleet illustrations. Leave
    // room for the measurement at the right edge and below both floor axes.
    // Orthographic projection at 45° azimuth and 30° elevation.
    const groundX = .70710678, groundY = .35355339, up = .86602540;
    final w = (length + width) * groundX;
    final h = (length + width) * groundY + height * up;
    final available = Rect.fromLTRB(
      18,
      14,
      size.width - heightLabelWidth - 30,
      size.height - 47 * scale - 6,
    );
    final unit = math.min(available.width / w, available.height / h);
    along = Offset(groundX, -groundY) * length * unit;
    across = Offset(groundX, groundY) * width * unit;
    rise = Offset(0, -up * height * unit);
    final frame = Rect.fromCenter(
      center: available.center,
      width: w * unit,
      height: h * unit,
    );
    base = Offset(frame.left, frame.bottom - across.dy);
    lift = (rise.distance * .30).clamp(6, 18);
    // Hangar Link specifies the visible span of the angled render in
    // units of its top view. Preserve the source aspect ratio inside it.
    final span = isoToTop != null && isoToTop.isFinite && isoToTop > 0
        ? length * isoToTop * unit
        : frame.width;
    artwork = Rect.fromCenter(
      center: frame.center,
      width: math.min(span, frame.width) * .96,
      height: frame.height * .96,
    );
    final corner = base + across;
    final far = corner + along;
    final gap = 31 * scale;
    final left = (base + across * .5 + Offset(-10, gap));
    final right = (corner + along * .5 + Offset(13, gap));
    Offset safe(Offset p) => Offset(
      p.dx.clamp(labelWidth * .5 + 2, size.width - labelWidth * .5 - 2),
      p.dy.clamp(19 * scale, size.height - 19 * scale - 2),
    );
    final a = safe(left), b = safe(right);
    final extra = math.max(0.0, (labelWidth + 4 - (b.dx - a.dx)) * .5);
    final heightX = math.min(
      far.dx + 17 + heightLabelWidth / 2,
      size.width - heightLabelWidth / 2 - 12,
    );
    labels = [
      safe(b + Offset(extra, 0)),
      safe(a - Offset(extra, 0)),
      Offset(heightX, safe(far + rise * .5).dy),
    ];
  }
  final Size size;
  late final Offset base, along, across, rise;
  late final Rect artwork;
  late final double labelWidth, heightLabelWidth, lift;
  late final List<Offset> labels;
}

class _ProjectionFloor extends CustomPainter {
  const _ProjectionFloor(this.g, this.tint, this.dark, this.empty);
  final _ShipProjection g;
  final Color tint;
  final bool dark, empty;
  @override
  void paint(Canvas canvas, Size size) {
    final a = g.along, b = g.across, z = g.rise, o = g.base;
    final center = g.artwork.center;
    final extent = size.longestSide * .54;
    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(center, extent, [
          tint.withValues(alpha: dark ? .22 : .17),
          tint.withValues(alpha: 0),
        ]),
    );
    // A softly faded grid gives the underside a visual reference without
    // putting a high-contrast texture behind text or transparent hull edges.
    final pole = center + Offset(0, g.lift);
    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .65
      ..shader = ui.Gradient.radial(pole, extent * .90, [
        tint.withValues(alpha: dark ? .33 : .38),
        tint.withValues(alpha: 0),
      ]);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final axis in [a, b]) {
      final v = axis / axis.distance;
      final n = Offset(-v.dy, v.dx);
      for (var i = -12; i <= 12; i++) {
        final p = o + n * (i * 14.0);
        canvas.drawLine(
          p - v * size.longestSide * 2,
          p + v * size.longestSide * 2,
          grid,
        );
      }
    }
    canvas.restore();
    // Fade only the atmospheric wash and grid into the actual parent material.
    // Dimensions and the ship keep full opacity, including in the full-screen view.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height),
          const [
            Color(0x00000000),
            Color(0xff000000),
            Color(0xff000000),
            Color(0x00000000),
          ],
          const [0, .22, .78, 1],
        ),
    );
    canvas.restore();
    Path face(Offset p, Offset u, Offset v) =>
        Path()..addPolygon([p, p + u, p + u + v, p + v], true);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .9
      ..color = tint.withValues(alpha: dark ? .51 : .55);
    final ground = face(o, a, b);
    canvas.drawPath(
      ground,
      Paint()..color = tint.withValues(alpha: dark ? .085 : .075),
    );
    canvas.drawPath(ground, line);
    if (empty) {
      canvas.drawPath(
        face(o, b, z),
        Paint()..color = tint.withValues(alpha: .21),
      );
      canvas.drawPath(
        face(o + b, a, z),
        Paint()..color = tint.withValues(alpha: .36),
      );
      canvas.drawPath(
        face(o + z, a, b),
        Paint()..color = tint.withValues(alpha: .12),
      );
      canvas.drawPath(face(o + z, a, b), line);
    }
    for (final p in [o, o + a, o + b, o + a + b]) {
      final top = p + z;
      if (empty)
        canvas.drawLine(p, top, line);
      else {
        for (double t = 0; t < z.distance; t += 5) {
          canvas.drawLine(
            p - Offset(0, t),
            p - Offset(0, math.min(t + 2.3, z.distance)),
            line,
          );
        }
      }
      final v = p == o || p == o + b ? a : -a;
      final u = p == o || p == o + a ? b : -b;
      for (final axis in [v, u]) {
        canvas.drawLine(
          top,
          top + axis * math.min(.25, 10 / axis.distance),
          line,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ProjectionFloor old) =>
      g != old.g || tint != old.tint || dark != old.dark || empty != old.empty;
}

class _RulerLines extends CustomPainter {
  const _RulerLines(this.g, this.tint, this.dark);
  final _ShipProjection g;
  final Color tint;
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final color = Color.lerp(
      tint,
      dark ? CupertinoColors.white : CupertinoColors.black,
      .15,
    )!;
    final stroke = Paint()
      ..strokeWidth = 1
      ..color = color.withValues(alpha: .83);
    final spot = Paint()..color = color;
    void ruler(Offset start, Offset vec, Offset shift) {
      final from = start + shift;
      final end = from + vec;
      canvas.drawLine(from, end, stroke);
      for (final point in [from, end]) {
        canvas.drawLine(point - shift * .38, point + shift * .38, stroke);
        canvas.drawCircle(point, 1.65, spot);
      }
    }

    ruler(g.base, g.across, const Offset(-5, 7));
    ruler(g.base + g.across, g.along, const Offset(5, 7));
    ruler(g.base + g.across + g.along, g.rise, const Offset(9, 0));
  }

  @override
  bool shouldRepaint(_RulerLines old) =>
      g != old.g || tint != old.tint || dark != old.dark;
}
