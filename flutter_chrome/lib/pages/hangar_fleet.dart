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
    with SingleTickerProviderStateMixin {
  late final motion = AnimationController.unbounded(vsync: this);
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
  }

  @override
  void dispose() {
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
  }

  @override
  Widget build(BuildContext c) {
    final multi = widget.ships.length > 1;
    final scale = MediaQuery.textScalerOf(c).scale(18) / 18;
    final height = 124 * (scale < 1 ? 1.0 : scale);
    final active = widget.ships[index];
    Widget card(_Row ship) => _FleetCard(
      ship: ship,
      position: widget.ships.indexOf(ship) + 1,
      count: widget.ships.length,
    );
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
          "${interfaceLabel(c, _s(active['package']))}，${interfaceLabel(c, '价值')} ${_s(active['current'])}，${interfaceLabel(c, '可融')} ${_s(active['price'])}，${interfaceLabel(c, '保险')} ${_s(active['insurance'])}",
      increasedValue: multi ? _s(widget.ships[adjacent(1)]['name']) : null,
      decreasedValue: multi ? _s(widget.ships[adjacent(-1)]['name']) : null,
      onTap: open,
      onIncrease: multi ? () => settle(1) : null,
      onDecrease: multi ? () => settle(-1) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: open,
        onVerticalDragUpdate: multi
            ? (d) {
                if (!settling)
                  motion.value = (motion.value + d.delta.dy / height).clamp(
                    -.52,
                    .52,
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
                if (motion.value != 0) settle(0);
              }
            : null,
        child: SizedBox(
          height: height + (multi ? 3 : 0),
          child: ClipRect(
            child: AnimatedBuilder(
              animation: motion,
              child: front,
              builder: (c, child) {
                final delta = motion.value,
                    progress = delta.abs().clamp(0.0, 1.0);
                return Stack(
                  children: [
                    if (multi)
                      Positioned(
                        top: 3 * (1 - progress),
                        left: 0,
                        right: 0,
                        height: height,
                        child: ExcludeSemantics(
                          child: Transform.scale(
                            alignment: Alignment.topCenter,
                            scale: .94 + .06 * progress,
                            child: delta > 0 ? previous : next,
                          ),
                        ),
                      ),
                    Positioned(
                      top: height * delta,
                      left: 0,
                      right: 0,
                      height: height,
                      child: child!,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _FleetCard extends StatelessWidget {
  const _FleetCard({
    required this.ship,
    required this.position,
    required this.count,
  });
  final int position, count;
  final _Row ship;
  @override
  Widget build(BuildContext c) {
    final colors = prism.Theme.of(c).colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: colors.outlineVariant),
        ),
        color: _surface(c),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: LayoutBuilder(
          builder: (c, box) {
            final side = (box.maxWidth * .38).clamp(68.0, 108.0);
            return Row(
              children: [
                Stack(
                  children: [
                    _image(
                      c,
                      ship['image'],
                      side: side,
                      m80: _s(ship['name']).toUpperCase() == 'M80',
                    ),
                    if (count > 1)
                      Positioned(
                        right: 5,
                        bottom: 5,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xc0191c21),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  CupertinoIcons.chevron_up_chevron_down,
                                  size: 12,
                                  color: Color(0xffffffff),
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  '$position/$count',
                                  style: const TextStyle(
                                    color: Color(0xffffffff),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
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
    );
  }
}
