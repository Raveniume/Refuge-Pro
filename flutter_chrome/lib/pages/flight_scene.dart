part of 'secondary_pages.dart';

/// Angles match the same Z-forward model and the 45° / 30° measuring grid.
class _FlightPose {
  const _FlightPose(this.yaw, this.pitch, [this.grid = 0]);
  final double yaw, pitch, grid;
  static _FlightPose forView(String view) => switch (view) {
    'side' => const _FlightPose(math.pi / 2, 0),
    'front' => const _FlightPose(math.pi, 0),
    'back' => const _FlightPose(0, 0),
    'top' => const _FlightPose(math.pi / 2, math.pi / 2),
    _ => const _FlightPose(math.pi * .75, math.pi / 6, 1),
  };

  _FlightPose toward(_FlightPose target, double t) {
    final delta = target.yaw - yaw;
    final shortest = math.atan2(math.sin(delta), math.cos(delta));
    return _FlightPose(
      yaw + shortest * t,
      pitch + (target.pitch - pitch) * t,
      grid + (target.grid - grid) * t,
    );
  }
}

class _FlightTexture {
  _FlightTexture(this.id, this.span, this.aspect);
  final int id;
  // Normalized object bounds, followed by the GL camera's radius fit.
  final List<double> span;
  final double aspect;
  void turn(
    _FlightPose pose, {
    double zoom = 1,
    Offset pan = Offset.zero,
    double? ratio,
  }) {
    unawaited(
      refugeApi.invokeMethod<void>('terminal.model.turn', {
        'texture': id,
        'yaw': pose.yaw,
        'pitch': pose.pitch,
        'zoom': zoom,
        'aspect': ratio ?? aspect,
        'dx': pan.dx,
        'dy': pan.dy,
      }),
    );
  }

  // Use an isotropic scale for all five projections. The full-height texture
  // remains portrait and is cropped only where it has transparent margins.
  Rect rectFor(_FlightPose pose, Rect bounds) {
    final [x, y, z, fit] = span;
    final a = math.cos(pose.yaw).abs(), b = math.sin(pose.yaw).abs();
    final wide = x * a + z * b;
    final high =
        y * math.cos(pose.pitch).abs() +
        (x * b + z * a) * math.sin(pose.pitch).abs();
    final width =
        math.min(bounds.width / wide, bounds.height / high) / (.92 * fit);
    return Rect.fromCenter(
      center: bounds.center,
      width: width,
      height: width / aspect,
    );
  }
}

class _FlightEntry {
  const _FlightEntry(this.model, this.pose, this.rect, this.progress);
  final _FlightTexture model;
  final _FlightPose pose;
  final Rect rect;
  final Animation<double> progress;
}

/// A single camera drives the inline render and the fullscreen viewer.
/// It is kept out of the plate switcher so a turn never cross-fades two ships.
class _FlightDeck extends StatefulWidget {
  const _FlightDeck({
    super.key,
    required this.texture,
    required this.view,
    required this.dims,
    required this.grid,
    required this.legend,
  });
  final _FlightTexture texture;
  final String view;
  final List<double> dims;
  final Widget grid, legend;
  @override
  State<_FlightDeck> createState() => _FlightDeckState();
}

