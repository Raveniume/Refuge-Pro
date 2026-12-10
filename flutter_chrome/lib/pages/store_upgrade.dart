part of 'store_page.dart';

class _UpgradeStorePage extends StatefulWidget {
  const _UpgradeStorePage();
  @override
  State<_UpgradeStorePage> createState() => _UpgradeStoreState();
}

class _UpgradeStoreState extends State<_UpgradeStorePage> {
  List<StoreRow> ships = [];
  Set<int> eligible = {};
  Set<int>? allSources;
  bool choosingSource = false;
  final offersBySource = <int, Map<int, Map<int, int>>>{};
  List<StoreRow> editionsFor(StoreRow ship) {
    final variants = storeRows(ship['skus']);
    if (source == null) return variants;
    final costs = offersBySource[source!['id']]?[ship['id']] ?? {};
    return [
      for (final sku in variants)
        if (costs.containsKey(sku['id']))
          {...sku, 'upgradePrice': costs[sku['id']]},
    ];
  }

  StoreRow? target, edition, source, quote;
  bool loading = true, submitting = false;
  String? error, outcome;
  int sort = 0;
  final queries = <int, String>{};
  String get query => queries[step] ?? '';
  static const sorts = ['价格从低到高', '价格从高到低', '折扣优先', '按名称'];
  String currency = '';
  int generation = 0;
  int get step => choosingSource
      ? 2
      : target == null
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
    allSources = (d['fromIds'] as List?)?.cast<int>().toSet();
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
      final sku = edition!['id'];
      if (eligible.isEmpty) {
        final cached = await appMap('store.sources', {
          'sku': sku,
          'mode': 'cache',
        });
        if (!current(version)) return;
        setState(() => eligible = (cached['ids'] as List).cast<int>().toSet());
      }
      final d = await appMap('store.sources', {'sku': sku});
      if (current(version))
        setState(() => eligible = (d['ids'] as List).cast<int>().toSet());
    } catch (e) {
      if (current(version)) setState(() => error = storeError(e));
    } finally {
      if (current(version)) setState(() => loading = false);
    }
  }

  Future<void> loadTargets() async {
    final version = ++generation;
    final id = source!['id'] as int;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final response = await appMap('store.targets', {'source': id});
      if (!current(version)) return;
      setState(() {
        offersBySource[id] = {
          for (final ship in storeRows(response['targets']))
            ship['id'] as int: {
              for (final sku in storeRows(ship['skus']))
                sku['id'] as int: sku['upgradePrice'] as int,
            },
        };
        if (target != null) {
          final available = editionsFor(target!);
          if (available.isEmpty) target = null;
          edition = available.length == 1 ? available.single : null;
        }
      });
      if (step == 3) await loadQuote();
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
      choosingSource = index == 2;
      if (index == 2) source = null;
      if (index < 2) edition = null;
      if (index == 0) target = null;
    });
    if (ships.isEmpty) {
      unawaited(loadShips());
      return;
    }
    if (index == 2 && edition != null) unawaited(loadSources());
    if (index == 0 && source != null) unawaited(loadTargets());
  }

  void back() {
    if (submitting) return;
    if (step == 0) {
      Navigator.maybePop(context);
    } else if (step == 3) {
      resetTo(2);
    } else if (step == 2 &&
        target != null &&
        storeRows(target!['skus']).length > 1) {
      resetTo(1);
    } else {
      resetTo(0);
    }
  }

  Future<void> submit() async {
    final q = quote;
    if (q == null || submitting || outcome != null) return;
    setState(() => submitting = true);
    try {
      final ok = await _confirm(
        context,
        '确认舰船升级',
        '${source!['title']} → ${target!['title']}\n${edition!['title']}  ${q['price']}\n数量 1',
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
  int facePrice(StoreRow ship) =>
      (ship['msrp'] as int) - (source?['msrp'] as int? ?? 0);
  int lowest(StoreRow ship) {
    final editions = editionsFor(ship);
    if (editions.isEmpty) return facePrice(ship);
    return editions
        .map((s) => (s['upgradePrice'] ?? s['price']) as int)
        .reduce((a, b) => a < b ? a : b);
  }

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
                        RefugeText(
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
                            if (!(step == 1 && key == 'warbond') &&
                                (row[key] == true ||
                                    storeRows(
                                      row['skus'],
                                    ).any((v) => v[key] == true)))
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
                                child: RefugeText(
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
                    RefugeText(
                      cost,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (savings != null)
                      RefugeText(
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
    final matches = (stage == 1 ? editionsFor(target!) : ships).where((s) {
      if (stage == 0 &&
          (editionsFor(s).isEmpty ||
              source != null &&
                  (s['id'] == source!['id'] || s['msrp'] <= source!['msrp'])))
        return false;
      if (stage == 2 &&
          ((edition != null && !eligible.contains(s['id'])) ||
              (edition == null &&
                  allSources != null &&
                  !allSources!.contains(s['id'])) ||
              (target != null &&
                  (s['id'] == target!['id'] || s['msrp'] >= target!['msrp']))))
        return false;
      return [
        s['title'],
        s['alias'],
        s['name'],
        s['focus'],
        s['manufacturer'],
      ].any(
        (v) => v.toString().toLowerCase().contains(query.trim().toLowerCase()),
      );
    }).toList();
    int amount(StoreRow s) => stage == 0
        ? lowest(s)
        : stage == 1
        ? s['upgradePrice'] ?? s['price']
        : s['msrp'];
    int saving(StoreRow s) => stage == 0 ? facePrice(s) - lowest(s) : 0;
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
        ? (source == null ? loadShips : loadTargets)
        : stage == 2
        ? (edition == null ? loadShips : loadSources)
        : loadQuote;
    return VisiblePageRefresh(
      onRefresh: () async {
        if (submitting || loading || outcome != null) return;
        if (step == 3) {
          await loadQuote();
        } else if (step == 2 && edition != null) {
          await loadSources();
        } else if (step == 0 && source != null) {
          await loadTargets();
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
                  leading: _back(c, back),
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
                if (stage < 3)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: _group(
                      c,
                      Column(
                        children: [
                          for (final (label, ship, editStep) in [
                            ('起始舰船', source, 2),
                            ('目标舰船', target, 0),
                          ])
                            CupertinoListTile(
                              leading: ship == null
                                  ? const Icon(CupertinoIcons.airplane)
                                  : _photo(c, ship['image'], 36, 36),
                              title: RefugeText(ship?['title'] ?? label),
                              subtitle: ship == null ? null : RefugeText(label),
                              trailing: const Icon(
                                CupertinoIcons.chevron_forward,
                                size: 15,
                              ),
                              onTap: () => resetTo(editStep),
                            ),
                        ],
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 8,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: RefugeText(
                      stageTitle,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 22,
                      ),
                    ),
                  ),
                ),
                if (loading && stage < 3 && matches.isEmpty)
                  const CupertinoActivityIndicator(),
                if (error != null &&
                    (stage >= 2 || source != null || ships.isEmpty))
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
                            price(s['upgradePrice'] ?? s['price']),
                            () {
                              setState(() {
                                edition = s;
                                eligible = {};
                                queries.remove(2);
                              });
                              if (source == null) {
                                unawaited(loadSources());
                              } else {
                                unawaited(loadQuote());
                              }
                            },
                            index: i,
                            count: matches.length,
                          );
                        final sub = [s['manufacturer'], s['focus']]
                            .whereType<String>()
                            .where((v) => v.isNotEmpty)
                            .join('  ');
                        final difference = facePrice(s) - lowest(s);
                        return option(
                          s,
                          sub,
                          price(stage == 0 ? lowest(s) : s['msrp']),
                          () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            if (stage == 0) {
                              final editions = editionsFor(s);
                              setState(() {
                                target = s;
                                edition = editions.length == 1
                                    ? editions.single
                                    : null;
                                eligible = {};
                                queries.remove(2);
                              });
                              if (edition != null) {
                                if (source == null) {
                                  unawaited(loadSources());
                                } else {
                                  unawaited(loadQuote());
                                }
                              }
                            } else {
                              setState(() {
                                source = s;
                                choosingSource = false;
                              });
                              if (edition == null) {
                                unawaited(loadTargets());
                              } else {
                                unawaited(loadQuote());
                              }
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
                                CupertinoButton(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  onPressed: submitting
                                      ? null
                                      : () => resetTo(ship == target ? 0 : 2),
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
                                            RefugeText(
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
                              RefugeText(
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
