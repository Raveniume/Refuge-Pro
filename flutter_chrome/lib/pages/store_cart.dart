part of 'store_page.dart';

Future<bool> _checkout(BuildContext c) async {
  try {
    await appCall<bool>('store.checkout');
    if (!c.mounted) return false;
    await _open<void>(c, const _CheckoutPage());
    return true;
  } catch (e) {
    if (c.mounted) await _notice(c, 'RSI 官网购物车', storeError(e));
    return false;
  }
}

class _CheckoutPage extends StatelessWidget {
  const _CheckoutPage();
  @override
  Widget build(BuildContext c) => _page(
    c,
    'RSI 官网购物车',
    SafeArea(
      top: false,
      child: AndroidView(
        viewType: 'refuge/rsi-checkout',
        layoutDirection: TextDirection.ltr,
        creationParamsCodec: const StandardMessageCodec(),
        // The surrounding card route must not claim checkout drags or pinches.
        gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
          Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
        },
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
                              const SizedBox(height: 6),
                              OverflowBar(
                                alignment: MainAxisAlignment.spaceBetween,
                                overflowAlignment: OverflowBarAlignment.start,
                                spacing: 8,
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
                child: _action('官网购物车', busy ? null : checkout, primary: true),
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
        final available = ships
            .where((ship) => ship['available'] == true)
            .length;
        final title = ships.isNotEmpty
            ? '普通版限量舰船'
            : store.loading
            ? '查询库存'
            : store.error != null && store.products.isEmpty
            ? '无法读取库存'
            : '暂无普通版限量舰船';
        return _page(
          c,
          '限量舰船',
          SafeArea(
            top: false,
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: [
                      _group(
                        c,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 48,
                                  height: 48,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: prism.Theme.of(c).colorScheme.primary
                                        .withValues(alpha: .12),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Icon(
                                    CupertinoIcons.airplane,
                                    color: prism.Theme.of(
                                      c,
                                    ).colorScheme.primary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      RefugeText(
                                        title,
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      _tag(
                                        ships.isEmpty
                                            ? '普通版可在官网使用信用点'
                                            : '${interfaceLabel(c, '有货')} $available / ${ships.length}',
                                        c,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: _action(
                                    '刷新库存',
                                    store.loading
                                        ? null
                                        : () => store.load(refresh: true),
                                    icon: CupertinoIcons.refresh,
                                    stretch: true,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _action(
                                    '开售提醒',
                                    () => _open<void>(
                                      c,
                                      const _SaleCalendarPage(),
                                    ),
                                    icon: CupertinoIcons.calendar,
                                    stretch: true,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (ships.isNotEmpty) const SizedBox(height: 14),
                      for (final (i, ship) in ships.indexed)
                        _groupRow(
                          c,
                          index: i,
                          count: ships.length,
                          child: CupertinoButton(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 3,
                            ),
                            alignment: AlignmentDirectional.centerStart,
                            onPressed: () => _open<void>(
                              c,
                              _CatalogOfferPage(
                                product: ship,
                                quantity: 1,
                                wave: true,
                              ),
                            ),
                            child: Row(
                              children: [
                                _photo(c, ship['image'], 48, 48),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      RefugeText(
                                        ship['title'],
                                        style: TextStyle(
                                          color: prism.Theme.of(
                                            c,
                                          ).colorScheme.onSurface,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 10,
                                        runSpacing: 4,
                                        children: [
                                          RefugeText(
                                            storeMoney(ship['price']),
                                            style: TextStyle(
                                              color: prism.Theme.of(
                                                c,
                                              ).colorScheme.primary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          _tag(
                                            ship['available'] == true
                                                ? '有货'
                                                : '已售罄',
                                            c,
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Icon(
                                  CupertinoIcons.chevron_forward,
                                  size: 15,
                                  color: _muted(c),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: _action(
                    '官网购物车',
                    () => _checkout(c),
                    icon: CupertinoIcons.cart,
                    stretch: true,
                  ),
                ),
              ],
            ),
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
  bool viewedOfficialCart = false;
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
    final opened = await _checkout(context);
    if (mounted)
      setState(() {
        viewedOfficialCart = viewedOfficialCart || opened;
        busy = false;
      });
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
                if (o['max'] < o['min'] ||
                    widget.wave && (o['inCart'] as int) > 0)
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
                        if (!widget.wave)
                          OverflowBar(
                            alignment: MainAxisAlignment.spaceBetween,
                            spacing: 12,
                            children: [
                              const RefugeText('加入数量'),
                              RefugeControlCapsule(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (final (label, icon, allowed, step) in [
                                      (
                                        '减少',
                                        CupertinoIcons.minus,
                                        qty > o['min'],
                                        -1,
                                      ),
                                      (
                                        '增加',
                                        CupertinoIcons.plus,
                                        qty < o['max'],
                                        1,
                                      ),
                                    ]) ...[
                                      if (step > 0)
                                        RefugeText(
                                          '$qty',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      CupertinoButton(
                                        padding: EdgeInsets.zero,
                                        minimumSize: const Size(44, 44),
                                        onPressed: !busy && allowed
                                            ? () => setState(() => qty += step)
                                            : null,
                                        child: Icon(
                                          icon,
                                          size: 17,
                                          semanticLabel: interfaceLabel(
                                            c,
                                            label,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        if (widget.wave) _tag('订单完成后锁定库存', c),
                        const SizedBox(height: 8),
                        _action(
                          widget.wave ? '加购并前往结账' : '确认加入 $qty 件',
                          busy ? null : submit,
                          primary: true,
                          stretch: true,
                        ),
                      ],
                    ),
                  ),
              if (status == 'CONFIRMED') _info('RSI 已确认加入 $qty 件商品', c),
              if (error != null) _info(error!, c),
              if (o?['pending'] == true || status == 'UNCERTAIN')
                _action(
                  '我已核对，更新报价',
                  busy || !viewedOfficialCart ? null : review,
                ),
              if ((error != null && status != 'UNCERTAIN') ||
                  status == 'REJECTED')
                _action('更新官网报价', busy ? null : load),
              _action(
                '官网购物车',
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
