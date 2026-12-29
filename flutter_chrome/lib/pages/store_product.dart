part of 'store_page.dart';

class _ProductPage extends StatefulWidget {
  const _ProductPage({required this.product, required this.catalog});
  final StoreRow product;
  final StoreController catalog;
  @override
  State<_ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<_ProductPage> {
  late StoreRow product = widget.product;
  late Future<StoreRow> detail;
  late String? audience = widget.catalog.audience;
  (String, bool, int)? localeKey;
  bool unavailable = false;
  int revision = 0;
  StoreRow visibleDetail = const {};
  late StoreRow previousRow = widget.product;

  Future<StoreRow> details() async {
    final request = revision;
    final id = product['id'] as String;
    final locale = localeKey!;
    var detail = widget.catalog.cachedDetail(id, locale);
    visibleDetail = detail;
    bool active() =>
        mounted &&
        request == revision &&
        audience == widget.catalog.audience &&
        !widget.catalog.resolvingPublicAccess;
    for (final cached in [true, false]) {
      try {
        final row = await appMap('store.details', {
          'id': id,
          if (cached) 'cacheOnly': true,
        });
        if (!active()) return const {};
        if (row['unavailable'] == true) {
          dismissUnavailable();
          return const {};
        }
        detail = {
          ...detail,
          for (final e in row.entries)
            if (e.key == 'upgradeTargetId' ||
                e.key == 'originalOffer' ||
                e.value != null &&
                    e.value != '' &&
                    !(e.value is List && (e.value as List).isEmpty) &&
                    !(e.value is Map && (e.value as Map).isEmpty))
              e.key: e.value,
        };
        if (!cached || visibleDetail.isEmpty) {
          widget.catalog.rememberDetail(id, locale, detail);
          if (active()) setState(() => visibleDetail = detail);
        }
      } on PlatformException {
        if (!active()) return const {};
        // Keep the last completed read while the same audience is active.
      }
    }
    return visibleDetail;
  }

  void dismissUnavailable() {
    if (!mounted || unavailable) return;
    setState(() => unavailable = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isActive)
        Navigator.of(context).removeRoute(route);
    });
  }

  void catalogChanged() {
    if (widget.catalog.resolvingPublicAccess) {
      if (mounted) setState(() {});
      return;
    }
    if (widget.catalog.audience == audience) {
      final current = widget.catalog.products
          .where((r) => r['id'] == product['id'])
          .firstOrNull;
      if (current != null &&
          current['name'] == product['name'] &&
          current != previousRow) {
        setState(() {
          product = {
            ...product,
            ...current,
            if (previousRow['price'] == current['price'])
              'price': product['price'],
          };
          previousRow = current;
        });
      }
      return;
    }
    audience = widget.catalog.audience;
    final item = widget.catalog.products
        .where((row) => row['id'] == product['id'])
        .firstOrNull;
    if (item == null) {
      dismissUnavailable();
      return;
    }
    ++revision;
    setState(() {
      product = previousRow = item;
      detail = details();
    });
  }

  @override
  void initState() {
    super.initState();
    widget.catalog.addListener(catalogChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final prefs = context
        .dependOnInheritedWidgetOfExactType<RefugePreferences>();
    final next = (
      Localizations.localeOf(context).languageCode,
      prefs?.values['translation'] ?? true,
      prefs?.dictionaryVersion ?? 0,
    );
    if (localeKey == next) return;
    localeKey = next;
    ++revision;
    detail = details();
    unawaited(refreshPrice());
  }

  @override
  void dispose() {
    widget.catalog.removeListener(catalogChanged);
    super.dispose();
  }

  Future<void> refreshPrice() async {
    final request = revision;
    try {
      final updated = await appMap('store.productPrice', {'id': product['id']});
      if (!mounted || request != revision) return;
      if (updated['unavailable'] == true) {
        dismissUnavailable();
        unawaited(widget.catalog.load(refresh: true));
        return;
      }
      if (mounted && updated['id'] == product['id'])
        setState(() {
          product = updated;
        });
    } on Exception {
      /* Keep the last catalogue price. Checkout requests a current quote. */
    }
  }

  int count = 0;
  bool busy = false;
  Future<void> save() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await appMap('store.cart', {'action': 'add', 'id': widget.product['id']});
      if (mounted) setState(() => count++);
    } catch (e) {
      if (mounted) await _notice(context, '本地购物清单', storeError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    if (unavailable || widget.catalog.resolvingPublicAccess)
      return const SizedBox.shrink();
    final p = product;
    final colors = prism.Theme.of(c).colorScheme;
    return VisiblePageRefresh(
      onRefresh: refreshPrice,
      child: RefugeSheetPanel(
        title: '商品详情',
        body: Scaffold(
          extendBody: true,
          backgroundColor: const Color(0x00000000),
          body: FutureBuilder<StoreRow>(
            key: ValueKey(revision),
            future: detail,
            builder: (context, snapshot) {
              final data = snapshot.data ?? visibleDetail;
              final description = _productText(
                data['description'] ??
                    (snapshot.connectionState == ConnectionState.done
                        ? p['description']
                        : null),
              );
              final manufacturer = _productText(
                data['manufacturer'] ?? p['manufacturer'],
              );
              final specs = (data['details'] as Map? ?? const {}).entries
                  .where((entry) => _productText(entry.value).isNotEmpty)
                  .toList();
              final target = data['upgradeTargetId'];
              final art = _productText(p['hero']).isEmpty
                  ? _productText(p['image'])
                  : _productText(p['hero']);
              final thumbnail = _productText(p['image']);
              Widget preview({bool failed = false}) {
                if (!thumbnail.startsWith('https://')) {
                  return PhotoLoading(pending: !failed);
                }
                // Match the list's decoded image cache key while the full image loads.
                return networkPhoto(
                  thumbnail,
                  fit: BoxFit.cover,
                  cacheWidth: (92 * MediaQuery.devicePixelRatioOf(c))
                      .ceil()
                      .clamp(1, 480),
                  errorBuilder: (_, _, _) => PhotoLoading(pending: !failed),
                );
              }

              return ListView(
                padding: EdgeInsets.fromLTRB(
                  18,
                  2,
                  18,
                  18 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  _ProductHeader(
                    product: p,
                    ships: storeRows(data['wikiShips']),
                    target: target is int ? target : null,
                    picture: art.startsWith('https://')
                        ? networkPhoto(
                            art,
                            fit: BoxFit.cover,
                            cacheWidth:
                                (MediaQuery.sizeOf(c).width *
                                        MediaQuery.devicePixelRatioOf(c))
                                    .ceil()
                                    .clamp(1, 1600),
                            placeholder: preview(),
                            errorBuilder: (_, _, _) => preview(failed: true),
                          )
                        : null,
                  ),
                  if (description.isNotEmpty &&
                      description != _productText(p['metadata'])) ...[
                    const SizedBox(height: 18),
                    RefugeText(
                      data['descriptionHeading'] as String? ?? '商品介绍',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 6),
                    RefugeText(
                      description,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 15,
                        height: 1.5,
                      ),
                    ),
                    if (_productText(data['originalOffer']).isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const RefugeText(
                        '官网商品原文',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      RefugeText(
                        _productText(data['originalOffer']),
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ],
                  if (manufacturer.isNotEmpty || specs.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    const RefugeText(
                      '规格',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _ProductSpecs([
                      if (manufacturer.isNotEmpty) ('厂商', manufacturer),
                      for (final entry in specs)
                        (entry.key.toString(), _productText(entry.value)),
                    ]),
                  ],
                ],
              );
            },
          ),
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, .31, 1],
                colors: [
                  colors.surfaceContainer.withValues(alpha: 0),
                  colors.surfaceContainer.withValues(alpha: .98),
                  colors.surfaceContainer,
                ],
              ),
            ),
            padding: const EdgeInsets.fromLTRB(16, 19, 16, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CupertinoButton(
                  onPressed: busy ? null : save,
                  padding: EdgeInsets.zero,
                  child: RefugeControlCapsule(
                    child: SizedBox.square(
                      dimension: 48,
                      child: Icon(
                        count == 0
                            ? CupertinoIcons.bookmark
                            : CupertinoIcons.bookmark_fill,
                        semanticLabel: interfaceLabel(
                          c,
                          count == 0 ? '存入本地清单' : '已存入 $count 件',
                        ),
                        size: 21,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: _action(
                    '官网加购',
                    () => _open<void>(
                      c,
                      _CatalogOfferPage(product: p, quantity: 1),
                    ),
                    primary: true,
                    icon: CupertinoIcons.bag,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _productText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.toLowerCase() == 'null' || text == '—' ? '' : text;
}

class _ProductHeader extends StatelessWidget {
  const _ProductHeader({
    required this.product,
    required this.picture,
    required this.ships,
    required this.target,
  });
  final StoreRow product;
  final Widget? picture;
  final List<StoreRow> ships;
  final int? target;

  void openShip(BuildContext c, StoreRow ship) {
    _open<void>(
      c,
      RecordDetailPage(
        kind: 'terminal',
        id: ship['id'],
        title: ship['name'],
        seed: const {'category': 'VEHICLES'},
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final cs = prism.Theme.of(c).colorScheme;
    final title = _productText(product['title']);
    final alternate = _productText(product['name']);
    final tags = _storeTags(product);
    final accent = cs.brightness == Brightness.dark
        ? const Color(0xffffb55f)
        : const Color(0xff994400);
    final background = cs.surface;
    final single = ships.length == 1;
    final hasLinks = ships.isNotEmpty || target != null;
    Widget label(String text, {bool offer = false}) {
      final color = offer ? accent : cs.onSurfaceVariant;
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          color: color.withValues(alpha: offer ? .14 : .09),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 7),
          child: RefugeText(
            text,
            style: TextStyle(
              color: color,
              fontSize: 12,
              height: 1.2,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }

    Widget link(
      String text,
      IconData icon,
      VoidCallback tap, {
      bool named = false,
    }) => CupertinoButton(
      minimumSize: const Size(44, 46),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      onPressed: tap,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: cs.primary),
          const SizedBox(width: 6),
          Flexible(
            child: RefugeText(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: cs.primary,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
          ),
          if (named) ...[
            const SizedBox(width: 4),
            Icon(CupertinoIcons.chevron_right, color: cs.primary, size: 12),
          ],
        ],
      ),
    );
    final actions = <Widget>[
      if (single)
        link('载具资料', CupertinoIcons.cube, () => openShip(c, ships.single)),
      if (target != null)
        link(
          '选择升级',
          CupertinoIcons.arrow_up_right,
          () => _open<void>(c, _UpgradeStorePage(initialTargetId: target!)),
        ),
    ];
    final rule = ColoredBox(
      color: cs.onSurface.withValues(alpha: .10),
      child: const SizedBox(height: .65, width: double.infinity),
    );
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(21),
      child: ColoredBox(
        color: background,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (picture != null)
              _StoreArtwork(
                product: product,
                child: AspectRatio(
                  aspectRatio: 2.08,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      picture!,
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [.63, .78, .90, 1],
                            colors: [
                              background.withValues(alpha: 0),
                              background.withValues(alpha: .14),
                              background.withValues(alpha: .65),
                              background,
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                15,
                picture == null ? 16 : 1,
                15,
                14,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    children: [
                      if (_productText(product['category']).isNotEmpty)
                        label(_productText(product['category'])),
                      if (product['warbond'] == true)
                        label('战争债券', offer: true),
                      if (product['stockLimited'] == true)
                        label('限量', offer: true),
                      if (product['vip'] == true && picture == null)
                        label('礼宾', offer: true),
                      for (final tag in tags.toSet())
                        if (picture == null || tag != _featuredStoreTag(tags))
                          label(tag, offer: true),
                    ],
                  ),
                  const SizedBox(height: 7),
                  LayoutBuilder(
                    builder: (c, box) {
                      final price = storeMoney(product['price']);
                      final large = MediaQuery.textScalerOf(c).scale(22);
                      final separate =
                          box.maxWidth < large * (8 + price.length * .63);
                      final names = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          RefugeText(
                            title,
                            style: TextStyle(
                              color: cs.onSurface,
                              fontSize: 22,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (alternate.isNotEmpty && alternate != title)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: _tag(alternate, c),
                            ),
                        ],
                      );
                      final amount = RefugeText(
                        price,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          color: cs.primary,
                          fontSize: 22,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      );
                      if (separate)
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [names, const SizedBox(height: 6), amount],
                        );
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: names),
                          const SizedBox(width: 10),
                          amount,
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
            if (hasLinks) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 15),
                child: rule,
              ),
              if (actions.isNotEmpty)
                LayoutBuilder(
                  builder: (c, box) {
                    if (box.maxWidth <
                            MediaQuery.textScalerOf(c).scale(15) * 19 &&
                        actions.length > 1) {
                      return Column(children: actions);
                    }
                    return Row(
                      children: [
                        for (final (i, action) in actions.indexed) ...[
                          if (i > 0)
                            Container(
                              height: 19,
                              width: .65,
                              color: cs.onSurface.withValues(alpha: .13),
                            ),
                          Expanded(child: action),
                        ],
                      ],
                    );
                  },
                ),
              if (!single)
                for (final ship in ships)
                  link(
                    ship['name'],
                    CupertinoIcons.cube,
                    () => openShip(c, ship),
                    named: true,
                  ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ProductSpecs extends StatelessWidget {
  const _ProductSpecs(this.specs);
  final List<(String, String)> specs;
  @override
  Widget build(BuildContext c) => RefugeChoiceGroup(
    children: [
      LayoutBuilder(
        builder: (c, box) {
          final half = (box.maxWidth - 16) / 2;
          final unit = MediaQuery.textScalerOf(c).scale(15);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Wrap(
              spacing: 16,
              runSpacing: 14,
              children: [
                for (final (label, value) in specs)
                  SizedBox(
                    width:
                        half < 7 * unit ||
                            value.runes.length * unit * .66 > half * 1.8
                        ? box.maxWidth
                        : half,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _tag(label, c),
                        const SizedBox(height: 3),
                        RefugeText(
                          value,
                          style: const TextStyle(
                            fontSize: 15,
                            height: 1.28,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ],
  );
}