class _FlightDeckState extends State<_FlightDeck>
    with SingleTickerProviderStateMixin {
  late _FlightPose from = _FlightPose.forView(widget.view), to = from;
  late final orbit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 480),
    value: 1,
  )..addListener(_turn);
  _FlightPose get pose =>
      from.toward(to, Curves.easeInOutCubic.transform(orbit.value));
  bool expanded = false;
  bool inOverlay = false;
  final surface = GlobalKey();
  void _turn() {
    if (!expanded) widget.texture.turn(pose);
  }

  @override
  void didUpdateWidget(_FlightDeck old) {
    super.didUpdateWidget(old);
    if (old.view == widget.view && identical(old.texture, widget.texture))
      return;
    final current = pose;
    from = current;
    to = _FlightPose.forView(widget.view);
    if (MediaQuery.disableAnimationsOf(context) ||
        !identical(old.texture, widget.texture)) {
      orbit.value = 1;
    } else {
      orbit.forward(from: 0);
    }
  }

  Future<void> enlarge() async {
    if (expanded) return;
    final box = surface.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final initial = box.localToGlobal(Offset.zero) & box.size;
    final start = pose;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final texture = widget.texture;
    unawaited(
      refugeApi.invokeMethod<void>('terminal.model.detail', {
        'texture': texture.id,
      }),
    );
    orbit.stop();
    expanded = true;
    final route = PageRouteBuilder<void>(
      opaque: false,
      allowSnapshotting: false,
      transitionDuration: reduced
          ? Duration.zero
          : const Duration(milliseconds: 350),
      reverseTransitionDuration: reduced
          ? Duration.zero
          : const Duration(milliseconds: 310),
      pageBuilder: (_, animation, _) {
        final progress = animation.drive(
          CurveTween(curve: Curves.easeInOutCubic),
        );
        return _PreviewStage(
          animateTurn: true,
          progress: progress,
          child: _HoloView(_FlightEntry(texture, start, initial, progress)),
        );
      },
    );
    Navigator.of(context, rootNavigator: true).push(route);
    // The overlay is removed on the last reverse tick. Waiting only for
    // route.completed would leave a frame with neither texture mounted.
    final transition = route.animation!;
    var returned = false;
    // The navigator lays out a new route offstage first. Keep the deck
    // painting until the incoming route actually starts its first tick.
    void takeOver() {
      if (!mounted ||
          returned ||
          inOverlay ||
          route.offstage ||
          transition.value <= 0)
        return;
      transition.removeListener(takeOver);
      setState(() => inOverlay = true);
    }

    void handBack(AnimationStatus status) {
      if (status != AnimationStatus.dismissed || returned || !mounted) return;
      returned = true;
      setState(() {
        expanded = false;
        inOverlay = false;
      });
      _turn();
      if (orbit.value < 1) orbit.forward();
    }

    transition.addStatusListener(handBack);
    transition.addListener(takeOver);
    takeOver();
    await route.completed;
    transition.removeListener(takeOver);
    transition.removeStatusListener(handBack);
    // A route removed directly can complete without a reverse animation.
    handBack(AnimationStatus.dismissed);
  }

  @override
  void dispose() {
    orbit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (c, b) {
      final scale = MediaQuery.textScalerOf(c).scale(13) / 13;
      final size = b.biggest;
      final measured = widget.dims.length == 3;
      final frame = measured
          ? _ShipProjection(
              size,
              widget.dims,
              scale,
              null,
              hull: widget.texture.span,
            ).artwork
          : (Offset.zero & size).deflate(16);
      final open = Rect.fromLTWH(
        16,
        6,
        size.width - 32,
        math.max(24, size.height - (measured ? 68 * scale.clamp(1, 1.4) : 10)),
      );
      return AnimatedBuilder(
        animation: orbit,
        builder: (_, _) {
          final p = pose;
          final bounds = Rect.lerp(open, frame, p.grid)!;
          final rect = widget.texture.rectFor(p, bounds);
          // Rulers describe the settled overview only. Fade before the
          // rotating silhouette can cross the projection's outer edges.
          final rulerAlpha = ((p.grid - .80) / .20).clamp(0.0, 1.0);
          return Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.hardEdge,
            children: [
              if (rulerAlpha > 0)
                Opacity(opacity: rulerAlpha, child: widget.grid),
              if (p.grid < .999)
                Opacity(
                  opacity: (1 - p.grid).clamp(0, 1),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: widget.legend,
                  ),
                ),
              if (!inOverlay)
                Positioned.fromRect(
                  rect: rect,
                  child: Texture(
                    key: surface,
                    textureId: widget.texture.id,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
            ],
          );
        },
      );
    },
  );
}
