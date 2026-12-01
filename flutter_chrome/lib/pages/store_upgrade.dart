part of 'store_page.dart';

class _UpgradeStorePage extends StatefulWidget {
  const _UpgradeStorePage();
  @override
  State<_UpgradeStorePage> createState() => _UpgradeStoreState();
}

class _UpgradeStoreState extends State<_UpgradeStorePage> {
  List<StoreRow> ships = [];
  Set<int> eligible = {};
  StoreRow? target, edition, source, quote;
  bool loading = true, submitting = false;
  String? error, outcome;
  int sort = 0;
  final queries = <int, String>{};
  String get query => queries[step] ?? '';
  static const sorts = ['价格从低到高', '价格从高到低', '折扣优先', '按名称'];
  String currency = '';
  int generation = 0;
  int get step => target == null
      ? 0
      : edition == null
      ? 1
      : source == null
      ? 2
      : 3;
  @override
  void initState() {
    super.initState();
    unawaited(loadShips());
  }

  bool current(int version) => mounted && generation == version;
  void receive(StoreRow d) {
    ships = storeRows(d['ships']);
    currency = d['currency'] ?? '';
  }

  Future<void> loadShips() async {
    final version = ++generation;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (ships.isEmpty) {
        final cache = await appMap('store.ccus', {'mode': 'cache'});
        if (!current(version)) return;
        setState(() => receive(cache));
      }
      final live = await appMap('store.ccus');
      if (current(version)) setState(() => receive(live));
    } catch (e) {
      if (current(version)) setState(() => error = storeError(e));
    } finally {
      if (current(version)) setState(() => loading = false);
    }
  }

  Future<void> loadSources() async {
    final version = ++generation;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final d = await appMap('store.sources', {'sku': edition!['id']});
      if (current(version))
        setState(() => eligible = (d['ids'] as List).cast<int>().toSet());
    } catch (e) {
      if (current(version)) setState(() => error = storeError(e));
    } finally {
      if (current(version)) setState(() => loading = false);
    }
  }

  Future<void> loadQuote() async {
    final version = ++generation;
    setState(() {
      loading = true;
      quote = null;
      error = null;
      outcome = null;
    });
    try {
      final d = await appMap('store.upgradeQuote', {
        'source': source!['id'],
        'target': target!['id'],
        'sku': edition!['id'],
      });
      if (current(version))
        setState(() {
          quote = d;
          if ((d['inCart'] as int? ?? 0) > 0) {
            outcome = 'IN_CART';
          } else if (d['pending'] == true) {
            outcome = 'UNCERTAIN';
            error = '上次加购结果未确认，请核对官网购物车';
          }
        });
    } catch (e) {
      if (current(version)) setState(() => error = storeError(e));
    } finally {
      if (current(version)) setState(() => loading = false);
    }
  }

  void resetTo(int index) {
    generation++;
    setState(() {
      error = null;
      quote = null;
      outcome = null;
      loading = false;
      if (index < 3) source = null;
      if (index < 2) edition = null;
      if (index < 1) target = null;
    });
    if (index == 2) unawaited(loadSources());
  }

  void back() {
    if (submitting) return;
    if (step == 0) {
      Navigator.maybePop(context);
      return;
    }
    resetTo(step - 1);
  }

  Future<void> submit() async {
    final q = quote;
    if (q == null || submitting || outcome != null) return;
    setState(() => submitting = true);
    try {
      final ok = await _confirm(
        context,
        '确认舰船升级',
        '${source!['title']} → ${target!['title']}\n${edition!['title']} · ${q['price']}\n数量 1',
        '确认加入 RSI 购物车',
      );
      if (!ok || !mounted) return;
      final res = await appMap('store.addUpgrade', {'ticket': q['ticket']});
      if (mounted)
        setState(() {
          outcome = res['status'];
          error = outcome == 'CONFIRMED' ? null : res['message'];
        });
      if (mounted && outcome == 'CONFIRMED') await _checkout(context);
    } catch (e) {
      if (mounted)
        setState(() {
          error = storeError(e);
          quote = null;
        });
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  String price(int value) =>
      currency.isEmpty ? '币种待核验' : storeMoney(value, currency);
  int lowest(StoreRow ship) => storeRows(ship['skus'])
      .map((s) => s['price'] as int)
      .fold(ship['msrp'] as int, (a, b) => a < b ? a : b);
  bool owned(StoreRow ship) => ship['owned'] == true;

  Widget option(
    StoreRow row,
    String subtitle,
    String cost,
    VoidCallback onTap, {
    required int index,
    required int count,
    String? savings,
    bool inHangar = false,
  }) => MergeSemantics(
    key: ValueKey(row['id']),
    child: Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: _groupRow(
          context,
          index: index,
          count: count,
          child: Row(
            children: [
              if (row.containsKey('msrp')) ...[
                _photo(context, row['image'] as String?, 52, 52),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 5,
                      runSpacing: 3,
                      children: [
                        Text(
                          row['title'],
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -.2,
                          ),
                        ),
                        if (step != 2)
                          for (final (key, label, tint) in [
                            ('warbond', '战争债券', CupertinoColors.systemOrange),
                            ('limitedTime', '限时', CupertinoColors.systemPurple),
                            ('limited', '限定', CupertinoColors.systemIndigo),
                            ('limitedStock', '限量', CupertinoColors.systemTeal),
                          ])
                            if (row[key] == true ||
                                storeRows(
                                  row['skus'],
                                ).any((v) => v[key] == true))
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: tint
                                      .resolveFrom(context)
                                      .withValues(alpha: .16),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color:
                                        CupertinoTheme.of(context).brightness ==
                                            Brightness.dark
                                        ? tint.darkColor
                                        : Color.alphaBlend(
                                            const Color(0x60000000),
                                            tint.color,
                                          ),
                                  ),
                                ),
                              ),
                      ],
                    ),
                    if (subtitle.isNotEmpty) _tag(subtitle, context),
                    if (inHangar) _tag('已拥有', context),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .30,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      cost,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (savings != null)
                      Text(
                        '节省 $savings',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          color:
                              prism.Theme.of(context).brightness ==
                                  Brightness.dark
                              ? const Color(0xffffb45f)
                              : const Color(0xff975000),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              Icon(
                CupertinoIcons.chevron_forward,
                size: 14,
                color: CupertinoColors.tertiaryLabel.resolveFrom(context),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext c) {
    final stage = step;
    final matches = (stage == 1 ? storeRows(target!['skus']) : ships).where((
      s,
    ) {
      if (stage == 0 && storeRows(s['skus']).isEmpty) return false;
      if (stage == 2 &&
          (!eligible.contains(s['id']) ||
              s['id'] == target!['id'] ||
              s['msrp'] >= target!['msrp']))
        return false;
      return [s['title'], s['name'], s['focus'], s['manufacturer']].any(
        (v) => v.toString().toLowerCase().contains(query.trim().toLowerCase()),
      );
    }).toList();
    int amount(StoreRow s) => stage == 0
        ? lowest(s)
        : stage == 1
        ? s['price']
        : s['msrp'];
    int saving(StoreRow s) => stage == 0 ? (s['msrp'] as int) - lowest(s) : 0;
    matches.sort((a, b) {
      final names = a['title'].toString().compareTo(b['title'].toString());
      final cmp = switch (sort) {
        1 => amount(b).compareTo(amount(a)),
        2 => saving(b).compareTo(saving(a)),
        3 => names,
        _ => amount(a).compareTo(amount(b)),
      };
      return cmp == 0 ? names : cmp;
    });
    final stageTitle = ['选择目标舰船', '选择升级版本', '选择起始舰船', '确认升级与价格'][stage];
    final retry = stage == 0
        ? loadShips
        : stage == 2
        ? loadSources
        : loadQuote;
    return VisiblePageRefresh(
      onRefresh: () async {
        if (submitting || loading || outcome != null) return;
        if (step == 3) {
          await loadQuote();
        } else if (step == 2) {
          await loadSources();
        } else {
          await loadShips();
        }
      },
      child: PopScope(
        canPop: stage == 0 && !submitting,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && !submitting) back();
        },
        child: CupertinoPageScaffold(
          backgroundColor: _paper(c),
          child: SafeArea(
            child: Column(
              children: [
                RefugePageHeader(
                  key: ValueKey(stage),
                  title: '购买舰船升级',
                  leading: CupertinoNavigationBarBackButton(
                    previousPageTitle: '',
                    onPressed: back,
                  ),
                  searchLabel: stage == 0 || stage == 2 ? '搜索舰船' : null,
                  initialQuery: query,
                  onQuery: (q) => setState(() => queries[stage] = q),
                  moreLabel: '升级更多操作',
                  menu: [
                    if (stage == 0 || stage == 2)
                      PageMenuItem(
                        label: '排序',
                        icon: 'sort',
                        children: [
                          for (final (i, title) in sorts.indexed)
                            if (stage == 0 || i != 2)
                              PageMenuItem(
                                label: title,
                                checked: sort == i,
                                onPressed: () => setState(() => sort = i),
                              ),
                        ],
                      ),

                    if (source != null)
                      PageMenuItem(
                        label: '清除起始舰船',
                        icon: 'reset',
                        onPressed: submitting ? null : () => resetTo(2),
                      ),
                    if (target != null)
                      PageMenuItem(
                        label: '清除目标舰船',
                        icon: 'reset',
                        onPressed: submitting ? null : () => resetTo(0),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 8,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      stageTitle,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 22,
                      ),
                    ),
                  ),
                ),
                if (loading) const CupertinoActivityIndicator(),
                if (error != null && (stage >= 2 || ships.isEmpty))
                  _info(
                    error!,
                    c,
                    retry: loading || submitting || outcome == 'UNCERTAIN'
                        ? null
                        : retry,
                  ),
                if (stage < 3)
                  Expanded(
                    child: ListView.builder(
                      key: PageStorageKey((
                        stage,
                        target?['id'],
                        edition?['id'],
                      )),
                      padding: _insets,
                      itemCount: matches.length,
                      itemBuilder: (c, i) {
                        final s = matches[i];
                        if (stage == 1)
                          return option(
                            s,
                            storefrontVariant(s),
                            price(s['price']),
                            () {
                              setState(() {
                                edition = s;
                                eligible = {};
                                queries.remove(2);
                              });
                              unawaited(loadSources());
                            },
                            index: i,
                            count: matches.length,
                          );
                        final sub = [s['manufacturer'], s['focus']]
                            .whereType<String>()
                            .where((v) => v.isNotEmpty)
                            .join(' · ');
                        final difference = (s['msrp'] as int) - lowest(s);
                        return option(
                          s,
                          sub,
                          price(stage == 0 ? lowest(s) : s['msrp']),
                          () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            if (stage == 0) {
                              setState(() => target = s);
                            } else {
                              setState(() => source = s);
                              unawaited(loadQuote());
                            }
                          },
                          index: i,
                          count: matches.length,
                          savings: stage == 0 && difference > 0
                              ? price(difference)
                              : null,
                          inHangar: owned(s),
                        );
                      },
                    ),
                  )
                else
                  Expanded(
                    child: ListView(
                      padding: _insets,
                      children: [
                        _group(
                          c,
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final (label, ship) in [
                                ('起始舰船', source!),
                                ('目标舰船', target!),
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Row(
                                    children: [
                                      _photo(
                                        c,
                                        ship['image'] as String?,
                                        52,
                                        52,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            _tag(label, c),
                                            Text(
                                              ship['title'],
                                              style: const TextStyle(
                                                fontSize: 17,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            if (ship == target)
                                              _tag(edition!['title'], c),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              _tag('RSI 在线差价', c),
                              Text(
                                quote?['price'] ?? '等待报价',
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -.5,
                                  color: CupertinoColors.label.resolveFrom(c),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (outcome == null)
                          _action(
                            '加入购物车并前往官网',
                            quote == null || submitting ? null : submit,
                            primary: true,
                          ),
                        if (outcome == 'CONFIRMED') _info('升级已加入 RSI 购物车', c),
                        if (outcome == 'IN_CART')
                          _info("官网购物车中已有 ${quote?['inCart']} 件", c),
                        if (outcome == 'UNCERTAIN')
                          _action(
                            '已核对购物车，重新报价',
                            submitting
                                ? null
                                : () async {
                                    setState(() => submitting = true);
                                    try {
                                      // Obtain a fresh ticket if the previous submit already consumed it.
                                      await loadQuote();
                                      if (!mounted ||
                                          outcome != 'UNCERTAIN' ||
                                          quote == null)
                                        return;
                                      await appCall<bool>(
                                        'store.reviewUpgrade',
                                        {'ticket': quote!['ticket']},
                                      );
                                      if (mounted) await loadQuote();
                                    } catch (e) {
                                      if (mounted)
                                        setState(() => error = storeError(e));
                                    } finally {
                                      if (mounted)
                                        setState(() => submitting = false);
                                    }
                                  },
                          ),
                        if (outcome == 'CONFIRMED' ||
                            outcome == 'IN_CART' ||
                            outcome == 'UNCERTAIN' ||
                            error != null)
                          _action(
                            '打开 RSI 官网购物车',
                            submitting
                                ? null
                                : () async {
                                    if (submitting) return;
                                    setState(() => submitting = true);
                                    await _checkout(c);
                                    if (mounted)
                                      setState(() => submitting = false);
                                  },
                            primary: true,
                          ),
                      ],
                    ),
                  ),
                if (!loading && error == null && stage < 3 && matches.isEmpty)
                  _info('没有符合条件的舰船或版本', c),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String storefrontVariant(StoreRow row) => row['body']?.toString() ?? '';
}
