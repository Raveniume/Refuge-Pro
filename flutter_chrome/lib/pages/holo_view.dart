part of 'secondary_pages.dart';

/// Data is decoded and simplified on Android. Only a packed, normalized
/// triangle list crosses the channel and the view repaints only on input.
class _HoloView extends StatefulWidget {
  const _HoloView(this.id, this.paint);
  final int id;
  final Color paint;
  @override
  State<_HoloView> createState() => _HoloViewState();
}

class _HoloViewState extends State<_HoloView> {
  late Future<Uint8List> mesh = load();
  Future<Uint8List> load() async {
    final b = await appCall<Uint8List>('terminal.model', {'id': widget.id});
    return b.offsetInBytes % 4 == 0 ? b : Uint8List.fromList(b);
  }

  double yaw = 2.12, pitch = .47, zoom = 1;
  double baseline = 1;
  bool moved = false;
  void reset() => setState(() {
    yaw = 2.12;
    pitch = .47;
    zoom = 1;
    moved = false;
  });
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: mesh,
    builder: (c, s) {
      if (s.hasError)
        return Center(
          child: CupertinoButton(
            onPressed: () => setState(() => mesh = load()),
            child: const RefugeText('重试'),
          ),
        );
      if (!s.hasData)
        return const Center(
          child: CupertinoActivityIndicator(color: CupertinoColors.white),
        );
      final bytes = s.requireData;
      return Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: reset,
            onScaleStart: (_) {
              baseline = zoom;
            },
            onScaleUpdate: (e) => setState(() {
              moved = true;
              yaw += e.focalPointDelta.dx * .012;
              pitch = (pitch + e.focalPointDelta.dy * .012).clamp(-1.55, 1.55);
              zoom = (baseline * e.scale).clamp(.72, 3.6);
            }),
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _MeshPainter(
                  Float32List.view(
                    bytes.buffer,
                    bytes.offsetInBytes,
                    bytes.length ~/ 16 * 3,
                  ),
                  yaw,
                  pitch,
                  zoom,
                  widget.paint,
                ),
              ),
            ),
          ),
          Positioned(
            bottom: MediaQuery.paddingOf(c).bottom + 14,
            left: 20,
            right: 20,
            child: Center(
              child: moved
                  ? CupertinoButton(
                      onPressed: reset,
                      child: const RefugeText('复位'),
                    )
                  : const IgnorePointer(
                      child: RefugeText(
                        '拖动旋转，双指缩放',
                        style: TextStyle(
                          fontSize: 14,
                          color: Color(0xffa9b3c2),
                        ),
                      ),
                    ),
            ),
          ),
        ],
      );
    },
  );
}

class _MeshPainter extends CustomPainter {
  _MeshPainter(this.xyz, this.yaw, this.pitch, this.zoom, this.hull);
  final Float32List xyz;
  final double yaw, pitch, zoom;
  final Color hull;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          radius * .84,
          const [Color(0xff29374c), Color(0xff101923), Color(0xff010203)],
          const [0, .55, 1],
        ),
    );
    final n = xyz.length ~/ 9;
    final paint = Uint32List.view(
      xyz.buffer,
      xyz.offsetInBytes + xyz.lengthInBytes,
      n * 3,
    );
    final sx = math.sin(yaw),
        cx = math.cos(yaw),
        sy = math.sin(pitch),
        cy = math.cos(pitch);
    final scale = radius * .83 * zoom;
    final transformed = Float32List(xyz.length);
    final depth = Float32List(n);
    for (int i = 0; i < xyz.length; i += 3) {
      final x = xyz[i], y = xyz[i + 1], z = xyz[i + 2];
      final d = z * cx - x * sx;
      transformed[i] = x * cx + z * sx;
      transformed[i + 1] = y * cy - d * sy;
      transformed[i + 2] = y * sy + d * cy;
      depth[i ~/ 9] += transformed[i + 2];
    }
    final order = List.generate(n, (i) => i)
      ..sort((a, b) => depth[a].compareTo(depth[b]));
    final xy = Float32List(n * 6);
    final colors = Int32List(n * 3);
    for (int j = 0; j < n; j++) {
      final i = order[j] * 9;
      final p = transformed;
      final a = p[i + 3] - p[i],
          b = p[i + 4] - p[i + 1],
          d = p[i + 5] - p[i + 2];
      final e = p[i + 6] - p[i],
          f = p[i + 7] - p[i + 1],
          g = p[i + 8] - p[i + 2];
      final nx = b * g - d * f, ny = d * e - a * g, nz = a * f - b * e;
      final l = math.sqrt(nx * nx + ny * ny + nz * nz);
      final normal = l < 1e-10 ? 0.0 : (nz < 0 ? -1 : 1) / l;
      final diffuse = math.max(0.0, (-.45 * nx + .78 * ny + .42 * nz) * normal);
      final rim = math.pow(1 - nz * normal, 3).toDouble();
      final spec = math.pow(
        math.max(0.0, (-.25 * nx + .43 * ny + .86 * nz) * normal),
        16,
      );
      final light = .55 + .53 * diffuse;
      final shine = (48 * spec + 28 * rim).round();
      for (int v = 0; v < 3; v++) {
        xy[j * 6 + v * 2] = center.dx + p[i + v * 3] * scale;
        xy[j * 6 + v * 2 + 1] = center.dy - p[i + v * 3 + 1] * scale;
        final sample = paint[order[j] * 3 + v];
        int tone(int shift, double base, int fill) {
          final pigment = sample == 0
              ? base * 208
              : ((sample >> shift) & 255) * .87 + base * 31;
          return (pigment * light + shine + fill).round().clamp(0, 255);
        }

        colors[j * 3 + v] =
            0xff000000 |
            (tone(16, hull.r, 0) << 16) |
            (tone(8, hull.g, 3) << 8) |
            tone(0, hull.b, 8);
      }
    }
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      xy,
      colors: colors,
    );
    canvas.drawVertices(vertices, BlendMode.dst, Paint()..isAntiAlias = true);
    vertices.dispose();
  }

  @override
  bool shouldRepaint(_MeshPainter old) =>
      old.xyz.buffer != xyz.buffer ||
      old.yaw != yaw ||
      old.pitch != pitch ||
      old.zoom != zoom ||
      old.hull != hull;
}
