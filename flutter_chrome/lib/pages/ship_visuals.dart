part of 'secondary_pages.dart';

const _viewNames = {
  'oblique': '总览',
  'top': '俯视',
  'side': '侧视',
  'front': '正视',
  'back': '后视',
  'iso': '总览',
};

class _ShipViews extends StatefulWidget {
  const _ShipViews({super.key, required this.visuals});
  final RecordMap visuals;
  @override
  State<_ShipViews> createState() => _ShipViewsState();
}

class _ShipViewsState extends State<_ShipViews> {
  String angle = 'size';
  static int _nextTicket = 0;
  final _deck = GlobalKey<_FlightDeckState>();
  _FlightTexture? _live;
  int? _ticket;
  bool _openWhenReady = false;
  bool _failed = false;

  void _release() {
    final ticket = _ticket;
    _ticket = null;
    _live = null;
    _openWhenReady = false;
    _failed = false;
    if (ticket != null) {
      unawaited(
        refugeApi.invokeMethod<void>('terminal.model.close', {
          'request': ticket,
        }),
      );
    }
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _prepare();
  }

  @override
  void didUpdateWidget(_ShipViews old) {
    super.didUpdateWidget(old);
    if (old.visuals['modelId'] != widget.visuals['modelId'] ||
        old.visuals['flightClass'] != widget.visuals['flightClass'] ||
        old.visuals['flightBuild'] != widget.visuals['flightBuild']) {
      _release();
      angle = 'size';
    }
    _prepare();
  }

