part of 'store_page.dart';

Future<void> _checkout(BuildContext c) async {
  try {
    await appCall<bool>('store.checkout');
    if (c.mounted) await _open<void>(c, const _CheckoutPage());
  } catch (e) {
    if (c.mounted) await _notice(c, 'RSI 官网购物车', storeError(e));
  }
}

class _CheckoutPage extends StatelessWidget {
  const _CheckoutPage();
  @override
  Widget build(BuildContext c) => _page(
    c,
    'RSI 官网购物车',
    const SafeArea(
      top: false,
      child: AndroidView(
        viewType: 'refuge/rsi-checkout',
        layoutDirection: TextDirection.ltr,
        creationParamsCodec: StandardMessageCodec(),
      ),
    ),
  );
}

class _CartPage extends StatefulWidget {
  const _CartPage();
  @override
  State<_CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<_CartPage> {
  List<StoreRow> lines = [];
  bool busy = true;
  String? error;
  @override
  void initState() {
    super.initState();
    unawaited(change());
  }

  Future<void> change([String? action, String? id]) async {
    setState(() => busy = true);
    try {
      final d = await appMap('store.cart', {'action': action, 'id': id});
      if (mounted)
        setState(() {
          lines = storeRows(d['lines']);
          error = null;
        });
    } catch (e) {
      if (mounted) setState(() => error = storeError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> clear() async {
    if (await _confirm(context, '清空本地清单？', '将移除当前清单中的全部商品。', '确认清空') && mounted)
      await change('clear');
  }

  Future<void> checkout() async {
    if (busy) return;
    setState(() => busy = true);
    await _checkout(context);
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext c) {
    final total = lines.fold<int>(
      0,
      (sum, row) =>
          sum + (row['quantity'] as int) * (row['product']['price'] as int),
    );
    return _page(
      c,
      '本地购物清单',
      SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: _insets,
                children: [
                  if (error != null) _info(error!, c, retry: change),
                  if (lines.isEmpty && !busy) _info('购物车为空', c),
                  if (busy && lines.isEmpty)
                    const Center(child: CupertinoActivityIndicator()),
                  for (var i = 0; i < lines.length; i++)
                    Builder(
                      builder: (c) {
                        final line = lines[i];
                        return _groupRow(
                          c,
                          index: i,
                          count: lines.length,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              RefugeText(
                                line['product']['title'],
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 17,
                                ),
                              ),
                              _tag(
                                '${line['quantity']} × ${storeMoney(line['product']['price'])}',
                                c,
                              ),
                              Row(
                                children: [
                                  _action(
                                    '官网加购',
                                    busy
                                        ? null
                                        : () => _open<void>(
                                            c,
                                            _CatalogOfferPage(
                                              product: line['product'],
                                              quantity: line['quantity'],
                                            ),
                                          ),
                                    icon: CupertinoIcons.cart,
                                  ),
                                  const Spacer(),
                                  _action(
                                    '移除',
                                    busy
                                        ? null
                                        : () => change(
                                            'remove',
                                            line['product']['id'],
                                          ),
                                    icon: CupertinoIcons.minus_circle,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  if (lines.isNotEmpty) const SizedBox(height: 16),
                  if (lines.isNotEmpty)
                    _group(
                      c,
                      Row(
                        children: [
                          const Expanded(child: RefugeText('合计')),
                          RefugeText(
                            storeMoney(total),
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: _action(
                  '打开 RSI 官网购物车',
                  busy ? null : checkout,
                  primary: true,
                ),
              ),
            ),
          ],
        ),
      ),
      moreLabel: '购物车更多操作',
      menu: [
        PageMenuItem(
          label: '刷新本地清单',
          icon: 'refresh',
          onPressed: busy ? null : change,
        ),
        if (lines.isNotEmpty)
          PageMenuItem(
            label: '清空本地清单',
            icon: 'reset',
            onPressed: busy ? null : clear,
          ),
      ],
    );
  }
}

class _LimitedShipPage extends StatelessWidget {
  const _LimitedShipPage({required this.store});
  final StoreController store;

  @override
  Widget build(BuildContext c) => VisiblePageRefresh(
    onRefresh: () => store.load(refresh: true),
    child: ListenableBuilder(
      listenable: store,
      builder: (c, _) {
        final ships =
            store.products
                .where(
                  (p) =>
                      p['category'] == '舰船' &&
                      p['stockLimited'] == true &&
                      p['warbond'] != true,
                )
                .toList()
              ..sort((a, b) {
                final stock =
                    (b['available'] == true ? 1 : 0) -
                    (a['available'] == true ? 1 : 0);
                return stock != 0
                    ? stock
                    : (a['price'] as int).compareTo(b['price'] as int);
              });
        return _page(
          c,
          '限量舰船',
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [
              _tag('普通版可在官网使用信用点', c),
              const SizedBox(height: 12),
              if (ships.isEmpty)
                _info(
                  store.error ?? '暂无普通版限量舰船',
                  c,
                ),
              for (final (i, ship) in ships.indexed)
                _groupRow(
                  c,
                  index: i,
                  count: ships.length,
                  child: CupertinoListTile(
                    leading: _photo(c, ship['image'], 44, 44),
                    title: RefugeText(ship['title']),
                    subtitle: RefugeText(ship['available'] == true ? '有货' : '已售罄'),
                    additionalInfo: RefugeText(storeMoney(ship['price'])),
                    trailing: const Icon(
                      CupertinoIcons.chevron_forward,
                      size: 15,
                    ),
                    onTap: () => _open<void>(
                      c,
                      _CatalogOfferPage(product: ship, quantity: 1, wave: true),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              _action(
                '刷新库存',
                store.loading ? null : () => store.load(refresh: true),
                icon: CupertinoIcons.refresh,
              ),
              _action(
                '打开 RSI 官网购物车',
                () => _checkout(c),
                icon: CupertinoIcons.cart,
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _CatalogOfferPage extends StatefulWidget {
  const _CatalogOfferPage({
    required this.product,
    required this.quantity,
    this.wave = false,
  });
  final bool wave;
  final StoreRow product;
  final int quantity;
  @override
  State<_CatalogOfferPage> createState() => _CatalogOfferState();
}

class _CatalogOfferState extends State<_CatalogOfferPage> {
  late int qty = widget.quantity;
  bool busy = false;
  StoreRow? offer;
  String? error, status;
  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      offer = null;
      error = null;
      status = null;
    });
    try {
      final next = await appMap('store.offer', {
        'id': widget.product['id'],
        if (widget.wave) 'creditWave': true,
      });
      if (mounted)
        setState(() {
          offer = next;
          final min = next['min'] as int, max = next['max'] as int;
          if (max >= min) qty = qty.clamp(min, max);
        });
    } catch (e) {
      if (mounted) setState(() => error = storeError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    final selected = offer;
    if (busy || selected == null || status != null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = await appMap('store.add', {
        'ticket': selected['ticket'],
        'quantity': qty,
      });
      if (mounted)
        setState(() {
          status = r['status'];
          error = status == 'CONFIRMED' ? null : r['message'];
        });
      if (mounted && widget.wave && status == 'CONFIRMED')
        await _checkout(context);
    } catch (e) {
      if (mounted)
        setState(() {
          offer = null;
          error = storeError(e);
        });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> review() async {
    if (busy || offer == null) return;
    setState(() => busy = true);
    try {
      await appCall<bool>('store.reviewCart', {'ticket': offer!['ticket']});
      if (mounted) await load();
    } catch (e) {
      if (mounted) setState(() => error = storeError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> checkout() async {
    if (busy) return;
    setState(() => busy = true);
    await _checkout(context);
    if (mounted) {
      setState(() => busy = false);
      if (status == 'UNCERTAIN') await load();
    }
  }

  @override
  Widget build(BuildContext c) {
    final o = offer;
    return PopScope(
      canPop: !busy || offer == null,
      child: _page(
        c,
        '加入 RSI 购物车',
        SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _group(
                c,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RefugeText(
                      o?['title'] ?? widget.product['title'],
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    _tag('SKU ${widget.product['id']}', c),
                    if (o != null) ...[
                      const SizedBox(height: 12),
                      RefugeText(
                        storeMoney(o['price']),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      _tag('官网购物车已有 ${o['inCart']} 件', c),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (busy && o == null)
                const Center(child: CupertinoActivityIndicator()),
              if (o != null && status == null && o['pending'] != true)
                if (o['max'] < o['min'])
                  _info(
                    o['inCart'] > 0 ? '已在官网购物车' : '暂无库存',
                    c,
                    retry: busy ? null : load,
                  )
                else
                  _group(
                    c,
                    Column(
                      children: [
                        Row(
                          children: [
                            const Expanded(child: RefugeText('加入数量')),
                            _action(
                              '减少',
                              !busy && qty > o['min']
                                  ? () => setState(() => qty--)
                                  : null,
                            ),
                            RefugeText('$qty'),
                            _action(
                              '增加',
                              !busy && qty < o['max']
                                  ? () => setState(() => qty++)
                                  : null,
                            ),
                          ],
                        ),
                        if (widget.wave) _tag('订单完成后锁定库存', c),
                        const SizedBox(height: 8),
                        _action(
                          widget.wave ? '加购并前往结账' : '确认加入 $qty 件',
                          busy ? null : submit,
                          primary: true,
                        ),
                      ],
                    ),
                  ),
              if (status == 'CONFIRMED') _info('RSI 已确认加入 $qty 件商品', c),
              if (error != null) _info(error!, c),
              if (o?['pending'] == true || status == 'UNCERTAIN')
                _action('我已核对，更新报价', busy ? null : review),
              if ((error != null && status != 'UNCERTAIN') ||
                  status == 'REJECTED')
                _action('更新官网报价', busy ? null : load),
              _action(
                '打开 RSI 官网购物车',
                busy ? null : checkout,
                icon: CupertinoIcons.cart,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
