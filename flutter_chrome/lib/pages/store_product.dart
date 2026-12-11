part of 'store_page.dart';

class _ProductPage extends StatefulWidget {
  const _ProductPage({required this.product});
  final StoreRow product;
  @override
  State<_ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<_ProductPage> {
  late StoreRow product = widget.product;
  late Future<StoreRow> detail = details();
  Future<StoreRow> details() => appMap('store.details', {'id': product['id']});
  @override
  void initState() {
    super.initState();
    unawaited(refreshPrice());
  }

  Future<void> refreshPrice() async {
    try {
      final updated = await appMap('store.productPrice', {'id': product['id']});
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
            future: detail,
            builder: (context, snapshot) {
              final data = snapshot.data ?? const <String, dynamic>{};
              final description = _productText(
                data['description'] ?? p['description'],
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
              return ListView(
                padding: EdgeInsets.fromLTRB(
                  18,
                  2,
                  18,
                  18 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  if (art.startsWith('https://'))
                    ClipRSuperellipse(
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
                          placeholder: ColoredBox(
                            color: colors.surfaceContainer,
                          ),
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: colors.surfaceContainer,
                            child: Icon(
                              CupertinoIcons.photo,
                              color: colors.onSurfaceVariant,
                              size: 32,
                            ),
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
                  if (description.isNotEmpty &&
                      description != _productText(p['metadata'])) ...[
                    const SizedBox(height: 18),
                    const RefugeText(
                      '商品介绍',
                      style: TextStyle(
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