  // The card owns the only request from the first frame until this route
  // leaves. A tap on a loading card joins it instead of starting a viewer.
  void _prepare() {
    if (_deck.currentState?.expanded == true) return;
    if (ModalRoute.isCurrentOf(context) == false) {
      _release();
      return;
    }
    final model = widget.visuals['modelId'];
    if (model is! int || _ticket != null || _failed) return;
    final ticket = _ticket = ++_nextTicket;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _ticket == ticket) unawaited(_load(model, ticket));
    });
  }

  Future<void> _load(int model, int ticket) async {
    final viewport = MediaQuery.sizeOf(context);
    final aspect = viewport.shortestSide / viewport.longestSide;
    final pose = _FlightPose.forView(angle);
    final visuals = widget.visuals;
    try {
      final data = await appMap('terminal.model.open', {
        'request': ticket,
        'id': model,
        if (visuals['flightClass'] != null) ...{
          'flightClass': visuals['flightClass'],
          'flightBuild': visuals['flightBuild'],
        },
        'color': _modelPaint(visuals).toARGB32(),
        'yaw': pose.yaw,
        'pitch': pose.pitch,
        'aspect': aspect,
      });
      if (!mounted || _ticket != ticket) return;
      final id = data['texture'];
      final span = (data['frame'] as List? ?? const [])
          .whereType<num>()
          .map((v) => v.toDouble())
          .toList();
      if (id is! int ||
          span.length != 4 ||
          span.any((n) => n <= 0 || !n.isFinite)) {
        throw const FormatException('Invalid ship preview');
      }
      final texture = _FlightTexture(id, span, aspect);
      final current = _FlightPose.forView(angle);
      if (pose.yaw != current.yaw || pose.pitch != current.pitch) {
        texture.turn(current);
      }
      setState(() => _live = texture);
      if (_openWhenReady) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _ticket != ticket || !_openWhenReady) return;
          _openWhenReady = false;
          _deck.currentState?.enlarge();
        });
      }
    } on Exception {
      if (!mounted || _ticket != ticket) return;
      setState(() {
        _release();
        _failed = true;
      });
    }
  }

  void _open() {
    final deck = _deck.currentState;
    if (deck != null) {
      unawaited(deck.enlarge());
      return;
    }
    setState(() {
      _openWhenReady = !_openWhenReady;
      _failed = false;
      _prepare();
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.visuals;
    final cs = prism.Theme.of(context).colorScheme;
    final dims = (data['dimensions'] as List? ?? const [])
        .whereType<num>()
        .map((v) => v.toDouble())
        .toList();
    final measured = dims.length == 3 && dims.every((v) => v > 0 && v.isFinite);
    final angles = <String, RecordMap>{
      for (final photo in records(data['views'])) field(photo, 'angle'): photo,
    };
    final render = angles['oblique'] ?? angles['iso'];
    final live = _live;
    final modelId = data['modelId'];
    final entries = <String, RecordMap>{
      if (modelId is int || measured || render != null)
        'size': render ?? const {},
      for (final key in ['top', 'side', 'front', 'back'])
        if (modelId is int || angles.containsKey(key))
          key: angles[key] ?? const {},
    };
    if (entries.isEmpty) return const SizedBox.shrink();
    final current = entries.containsKey(angle) ? angle : entries.keys.first;
    final photo = entries[current]!;
    final size = current == 'size' && measured;
    Widget diagram({bool expanded = false}) => _MeasuredShip(
      dims: dims,
      render: render,
      alternate: angles['oblique'] == null ? null : angles['iso'],
      expanded: expanded,
    );
    void enlarge() {
      if (modelId is int) return _open();
      if (size) {
        _fullScreen(
          context,
          InteractiveViewer(
            maxScale: 6,
            child: Center(
              child: AspectRatio(
                aspectRatio: 1.32,
                child: diagram(expanded: true),
              ),
            ),
          ),
        );
      } else {
        _viewPhoto(context, photo);
      }
    }

    final legend = measured
        ? Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Row(
              children: [
                for (final (i, k) in ['长', '宽', '高'].indexed)
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RefugeText(
                          k,
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        RefugeText(
                          _metres(dims[i]),
                          style: TextStyle(
                            fontSize: 15,
                            color: cs.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          )
        : const SizedBox.shrink();
    return PopScope(
      canPop: !_openWhenReady || live != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted && _openWhenReady && _live == null) {
          setState(() => _openWhenReady = false);
        }
      },
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(20),
        child: ColoredBox(
          color: cs.surfaceContainer,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 4, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: RefugeText(
                        '舰船视图',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    if (modelId is int)
                      _modelButton(
                        context,
                        onOpen: _open,
                        waiting: _openWhenReady && live == null,
                        retry: _failed,
                      ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: enlarge,
                      child: Icon(
                        CupertinoIcons.arrow_up_left_arrow_down_right,
                        size: 18,
                        color: cs.primary,
                        semanticLabel: interfaceLabel(context, '查看大图'),
                      ),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: enlarge,
                onHorizontalDragEnd: (details) {
                  final speed = details.primaryVelocity ?? 0;
                  if (speed.abs() < 40) return;
                  final index = entries.keys.toList().indexOf(current);
                  final next = index + (speed < 0 ? 1 : -1);
                  if (next >= 0 && next < entries.length) {
                    setState(() => angle = entries.keys.elementAt(next));
                  }
                },
                child: AspectRatio(
                  aspectRatio: measured ? 1.38 : 1.85,
                  child: live != null
                      ? _FlightDeck(
                          key: _deck,
                          texture: live,
                          view: current,
                          dims: measured ? dims : const [],
                          legend: legend,
                          grid: measured
                              ? _MeasuredShip(
                                  dims: dims,
                                  render: null,
                                  alternate: null,
                                  expanded: false,
                                  gridOnly: true,
                                  hull: live.span,
                                )
                              : const SizedBox.shrink(),
                        )
                      : AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          child: SizedBox.expand(
                            key: ValueKey(current),
                            child:
                                modelId is int &&
                                    field(photo, 'preview').isEmpty
                                ? Center(
                                    child: _failed
                                        ? CupertinoButton(
                                            onPressed: _open,
                                            child: const RefugeText('重新加载'),
                                          )
                                        : const PhotoLoading(),
                                  )
                                : size
                                ? diagram()
                                : Column(
                                    children: [
                                      Expanded(
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 18,
                                            vertical: 4,
                                          ),
                                          child: _preview(
                                            photo,
                                            fit: BoxFit.contain,
                                            width: 700,
                                          ),
                                        ),
                                      ),
                                      if (measured) legend,
                                    ],
                                  ),
                          ),
                        ),
                ),
              ),
              if (entries.length > 1)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                  child: LayoutBuilder(
                    builder: (ctx, b) {
                      final narrow =
                          b.maxWidth / entries.length <
                          MediaQuery.textScalerOf(ctx).scale(14) *
                              (Localizations.localeOf(ctx).languageCode == "en"
                                  ? 4.8
                                  : 3.3);
                      final labels = [
                        for (final name in entries.keys)
                          _viewNames[name] ?? '总览',
                      ];
                      final picker = RefugeSegments(
                        labels: labels,
                        value: entries.keys.toList().indexOf(current),
                        onChanged: (n) =>
                            setState(() => angle = entries.keys.elementAt(n)),
                      );
                      if (!narrow) return picker;
                      return Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        alignment: WrapAlignment.center,
                        children: [
                          for (final (index, label) in labels.indexed)
                            CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(44, 44),
                              onPressed: () => picker.onChanged(index),
                              child: RefugeControlCapsule(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  child: RefugeText(
                                    label,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color:
                                          current ==
                                              entries.keys.elementAt(index)
                                          ? cs.primary
                                          : cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _visit(BuildContext c, String url) async {
  if (!url.startsWith('https://')) return;
  try {
    await appCall('app.openUrl', {'url': url});
  } on Exception catch (e) {
    if (c.mounted) await notice(c, '无法打开链接', errorText(e));
  }
}

Widget _preview(
  RecordMap row, {
  BoxFit fit = BoxFit.cover,
  int width = 420,
  Widget? fallback,
}) {
  final url = field(row, 'preview');
  final blank =
      fallback ??
      Center(
        child: Icon(
          url.isEmpty ? CupertinoIcons.arrow_up_right : CupertinoIcons.photo,
          size: 24,
          color: CupertinoColors.systemGrey,
        ),
      );
  if (url.isEmpty) return blank;
  final id = row['plate'] as int?;
  final local = id == null
      ? null
      : _LocalPlate(
          key: ValueKey('$id/${row["angle"]}'),
          id: id,
          angle: field(row, 'angle'),
          fallback: blank,
          fit: fit,
        );
  return networkPhoto(
    url,
    width: double.infinity,
    height: double.infinity,
    fit: fit,
    cacheWidth: width,
    placeholder: local ?? const PhotoLoading(),
    errorBuilder: (_, _, _) => local ?? blank,
  );
}

Future<void> _fullScreen(
  BuildContext c,
  Widget body, {
  bool animateTurn = true,
}) => Navigator.of(c, rootNavigator: true).push<void>(
  PageRouteBuilder<void>(
    transitionDuration: MediaQuery.disableAnimationsOf(c)
        ? Duration.zero
        : const Duration(milliseconds: 180),
    reverseTransitionDuration: MediaQuery.disableAnimationsOf(c)
        ? Duration.zero
        : const Duration(milliseconds: 150),
    transitionsBuilder: (_, a, _, child) =>
        FadeTransition(opacity: a, child: child),
    pageBuilder: (ctx, _, _) =>
        _PreviewStage(animateTurn: animateTurn, child: body),
  ),
);

/// Rotate just the preview, including its hit testing and safe insets. The
/// surrounding route keeps its original orientation and scroll position.
class _PreviewStage extends StatefulWidget {
  const _PreviewStage({
    required this.child,
    required this.animateTurn,
    this.progress,
  });
  final Animation<double>? progress;
  final Widget child;
  final bool animateTurn;
  @override
  State<_PreviewStage> createState() => _PreviewStageState();
}

class _PreviewStageState extends State<_PreviewStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  bool rotated = false;

  void toggle() {
    setState(() => rotated = !rotated);
    final end = rotated ? 1.0 : 0.0;
    if (!widget.animateTurn || MediaQuery.disableAnimationsOf(context)) {
      turn.value = end;
    } else {
      turn.animateTo(end, curve: Curves.easeInOutCubic);
    }
  }

  @override
  void dispose() {
    turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final media = MediaQuery.of(c);
    final landscape = (media.orientation == Orientation.landscape) != rotated;
    Widget action(String name, IconData icon, VoidCallback onTap) =>
        CupertinoButton(
          minimumSize: const Size(44, 44),
          padding: EdgeInsets.zero,
          onPressed: onTap,
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xc0313236),
              border: Border.all(color: const Color(0x24ffffff), width: .6),
            ),
            child: Icon(
              icon,
              size: 20,
              color: CupertinoColors.white,
              semanticLabel: interfaceLabel(c, name),
            ),
          ),
        );
    return ColoredBox(
      color: widget.progress == null
          ? CupertinoColors.black
          : const Color(0x00000000),
      child: ClipRect(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final screen = constraints.biggest;
            return AnimatedBuilder(
              animation: Listenable.merge([turn, ?widget.progress]),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  widget.child,
                  FadeTransition(
                    opacity: widget.progress ?? kAlwaysCompleteAnimation,
                    child: SafeArea(
                      child: Align(
                        alignment: AlignmentDirectional.topEnd,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(
                            top: 6,
                            end: 14,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              action(
                                landscape ? '切换到竖屏' : '切换到横屏',
                                rotated
                                    ? CupertinoIcons.rotate_left
                                    : CupertinoIcons.rotate_right,
                                toggle,
                              ),
                              const SizedBox(width: 6),
                              action(
                                '关闭',
                                CupertinoIcons.xmark,
                                () => Navigator.pop(c),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              builder: (c, child) {
                final t = turn.value * (widget.progress?.value ?? 1);
                final size = Size.lerp(screen, screen.flipped, t)!;
                EdgeInsets insets(EdgeInsets e) => EdgeInsets.lerp(
                  e,
                  EdgeInsets.fromLTRB(e.top, e.right, e.bottom, e.left),
                  t,
                )!;
                return OverflowBox(
                  minWidth: size.width,
                  maxWidth: size.width,
                  minHeight: size.height,
                  maxHeight: size.height,
                  child: Transform.rotate(
                    angle: t * math.pi / 2,
                    child: MediaQuery(
                      data: media.copyWith(
                        size: size,
                        padding: insets(media.padding),
                        viewPadding: insets(media.viewPadding),
                        systemGestureInsets: insets(media.systemGestureInsets),
                      ),
                      child: child!,
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

Future<void> _viewPhoto(BuildContext c, RecordMap row) {
  if (field(row, 'url').isEmpty) {
    if (field(row, 'preview').isEmpty) return _visit(c, field(row, 'source'));
    return _fullScreen(
      c,
      InteractiveViewer(
        maxScale: 6,
        child: _preview(
          row,
          fit: BoxFit.contain,
          fallback: Center(
            child: CupertinoButton(
              onPressed: () => _visit(c, field(row, 'source')),
              child: const RefugeText('查看原作'),
            ),
          ),
        ),
      ),
    );
  }
  return _fullScreen(c, _PhotoCanvas(row: row));
}

class _PhotoCanvas extends StatefulWidget {
  const _PhotoCanvas({required this.row});
  final RecordMap row;
  @override
  State<_PhotoCanvas> createState() => _PhotoCanvasState();
}

class _PhotoCanvasState extends State<_PhotoCanvas> {
  final transform = TransformationController();
  Offset focus = Offset.zero;
  late Future<File> file = fetch();
  late final String key = photoCacheKey(field(widget.row, 'url'), null);
  @override
  void initState() {
    super.initState();
    RefugePhotoCache.shared.retainPhoto(key);
  }

  Future<File> fetch() async {
    final url = field(widget.row, 'url');
    final cache = RefugePhotoCache.shared;
    final result = await cache.getSingleFile(
      url,
      key: photoCacheKey(url, null),
    );
    if (!mounted) unawaited(cache.trim().catchError((Object _) {}));
    return result;
  }

  @override
  void dispose() {
    RefugePhotoCache.shared.releasePhoto(key);
    transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final preview = _preview(widget.row, fit: BoxFit.contain, width: 700);
    final source = field(widget.row, 'source');
    Widget failed() => Stack(
      fit: StackFit.expand,
      children: [
        preview,
        SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: CupertinoButton(
              onPressed: source.isNotEmpty
                  ? () => _visit(c, source)
                  : () => setState(() => file = fetch()),
              child: RefugeText(
                source.isNotEmpty ? '查看原作' : '重试',
                style: const TextStyle(color: CupertinoColors.white),
              ),
            ),
          ),
        ),
      ],
    );
    return GestureDetector(
      onDoubleTapDown: (d) => focus = d.localPosition,
      onDoubleTap: () {
        transform.value = transform.value.getMaxScaleOnAxis() > 1.01
            ? Matrix4.identity()
            : (Matrix4.identity()
                ..translateByDouble(-2 * focus.dx, -2 * focus.dy, 0, 1)
                ..scaleByDouble(3, 3, 1, 1));
      },
      child: InteractiveViewer(
        transformationController: transform,
        maxScale: 12,
        child: field(widget.row, 'url').startsWith('assets/flight_views/')
            ? preview
            : FutureBuilder<File>(
                future: file,
                builder: (c, snap) {
                  if (snap.hasError) return failed();
                  if (!snap.hasData)
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        preview,
                        const Align(
                          alignment: Alignment.bottomCenter,
                          child: SafeArea(
                            child: Padding(
                              padding: EdgeInsets.all(18),
                              child: CupertinoActivityIndicator(
                                color: CupertinoColors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  return _ZoomLayers(
                    file: snap.requireData,
                    transform: transform,
                    preview: preview,
                    title: field(widget.row, 'title'),
                    failure: failed(),
                  );
                },
              ),
      ),
    );
  }
}

List<Widget> _relatedImages(
  BuildContext context,
  List<RecordMap> items,
  bool vehicle,
  List<RecordMap> works,
) {
  final colors = prism.Theme.of(context).colorScheme;
  return [
    inset(
      Row(
        children: [
          const Expanded(child: SectionLabel('相关图片')),
          if (vehicle)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              onPressed: () => openPage(context, const _ArtistPage()),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RefugeText(
                    'vmxeo  ${interfaceLabel(context, '图库')}',
                    style: TextStyle(fontSize: 14, color: colors.primary),
                  ),
                  const SizedBox(width: 3),
                  const Icon(CupertinoIcons.chevron_right, size: 14),
                ],
              ),
            ),
        ],
      ),
      top: 12,
      bottom: 8,
    ),
    if (works.isNotEmpty)
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.builder(
          itemCount: works.length,
          itemBuilder: (c, i) {
            final work = works[i];
            final width = (work['width'] as num?) ?? 0;
            final height = (work['height'] as num?) ?? 0;
            final title = field(work, 'title');
            final first = i == 0 || works[i - 1]['postId'] != work['postId'];
            final source = field(work, 'source');
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (first)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                      child: RefugeText(
                        title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  Semantics(
                    label: title,
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _viewPhoto(c, work),
                      onLongPress: source.isEmpty
                          ? null
                          : () => _visit(c, source),
                      child: ClipRSuperellipse(
                        borderRadius: BorderRadius.circular(16),
                        child: ColoredBox(
                          color: colors.surfaceContainer,
                          child: AspectRatio(
                            aspectRatio: width > 0 && height > 0
                                ? width / height
                                : 16 / 9,
                            child: _preview(
                              work,
                              width: 1080,
                              fit: BoxFit.contain,
                              fallback: Center(
                                child: RefugeText(
                                  '查看原作',
                                  style: TextStyle(color: colors.primary),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    if (items.isNotEmpty) _photoGrid(items),
  ];
}

Widget _photoGrid(List<RecordMap> items, {bool titles = false}) =>
    SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverGrid.builder(
        itemCount: items.length,
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 265,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: titles ? 1.2 : 1.52,
        ),
        itemBuilder: (c, i) {
          final row = items[i];
          final url = field(row, 'url');
          final title = field(row, 'title');
          final colors = prism.Theme.of(c).colorScheme;
          final showTitle = titles || url.isEmpty;
          return Semantics(
            button: true,
            label: title,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _viewPhoto(c, row),
              onLongPress: field(row, 'source').isEmpty
                  ? null
                  : () => _visit(c, field(row, 'source')),
              child: ClipRSuperellipse(
                borderRadius: BorderRadius.circular(14),
                child: ColoredBox(
                  color: colors.surfaceContainer,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _preview(
                              row,
                              fallback: url.isEmpty
                                  ? ColoredBox(
                                      color: colors.surfaceContainerHigh,
                                      child: Center(
                                        child: RefugeText(
                                          'Ko-fi',
                                          style: TextStyle(
                                            color: colors.primary,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    )
                                  : null,
                            ),
                            if (url.isEmpty)
                              const PositionedDirectional(
                                end: 6,
                                top: 6,
                                child: Icon(
                                  CupertinoIcons.arrow_up_right_square_fill,
                                  size: 20,
                                  color: CupertinoColors.white,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (showTitle)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                          child: RefugeText(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.onSurface,
                              fontSize: 13,
                              height: 1.2,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );

class _ArtistPage extends StatefulWidget {
  const _ArtistPage();
  @override
  State<_ArtistPage> createState() => _ArtistPageState();
}

class _ArtistPageState extends State<_ArtistPage> {
  late final works = appMap('terminal.gallery');
  String query = '';
  @override
  Widget build(BuildContext context) => FutureBuilder<RecordMap>(
    future: works,
    builder: (context, result) {
      final data = result.data ?? const <String, dynamic>{};
      final shown = records(data['items'])
          .where(
            (r) => [
              r['title'],
              r['names'],
              r['alias'],
            ].join(' ').toLowerCase().contains(query.toLowerCase().trim()),
          )
          .toList();
      return SecondaryPage(
        title: 'vmxeo',
        back: true,
        searchLabel: '搜索图片',
        onQuery: (q) => setState(() => query = q),
        slivers: [
          inset(
            Row(
              children: [
                Expanded(child: SectionLabel('${shown.length} 项')),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: () => _visit(
                    context,
                    field(data, 'source', 'https://ko-fi.com/vmxeo/gallery'),
                  ),
                  child: const RefugeText('查看画廊'),
                ),
              ],
            ),
          ),
          if (shown.isNotEmpty)
            _photoGrid(shown, titles: true)
          else if (result.connectionState == ConnectionState.done)
            inset(const SectionLabel('没有符合条件的结果')),
        ],
      );
    },
  );
}

/// A bounded base texture continues to pan at frame rate while the stationary
/// viewport is refined from the cached file. Stale regions never replace a new one.
class _ZoomLayers extends StatefulWidget {
  const _ZoomLayers({
    required this.file,
    required this.transform,
    required this.preview,
    required this.title,
    required this.failure,
  });
  final File file;
  final TransformationController transform;
  final Widget preview, failure;
  final String title;
  @override
  State<_ZoomLayers> createState() => _ZoomLayersState();
}

class _ZoomLayersState extends State<_ZoomLayers> {
  Size? original;
  Timer? timer;
  (Rect, Uint8List)? region;
  int version = 0;
  bool decoding = false, queued = false;
  @override
  void initState() {
    super.initState();
    widget.transform.addListener(refresh);
    unawaited(readSize());
  }

  Future<void> readSize() async {
    try {
      final buffer = await ui.ImmutableBuffer.fromFilePath(widget.file.path);
      try {
        final data = await ui.ImageDescriptor.encoded(buffer);
        try {
          original = Size(data.width.toDouble(), data.height.toDouble());
        } finally {
          data.dispose();
        }
      } finally {
        buffer.dispose();
      }
      if (mounted) refresh();
    } on Exception {
      /* The base decoder owns the error view. */
    }
  }

  void refresh() {
    version++;
    timer?.cancel();
    if (widget.transform.value.getMaxScaleOnAxis() < 1.15) {
      if (region != null && mounted) setState(() => region = null);
      return;
    }
    timer = Timer(const Duration(milliseconds: 150), decode);
  }

  Future<void> decode() async {
    if (!mounted || original == null || original!.longestSide <= 2560) return;
    if (decoding) {
      queued = true;
      return;
    }
    final size = context.size;
    if (size == null || size.isEmpty) return;
    final plane = Alignment.center.inscribe(
      applyBoxFit(BoxFit.contain, original!, size).destination,
      Offset.zero & size,
    );
    final viewport = Rect.fromPoints(
      widget.transform.toScene(Offset.zero),
      widget.transform.toScene(size.bottomRight(Offset.zero)),
    );
    final crop = plane.intersect(viewport);
    if (crop.isEmpty) return;
    final id = version;
    decoding = true;
    try {
      final bytes = await appCall<Uint8List?>('terminal.region', {
        'file': widget.file.uri.pathSegments.last,
        'area': [
          (crop.left - plane.left) / plane.width,
          (crop.top - plane.top) / plane.height,
          (crop.right - plane.left) / plane.width,
          (crop.bottom - plane.top) / plane.height,
        ],
      });
      if (mounted && version == id && bytes != null)
        setState(() => region = (crop, bytes));
    } on Exception {
      /* Keep the bounded texture if the platform cannot tile this format. */
    } finally {
      decoding = false;
      if (mounted && queued) {
        queued = false;
        refresh();
      }
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    widget.transform.removeListener(refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => Stack(
    fit: StackFit.expand,
    children: [
      Image(
        image: ResizeImage(
          FileImage(widget.file),
          width: 2560,
          height: 2560,
          policy: ResizeImagePolicy.fit,
        ),
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        semanticLabel: widget.title,
        frameBuilder: (_, child, frame, _) =>
            frame == null ? widget.preview : child,
        errorBuilder: (_, _, _) => widget.failure,
      ),
      if (region case (final bounds, final bytes))
        Positioned.fromRect(
          rect: bounds,
          child: Image.memory(
            bytes,
            fit: BoxFit.fill,
            excludeFromSemantics: true,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
    ],
  );
}

/// The same bundled top/profile plates used by this hull's shader are a
/// useful offline fallback. Never substitute another variant or angle.
class _LocalPlate extends StatefulWidget {
  const _LocalPlate({
    required this.id,
    required this.angle,
    required this.fit,
    required this.fallback,
    super.key,
  });
  final int id;
  final String angle;
  final BoxFit fit;
  final Widget fallback;
  @override
  State<_LocalPlate> createState() => _LocalPlateState();
}

class _LocalPlateState extends State<_LocalPlate> {
  late final Future<Uint8List?> bytes = refugeApi.invokeMethod<Uint8List>(
    'terminal.shipPlate',
    {'id': widget.id, 'angle': widget.angle},
  );
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: bytes,
    builder: (c, snap) {
      if (snap.connectionState != ConnectionState.done)
        return const PhotoLoading();
      if (!snap.hasData) return widget.fallback;
      return Image.memory(
        snap.requireData!,
        width: double.infinity,
        height: double.infinity,
        fit: widget.fit,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => widget.fallback,
      );
    },
  );
}
