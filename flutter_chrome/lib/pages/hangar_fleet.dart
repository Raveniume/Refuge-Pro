part of 'hangar_page.dart';

final _dateParts = RegExp(r'^(\d{4})[-年](\d{1,2})[-月](\d{1,2})');
String _listDate(dynamic value) {
  final text = _s(value);
  final match = _dateParts.firstMatch(text);
  return match == null
      ? text
      : '${match[1]}-${match[2]!.padLeft(2, '0')}-${match[3]!.padLeft(2, '0')}';
}

class _PledgeRow extends StatelessWidget {
  const _PledgeRow({
    required this.item,
    required this.count,
    required this.expanded,
    required this.open,
    this.gift,
    this.reclaim,
    this.buyback = false,
  });
  final _Row item;
  final int count;
  final bool expanded, buyback;
  final VoidCallback open;
  final VoidCallback? gift, reclaim;
  @override
  Widget build(BuildContext c) {
    final colors = prism.Theme.of(c).colorScheme;
    final name = _s(item['name']), date = _listDate(item['date']);
    final gifted = item['status'] == 'Gifted';
    final amount = _s(item['price']);
    final scaler = MediaQuery.textScalerOf(c);
    // The legacy row reserves 44 dp for the amount and 30 dp for each action.
    // Reflow only when a narrow screen or a large font actually needs it.
    final priceWidth = (scaler.scale(15) * .65 * amount.length).clamp(
      44.0,
      double.infinity,
    );
    final available = MediaQuery.sizeOf(c).width - 172;
    final stacked =
        available <
        priceWidth + 8 + scaler.scale(10) * 6.1 + (buyback ? 30 : 90);
    Widget action(String title, Glyph glyph, VoidCallback? tap, double x) =>
        Semantics(
          button: true,
          label: interfaceLabel(c, title),
          enabled: tap != null,
          onTap: tap,
          child: ExcludeSemantics(
            child: CupertinoButton(
              minimumSize: const Size(44, 44),
              alignment: Alignment(x, .3),
              padding: EdgeInsets.zero,
              onPressed: tap,
              child: GlyphIcon(
                glyph,
                size: 18,
                color: tap == null
                    ? colors.onSurfaceVariant.withValues(alpha: .55)
                    : colors.onSurfaceVariant,
              ),
            ),
          ),
        );
    final money = RefugeText(
      amount,
      textDirection: TextDirection.ltr,
      style: TextStyle(
        fontSize: 15,
        height: 19 / 15,
        fontWeight: FontWeight.w700,
        color: buyback ? colors.primary : colors.onSurface,
      ),
    );
    final stamp = RefugeText(
      date,
      textDirection: TextDirection.ltr,
      style: TextStyle(
        fontSize: 11,
        height: 15 / 11,
        fontWeight: FontWeight.w500,
        color: colors.onSurfaceVariant,
      ),
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!buyback) ...[
          action(
            gifted ? '召回' : '赠送',
            gifted ? RefugeGlyphs.reset : RefugeGlyphs.gift,
            gift,
            1,
          ),
          action('回收', RefugeGlyphs.reclaim, reclaim, .08),
        ],
        Semantics(
          label: count == 1 || buyback
              ? '查看详情'
              : expanded
              ? '收起单件'
              : '展开单件',
          button: true,
          onTap: open,
          child: SizedBox(
            width: 24,
            height: 44,
            child: Align(
              alignment: const Alignment(-1, .3),
              child: RotatedBox(
                quarterTurns: expanded ? 1 : 0,
                child: GlyphIcon(
                  RefugeGlyphs.chevron,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ],
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: open,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                _image(
                  c,
                  item['image'],
                  side: 88,
                  m80: name.toUpperCase() == 'M80',
                ),
                if (count > 1)
                  Positioned(
                    right: 3,
                    bottom: 3,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xd92a3038),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        child: RefugeText(
                          '×$count',
                          style: const TextStyle(
                            color: Color(0xffffffff),
                            fontSize: 12,
                            height: 1.15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 88),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    RefugeText(
                      name,
                      style: TextStyle(
                        fontSize: 15,
                        height: 20 / 15,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                    if (stacked)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [money, stamp],
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: actions,
                          ),
                        ],
                      )
                    else
                      Stack(
                        alignment: Alignment.centerRight,
                        children: [
                          Padding(
                            padding: EdgeInsets.only(
                              top: 8,
                              right: buyback ? 30 : 90,
                            ),
                            child: Row(
                              children: [
                                SizedBox(width: priceWidth, child: money),
                                const SizedBox(width: 8),
                                Expanded(child: stamp),
                              ],
                            ),
                          ),
                          actions,
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FleetStack extends StatefulWidget {
  const _FleetStack({required this.ships, required this.open});
  final List<_Row> ships;
  final ValueChanged<_Row> open;
  @override
  State<_FleetStack> createState() => _FleetStackState();
}

class _FleetStackState extends State<_FleetStack>
    with TickerProviderStateMixin {
  late final motion = AnimationController.unbounded(vsync: this);
  late final dots = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 85),
  );

  void revealDots() {
    if (settling) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      dots.value = 1;
    } else {
      dots.forward();
    }
  }

  int index = 0;
  bool settling = false;
  int adjacent(int step) => (index + step) % widget.ships.length;

  @override
  void didUpdateWidget(_FleetStack old) {
    super.didUpdateWidget(old);
    if (old.ships.isEmpty || identical(old.ships, widget.ships)) return;
    final oldShip = old.ships[index];
    final key = oldShip['heroKey'] ?? oldShip['id'];
    final found = widget.ships.indexWhere(
      (ship) => (ship['heroKey'] ?? ship['id']) == key,
    );
    index = found < 0 ? 0 : found;
    if (widget.ships.length <= 1 || found < 0) {
      motion.value = 0;
      dots.value = 0;
      settling = false;
    }
  }

  @override
  void dispose() {
    dots.dispose();
    motion.dispose();
    super.dispose();
  }

  Future<void> settle(int step) async {
    if (settling) return;
    settling = true;
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (!reduced) {
      try {
        await motion
            .animateTo(
              -step.toDouble(),
              duration: Duration(milliseconds: step == 0 ? 170 : 220),
              curve: Curves.easeOutCubic,
            )
            .orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      index = adjacent(step);
      motion.value = 0;
      settling = false;
    });
    if (reduced) {
      dots.value = 0;
    } else {
      dots.animateBack(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInQuad,
      );
    }
  }

  @override
  Widget build(BuildContext c) {
    final multi = widget.ships.length > 1;
    final scale = MediaQuery.textScalerOf(c).scale(18) / 18;
    final height = 124 * (scale < 1 ? 1.0 : scale);
    final active = widget.ships[index];
    Widget card(_Row ship) => _FleetCard(ship: ship, paged: multi);
    final front = card(active),
        next = multi ? card(widget.ships[adjacent(1)]) : null,
        previous = multi ? card(widget.ships[adjacent(-1)]) : null;
    void open() {
      if (!settling) widget.open(active);
    }

    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: _s(active['name']),
      value:
          "${interfaceLabel(c, _s(active['package']))}，${interfaceLabel(c, '价值')} ${_s(active['current'])}，${interfaceLabel(c, '可融')} ${_s(active['price'])}，${interfaceLabel(c, '保险')} ${_s(active['insurance'])}"
          "${multi ? '，${index + 1} / ${widget.ships.length}' : ''}",
      increasedValue: multi ? _s(widget.ships[adjacent(1)]['name']) : null,
      decreasedValue: multi ? _s(widget.ships[adjacent(-1)]['name']) : null,
      onTap: open,
      onIncrease: multi ? () => settle(1) : null,
      onDecrease: multi ? () => settle(-1) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: open,
        onVerticalDragStart: multi ? (_) => revealDots() : null,
        onVerticalDragUpdate: multi
            ? (d) {
                if (!settling)
                  motion.value = (motion.value + d.delta.dy / height).clamp(
                    -.96,
                    .96,
                  );
              }
            : null,
        onVerticalDragEnd: multi
            ? (d) {
                final offset = motion.value, velocity = d.primaryVelocity ?? 0;
                final advance =
                    offset.abs() > .21 ||
                    (offset.abs() > .04 &&
                        velocity.abs() > 460 &&
                        velocity.sign == offset.sign);
                settle(advance ? -offset.sign.toInt() : 0);
              }
            : null,
        onVerticalDragCancel: multi
            ? () {
                if (motion.value != 0 || dots.value != 0 || dots.isAnimating) {
                  settle(0);
                }
              }
            : null,
        // An accepted Flutter drag ends on both pointer-up and system cancel.
        // Snap back on cancel even when the drag already crossed the threshold.
        child: Listener(
          onPointerCancel: multi
              ? (_) {
                  if (!settling && motion.value != 0) settle(0);
                }
              : null,
          child: SizedBox(
            height: height + (multi ? 3 : 0),
            child: Padding(
              padding: EdgeInsets.only(bottom: multi ? 3 : 0),
              child: ClipRect(
                child: AnimatedBuilder(
                  animation: motion,
                  child: front,
                  builder: (c, child) {
                    final delta = motion.value;
                    final reduced = MediaQuery.disableAnimationsOf(c);
                    // Move the complete widget face, including the continuous
                    // corners. The parent only clips the two scrolling cards.
                    Widget page(Widget content, double offset) =>
                        Positioned.fill(
                          child: Transform.translate(
                            offset: Offset(0, (height + 6) * offset),
                            child: Transform.scale(
                              scale: reduced ? 1 : 1 - .034 * offset.abs(),
                              child: content,
                            ),
                          ),
                        );
                    return Stack(
                      children: [
                        if (multi && delta != 0)
                          page(
                            delta > 0 ? previous! : next!,
                            delta - delta.sign,
                          ),
                        page(child!, delta),
                        if (multi)
                          Positioned(
                            top: 0,
                            right: 7,
                            height: height,
                            width: 10,
                            child: IgnorePointer(
                              child: RepaintBoundary(
                                child: AnimatedBuilder(
                                  animation: dots,
                                  builder: (context, _) => dots.value == 0
                                      ? const SizedBox.shrink()
                                      : CustomPaint(
                                          key: const ValueKey(
                                            'fleet-page-dots',
                                          ),
                                          painter: _FleetDots(
                                            count: widget.ships.length,
                                            page: index - delta,
                                            tint: _text(context),
                                            opacity: dots.value,
                                          ),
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
            ),
          ),
        ),
      ),
    );
  }
}

/// One fixed indicator for the stack. A long fleet scrolls through a bounded
/// window, with smaller dots at the edges that have more pages behind them.
class _FleetDots extends CustomPainter {
  const _FleetDots({
    required this.count,
    required this.page,
    required this.tint,
    required this.opacity,
  });

  final int count;
  final double page, opacity;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 10.0;
    final visible = count.clamp(1, 9);
    final mid = (visible - 1) / 2;
    // On wrap, cross-fade the two end dots without sweeping across the fleet.
    final current = page < -.5
        ? page + count
        : page > count - .5
        ? page - count
        : page;
    final start = (current - mid).clamp(0.0, (count - visible).toDouble());
    final paint = Paint();
    for (var i = start.floor(); i < count && i < start + visible; i++) {
      final slot = i - start;
      final distance = (current - i).abs();
      final weight = (1 - (distance > count / 2 ? count - distance : distance))
          .clamp(0.0, 1.0);
      final edge = slot < mid ? slot : visible - 1 - slot;
      final fullSize = count == visible || i == 0 || i == count - 1;
      final scale = ((edge + 1) / (fullSize ? 1.0 : 1.65)).clamp(0.0, 1.0);
      if (scale == 0) continue;
      paint.color = tint.withValues(
        alpha: opacity * (.28 + .72 * weight) * scale,
      );
      canvas.drawCircle(
        Offset(size.width / 2, size.height / 2 + (slot - mid) * step),
        (2.35 + .85 * weight) * scale,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_FleetDots old) =>
      old.page != page ||
      old.count != count ||
      old.opacity != opacity ||
      old.tint != tint;
}

class _FleetCard extends StatelessWidget {
  const _FleetCard({required this.ship, required this.paged});
  final bool paged;
  final _Row ship;
  @override
  Widget build(BuildContext c) {
    return RepaintBoundary(
      child: DecoratedBox(
        key: ValueKey('fleet-shell-${ship['heroKey'] ?? ship['id']}'),
        decoration: ShapeDecoration(
          color: _surface(c),
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(
              color: prism.Theme.of(c).colorScheme.outlineVariant,
            ),
          ),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(8, 8, paged ? 20 : 8, 8),
          child: LayoutBuilder(
            builder: (c, box) {
              final side = (box.maxWidth * .38).clamp(68.0, 108.0);
              return Row(
                children: [
                  _image(
                    c,
                    ship['image'],
                    side: side,
                    m80: _s(ship['name']).toUpperCase() == 'M80',
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        RefugeText(
                          _s(ship['name']),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 18,
                            height: 23 / 18,
                            fontWeight: FontWeight.w600,
                            color: _text(c),
                          ),
                        ),
                        RefugeText(
                          _s(ship['package']),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            height: 20 / 14,
                            fontWeight: FontWeight.w600,
                            color: _sub(c),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final m in [
                              ('价值', ship['current']),
                              ('可融', ship['price']),
                              ('保险', ship['insurance']),
                            ])
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    RefugeText(
                                      m.$1,
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 17 / 12,
                                        fontWeight: FontWeight.w600,
                                        color: _sub(c),
                                      ),
                                    ),
                                    RefugeText(
                                      _s(m.$2),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15,
                                        height: 19 / 15,
                                        fontWeight: FontWeight.w700,
                                        color: m.$1 == '保险'
                                            ? CupertinoColors.systemGreen
                                                  .resolveFrom(c)
                                            : _text(c),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
