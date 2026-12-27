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
              final alternate = _productText(p['name']);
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
                  if (art.startsWith('https://'))
                    _StoreArtwork(
                      product: p,
                      child: ClipRSuperellipse(
                        borderRadius: BorderRadius.circular(18),
                        child: AspectRatio(
                          aspectRatio: 2,
                          child: networkPhoto(
                            art,
                            fit: BoxFit.cover,
                            cacheWidth:
                                (MediaQuery.sizeOf(c).width *
                                        MediaQuery.devicePixelRatioOf(c))
                                    .ceil()
                                    .clamp(1, 1600),
                            placeholder: preview(),
                            errorBuilder: (_, _, _) => preview(failed: true),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _tag(p['category'], c),
                        if (p['warbond'] == true)
                          const RefugeText(
                            '战争债券',
                            style: TextStyle(
                              color: CupertinoColors.systemOrange,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (p['stockLimited'] == true) _tag('限量', c),
                        if (p['vip'] == true && !art.startsWith('https://'))
                          _tag('礼宾', c),
                        for (final tag in _storeTags(p))
                          if (!art.startsWith('https://') ||
                              tag != _featuredStoreTag(_storeTags(p)))
                            _tag(tag, c),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  RefugeText(
                    p['title'],
                    style: const TextStyle(
                      fontSize: 24,
                      height: 1.22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (alternate.isNotEmpty && alternate != p['title'])
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: _tag(alternate, c),
                    ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: RefugeText(
                          storeMoney(p['price']),
                          style: TextStyle(
                            color: colors.primary,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (target is int)
                        _action(
                          '选择升级',
                          () => _open<void>(
                            c,
                            _UpgradeStorePage(initialTargetId: target),
                          ),
                          icon: CupertinoIcons.arrow_up_right,
                        ),
                    ],
                  ),
                  for (final ship in storeRows(data['wikiShips']))
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      onPressed: () => _open<void>(
                        c,
                        RecordDetailPage(
                          kind: 'terminal',
                          id: ship['id'],
                          title: ship['name'],
                          seed: const {'category': 'VEHICLES'},
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            CupertinoIcons.cube,
                            size: 19,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: RefugeText(
                              ship['name'],
                              style: TextStyle(
                                color: colors.primary,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          RefugeText(
                            '载具资料',
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                          Icon(
                            CupertinoIcons.chevron_right,
                            size: 14,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ),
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
                    RefugeChoiceGroup(
                      children: [
                        if (manufacturer.isNotEmpty)
                          _ProductSpec('厂商', manufacturer),
                        for (final entry in specs)
                          _ProductSpec(
                            entry.key.toString(),
                            _productText(entry.value),
                          ),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
          bottomNavigationBar: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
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

class _ProductSpec extends StatelessWidget {
  const _ProductSpec(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _tag(label, context)),
        Flexible(
          flex: 2,
          child: RefugeText(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
        ),
      ],
    ),
  );
}
