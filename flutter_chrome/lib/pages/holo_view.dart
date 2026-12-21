part of 'secondary_pages.dart';

/// Flutter handles the camera and displays the depth-tested GL surface.
class _HoloView extends StatefulWidget {
  const _HoloView(this.id, this.paint, this.preview);
  final String? preview;
  final int id;
  final Color paint;
  @override
  State<_HoloView> createState() => _HoloViewState();
}

class _HoloViewState extends State<_HoloView> {
  late Future<int> mesh;
  Size? viewport;
  bool ready = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    if (size == viewport) return;
    viewport = size;
    final wide = ((size.aspectRatio - .96) / .65).clamp(0.0, 1.0);
    yaw = 2.29 + (math.pi / 2 - 2.29) * wide;
    pitch = .57 - .37 * wide;
    zoom = 1;
    pan = Offset.zero;
    moved = false;
    if (!ready) {
      ready = true;
      mesh = load();
    } else {
      updateCamera();
    }
  }

  int? texture;
  Future<int> load() async {
    final initial = viewport;
    final id = await appCall<int>('terminal.model', {
      'id': widget.id,
      'aspect': viewport!.aspectRatio,
      'color': widget.paint.toARGB32(),
    });
    if (!mounted) {
      await release(id);
    } else {
      texture = id;
      if (viewport != initial) updateCamera();
    }
    return id;
  }

  Future<void> release(int id) =>
      refugeApi.invokeMethod<void>('terminal.model.close', {'texture': id});
  @override
  void dispose() {
    if (texture != null) unawaited(release(texture!));
    super.dispose();
  }

  void updateCamera() {
    if (texture == null) return;
    unawaited(
      refugeApi.invokeMethod<void>('terminal.model.turn', {
        'texture': texture,
        'yaw': yaw,
        'pitch': pitch,
        'zoom': zoom,
        'dx': pan.dx * 2 / viewport!.width,
        'dy': -pan.dy * 2 / viewport!.height,
        'aspect': viewport!.aspectRatio,
      }),
    );
  }

  double yaw = 2.29, pitch = .57, zoom = 1;
  double baseline = 1;
  Offset pan = Offset.zero;
  bool moved = false;
  void reset() => setState(() {
    final wide = viewport!.aspectRatio > 1;
    yaw = wide ? math.pi / 2 : 2.29;
    pitch = wide ? .20 : .57;
    zoom = 1;
    pan = Offset.zero;
    moved = false;
    updateCamera();
  });
  @override
  Widget build(BuildContext context) => FutureBuilder<int>(
    future: mesh,
    builder: (c, s) {
      if (s.hasError)
        return Center(
          child: CupertinoButton(
            onPressed: () => setState(() => mesh = load()),
            child: const RefugeText('重试'),
          ),
        );
      if (!s.hasData) {
        return Stack(
          alignment: Alignment.center,
          children: [
            if (widget.preview case final String url)
              Padding(
                padding: const EdgeInsets.all(20),
                child: networkPhoto(
                  url,
                  fit: BoxFit.contain,
                  cacheWidth: 1000,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            if (widget.preview == null)
              const CupertinoActivityIndicator(color: CupertinoColors.white),
          ],
        );
      }
      final id = s.requireData;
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
              if (e.pointerCount >= 2) {
                // Keep the actual point under the fingers fixed through a pinch.
                final size = viewport!;
                final focal = e.localFocalPoint - size.center(Offset.zero);
                final next = (baseline * e.scale).clamp(.72, 8.0);
                final shifted =
                    focal + (pan - focal + e.focalPointDelta) * (next / zoom);
                final limit = math.max(0.0, next - 1) * size.width * .51;
                pan = Offset(
                  shifted.dx.clamp(-limit, limit),
                  shifted.dy.clamp(-limit, limit),
                );
                zoom = next;
              } else {
                yaw += e.focalPointDelta.dx * .009 / zoom;
                pitch = (pitch + e.focalPointDelta.dy * .009 / zoom).clamp(
                  -1.55,
                  1.55,
                );
              }
              updateCamera();
            }),
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: RadialGradient(
                  radius: .74,
                  colors: [Color(0xff213349), Color(0xff000000)],
                ),
              ),
              child: RotatedBox(
                quarterTurns: viewport!.aspectRatio > 1 ? 1 : 0,
                child: Texture(
                  textureId: id,
                  filterQuality: FilterQuality.medium,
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
