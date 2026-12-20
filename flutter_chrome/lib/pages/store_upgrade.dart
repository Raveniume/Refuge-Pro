part of 'store_page.dart';

class _UpgradeStorePage extends StatefulWidget {
  const _UpgradeStorePage({this.initialTargetId});
  final int? initialTargetId;
  @override
  State<_UpgradeStorePage> createState() => _UpgradeStoreState();
}

class _UpgradeStoreState extends State<_UpgradeStorePage> {
  List<StoreRow> ships = [];
  final sourceChoices = <int, Set<int>>{};
  Set<int>? allSources;
  final pickerState = {
    _End.from: _PickerPreferences(),
    _End.to: _PickerPreferences(),
  };
  final updates = ValueNotifier<int>(0);
  final offersBySource = <int, Map<int, Map<int, int>>>{};

  void update(VoidCallback action) {
    setState(action);
    updates.value++;
  }

  @override
  void dispose() {
    updates.dispose();
    super.dispose();
  }

  List<StoreRow> editionsFor(StoreRow ship) {
    final variants = storeRows(ship['skus']);
    if (source == null) return variants;
    final confirmed = offersBySource[source!['id']];
    if (confirmed == null) return variants;
    final costs = confirmed[ship['id']] ?? {};
    return [
      for (final sku in variants)
        if (costs.containsKey(sku['id']))
          {...sku, 'upgradePrice': costs[sku['id']]},
    ];
  }

  StoreRow? target, edition, source, quote;
  bool loading = true, submitting = false;
  bool initialPick = true;
  String? error, outcome;
  String currency = '';
  int generation = 0;
  @override
  void initState() {
    super.initState();
    unawaited(loadShips());
  }

  (bool, int)? _language;
  int _namesRequest = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = context.dependOnInheritedWidgetOfExactType<RefugePreferences>();
    final next = (p?.values['translation'] ?? true, p?.dictionaryVersion ?? 0);
    final previous = _language;
    _language = next;
    if (previous != null && previous != next) unawaited(_relabel());
  }

  Future<void> _relabel() async {
    final request = ++_namesRequest;
    try {
      final cache = await appMap('store.ccus', {'mode': 'cache'});
      if (!mounted || request != _namesRequest) return;
      final indexed = {for (final s in storeRows(cache['ships'])) s['id']: s};
      if (indexed.isEmpty) return;
      StoreRow withNames(StoreRow row) {
        final cached = indexed[row['id']];
        if (cached == null) return row;
        final variants = {
          for (final sku in storeRows(cached['skus'])) sku['id']: sku,
        };
        return {
          ...row,
          'title': cached['title'],
          'alias': cached['alias'],
          'skus': [
            for (final sku in storeRows(row['skus']))
              {
                ...sku,
                if (variants[sku['id']] case final name?) ...{
                  'title': name['title'],
                  'alias': name['alias'],
                },
              },
          ],
        };
      }

      update(() {
        ships = ships.map(withNames).toList();
        if (source != null) source = withNames(source!);
        if (target != null) {
          target = withNames(target!);
          final label = storeRows(
            target!['skus'],
          ).where((v) => v['id'] == edition?['id']).firstOrNull;
          if (edition != null && label != null)
            edition = {...edition!, 'title': label['title']};
        }
      });
    } on Exception {
      // Keep the selected quote and the previous names if cache access fails.
    }
  }

  bool current(int version) => mounted && generation == version;
  void receive(StoreRow d) {
    ships = storeRows(d['ships']);
    allSources = (d['fromIds'] as List?)?.cast<int>().toSet();
    currency = d['currency'] ?? '';
    if (initialPick && widget.initialTargetId != null) {
      final found = ships
          .where(
            (s) =>
                s['id'] == widget.initialTargetId &&
                storeRows(s['skus']).isNotEmpty,
          )
          .firstOrNull;
      if (found != null) {
        target = found;
        initialPick = false;
      }
    }
  }

  Future<void> loadShips() async {
    final version = ++generation;
    update(() {
      loading = true;
      error = null;
    });
    try {
      if (ships.isEmpty) {
        final cache = await appMap('store.ccus', {'mode': 'cache'});
        if (!current(version)) return;
        update(() => receive(cache));
      }
      final live = await appMap('store.ccus');
      if (!current(version)) return;
      update(() {
        receive(live);
        final byId = {for (final ship in ships) ship['id']: ship};
        source = byId[source?['id']];
        target = byId[target?['id']];
        quote = null;
      });
      await reprice();
    } catch (e) {
      if (current(version)) update(() => error = storeError(e));
    } finally {
      if (current(version)) update(() => loading = false);
    }
  }

  Future<void> reprice() async {
    final version = ++generation;
    final from = source, to = target;
    update(() {
      loading = true;
      quote = null;
      outcome = null;
      error = null;
    });
    try {
      if (from != null && to == null) {
        final response = await appMap('store.targets', {'source': from['id']});
        if (!current(version)) return;
        if (response['currency'] != null && response['currency'] != currency)
          throw const FormatException('报价币种已变更，请刷新');
        update(() {
          offersBySource[from['id']] = {
            for (final ship in storeRows(response['targets']))
              ship['id'] as int: {
                for (final sku in storeRows(ship['skus']))
                  sku['id'] as int: sku['upgradePrice'] as int,
              },
          };
        });
      }
      if (to == null) return;
      final variants = editionsFor(to);
      final priorId = edition?['id'];
      update(() {
        edition =
            variants.where((e) => e['id'] == priorId).firstOrNull ??
            variants.firstOrNull;
      });
      if (edition == null) return;
      final sku = edition!['id'];
      if (from == null) {
        final cached = await appMap('store.sources', {
          'sku': sku,
          'mode': 'cache',
        });
        if (!current(version)) return;
        if (cached['known'] != false)
          update(
            () => sourceChoices[sku] = (cached['ids'] as List)
                .cast<int>()
                .toSet(),
          );
        final live = await appMap('store.sources', {'sku': sku});
        if (!current(version)) return;
        update(
          () => sourceChoices[sku] = (live['ids'] as List).cast<int>().toSet(),
        );
        return;
      }
      final q = await appMap('store.upgradeQuote', {
        'source': from['id'],
        'target': to['id'],
        'sku': sku,
      });
      if (!current(version)) return;
      update(() {
        quote = q;
        if (q['cartUnavailable'] == true) {
          outcome = 'CART_UNAVAILABLE';
        } else if (q['pending'] == true) {
          outcome = 'UNCERTAIN';
        } else if ((q['inCart'] as int? ?? 0) > 0) {
          outcome = 'IN_CART';
        }
      });
    } catch (e) {
      if (current(version)) update(() => error = storeError(e));
    } finally {
      if (current(version)) update(() => loading = false);
    }
  }

  Future<void> pick(_End end) async {
    if (submitting) return;
    // Refresh compatible choices while the prior selection stays in the summary.
    // Canceling a picker must leave both ends and its confirmed quote untouched.
    if (end == _End.from &&
        target != null &&
        edition != null &&
        source != null) {
      unawaited(refreshSourceChoices(edition!['id']));
    }
    final chosen = await refugeOptionsSheet<StoreRow>(
      context,
      (sc) => _UpgradePicker(
        end: end,
        preferences: pickerState[end]!,
        summary: this,
      ),
      height: .78,
    );
    if (!mounted || chosen == null) return;
    initialPick = false;
    update(() {
      if (end == _End.from) {
        source = chosen;
      } else {
        target = chosen;
        edition = null;
      }
    });
    await reprice();
  }

  Future<void> refreshSourceChoices(int sku) async {
    final version = generation;
    try {
      final live = await appMap('store.sources', {'sku': sku});
      if (current(version) && edition?['id'] == sku) {
        update(
          () => sourceChoices[sku] = (live['ids'] as List).cast<int>().toSet(),
        );
      }
    } catch (e) {
      if (current(version)) update(() => error = storeError(e));
    }
  }

  Future<void> submit() async {
    final q = quote;
    if (q == null || submitting || outcome != null) return;
    setState(() => submitting = true);
    try {
      final ok = await refugeOptionsSheet<bool>(
        context,
        (sc) => RefugeSheetPanel(
          title: '确认舰船升级',
          trailing: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => Navigator.pop(sc, false),
            child: const RefugeText('取消'),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _group(
                sc,
                Column(
                  children: [
                    for (final (label, ship) in [
                      ('起始舰船', source!),
                      ('目标舰船', target!),
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Row(
                          children: [
                            _photo(sc, ship['image'], 60, 44),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _tag(label, sc),
                                  RefugeText(
                                    ship['title'],
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 16,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    Container(
                      height: 1 / MediaQuery.devicePixelRatioOf(sc),
                      color: CupertinoColors.separator.resolveFrom(sc),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _tag('升级版本', sc),
                          RefugeText(edition!['title']),
                          const SizedBox(height: 10),
                          _tag('升级差价', sc),
                          RefugeText(
                            q['price'],
                            style: TextStyle(
                              color: prism.Theme.of(sc).colorScheme.primary,
                              fontWeight: FontWeight.w700,
                              fontSize: 21,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          footer: _action(
            '确认加购',
            () => Navigator.pop(sc, true),
            primary: true,
            stretch: true,
          ),
        ),
        height: .58,
      );
      if (ok != true || !mounted) return;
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
    required bool isSource,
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
                        if (!isSource)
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
  Widget endCard(_End end) {
    final selected = end == _End.from ? source : target;
    final color = prism.Theme.of(context).colorScheme;
    return CupertinoButton(
      key: ValueKey(end),
      padding: EdgeInsets.zero,
      onPressed: submitting ? null : () => pick(end),
      child: _group(
        context,
        Row(
          children: [
            if (selected == null)
              Container(
                width: 72,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  end == _End.from
                      ? CupertinoIcons.airplane
                      : CupertinoIcons.flag,
                  color: color.primary,
                ),
              )
            else
              _photo(context, selected['image'], 72, 56),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _tag(end == _End.from ? '起始舰船' : '目标舰船', context),
                  RefugeText(
                    selected?['title'] ?? '选择舰船',
                    style: TextStyle(
                      color: color.onSurface,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (selected != null) _tag(price(selected['msrp']), context),
                ],
              ),
            ),
            Icon(
              CupertinoIcons.chevron_forward,
              size: 16,
              color: color.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> checkCart() async {
    setState(() => submitting = true);
    try {
      final opened = await _checkout(context);
      if (!opened || !mounted || outcome != 'UNCERTAIN') return;
      await reprice();
      if (!mounted || outcome != 'UNCERTAIN' || quote == null) return;
      if (await _confirm(context, '核对官网购物车', '已检查该升级在官网购物车中的数量？', '已核对') &&
          mounted) {
        await appCall<bool>('store.reviewUpgrade', {
          'ticket': quote!['ticket'],
        });
        if (mounted) await reprice();
      }
    } catch (e) {
      if (mounted) setState(() => error = storeError(e));
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final versions = target == null ? <StoreRow>[] : editionsFor(target!);
    final inCart =
        outcome == 'IN_CART' ||
        outcome == 'CONFIRMED' ||
        outcome == 'UNCERTAIN';
    final hint = source == null
        ? '选择起始舰船'
        : target == null
        ? '选择目标舰船'
        : '等待报价';
    return VisiblePageRefresh(
      onRefresh: () async {
        if (!submitting && !loading && !inCart) await loadShips();
      },
      child: PopScope(
        canPop: !submitting,
        child: _page(
          c,
          '购买舰船升级',
          SafeArea(
            top: false,
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
                    children: [
                      endCard(_End.from),
                      const SizedBox(height: 10),
                      endCard(_End.to),
                      if (versions.length > 1) ...[
                        const SizedBox(height: 20),
                        _tag('升级版本', c),
                        const SizedBox(height: 6),
                        RefugeChoiceGroup(
                          children: [
                            for (final v in versions)
                              RefugeChoiceRow(
                                label:
                                    "${v['warbond'] == true
                                        ? interfaceLabel(context, '战争债券版')
                                        : v['title'] == 'Standard Edition'
                                        ? interfaceLabel(context, '标准版')
                                        : v['title']}  ${price(v['upgradePrice'] ?? v['price'])}",
                                selected: v['id'] == edition?['id'],
                                onTap: () {
                                  if (submitting || v['id'] == edition?['id'])
                                    return;
                                  setState(() => edition = v);
                                  unawaited(reprice());
                                },
                              ),
                          ],
                        ),
                      ] else if (edition?['warbond'] == true)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: _tag('战争债券', c),
                        ),
                      if (target != null &&
                          !loading &&
                          versions.isEmpty &&
                          error == null)
                        _info('该舰船当前没有可购升级', c),
                      if (error != null)
                        _info(error!, c, retry: submitting ? null : loadShips),
                      if (outcome == 'CART_UNAVAILABLE')
                        _info(
                          '暂时无法读取官网购物车',
                          c,
                          retry: submitting ? null : reprice,
                        ),
                      if (outcome == 'IN_CART')
                        _info("官网购物车中已有 ${quote?['inCart']} 件", c),
                      if (outcome == 'UNCERTAIN')
                        _info('上次加购结果未确认，请核对官网购物车', c),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _tag('升级差价', c),
                      RefugeText(
                        quote?['price'] ?? hint,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: quote == null
                              ? _muted(c)
                              : prism.Theme.of(c).colorScheme.primary,
                          fontSize: quote == null ? 15 : 22,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _action(
                        inCart || outcome == 'CART_UNAVAILABLE'
                            ? '官网购物车'
                            : '加入购物车',
                        submitting
                            ? null
                            : outcome == 'CART_UNAVAILABLE'
                            ? () async {
                                await _checkout(c);
                                if (mounted) await reprice();
                              }
                            : inCart
                            ? checkCart
                            : quote != null && !loading
                            ? submit
                            : null,
                        primary: true,
                        stretch: true,
                      ),
                    ],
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

enum _End { from, to }

class _PickerPreferences {
  String query = '';
  int sort = 0;
  double offset = 0;
}

class _UpgradePicker extends StatefulWidget {
  const _UpgradePicker({
    required this.end,
    required this.preferences,
    required this.summary,
  });
  final _End end;
  final _PickerPreferences preferences;
  final _UpgradeStoreState summary;
  @override
  State<_UpgradePicker> createState() => _PickerState();
}

class _PickerState extends State<_UpgradePicker> {
  late final search = TextEditingController(text: widget.preferences.query);
  late final scroll = prism.sheetScrollController(
    context,
    initialScrollOffset: widget.preferences.offset,
  );
  static const sorts = ['价格从低到高', '价格从高到低', '折扣优先', '按名称'];
  @override
  void dispose() {
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => ValueListenableBuilder(
    valueListenable: widget.summary.updates,
    builder: (c, _, child) {
      final m = widget.summary,
          from = widget.end == _End.from,
          prefs = widget.preferences;
      final q = CatalogQuery(prefs.query);
      int amount(StoreRow r) => from ? r['msrp'] : m.lowest(r);
      int saving(StoreRow r) => from ? 0 : m.facePrice(r) - amount(r);
      final rows =
          m.ships.where((s) {
            if (from) {
              final eligible = m.sourceChoices[m.edition?['id']];
              if (eligible != null && !eligible.contains(s['id'])) return false;
              if (eligible == null &&
                  m.allSources != null &&
                  !m.allSources!.contains(s['id']))
                return false;
              if (m.target != null && s['msrp'] >= m.target!['msrp'])
                return false;
            } else if (m.editionsFor(s).isEmpty ||
                m.source != null && s['msrp'] <= m.source!['msrp'])
              return false;
            return q.matches([
              s['title'],
              s['alias'],
              s['name'],
              s['manufacturer'],
              s['focus'],
              for (final sku in storeRows(s['skus'])) ...[
                sku['id'],
                sku['title'],
                sku['name'],
                sku['alias'],
                if (sku['warbond'] == true) 'Warbond 战争债券',
              ],
            ]);
          }).toList()..sort((a, b) {
            final byName = a['title'].toString().compareTo(
              b['title'].toString(),
            );
            final cmp = switch (prefs.sort) {
              1 => amount(b).compareTo(amount(a)),
              2 => saving(b).compareTo(saving(a)),
              3 => byName,
              _ => amount(a).compareTo(amount(b)),
            };
            return cmp == 0 ? byName : cmp;
          });
      return RefugeSheetPanel(
        title: from ? '选择起始舰船' : '选择目标舰船',
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: CupertinoSearchTextField(
                      controller: search,
                      placeholder: interfaceLabel(c, '搜索舰船'),
                      onChanged: (v) => setState(() {
                        prefs.query = v;
                        if (scroll.hasClients) scroll.jumpTo(0);
                      }),
                    ),
                  ),
                  const SizedBox(width: 6),
                  refugeCatalogTool(c, '排序', RefugeGlyphs.sort, () async {
                    final chosen = await refugeChoice(c, '排序', {
                      for (final (i, name) in sorts.indexed)
                        if (!from || i != 2) i: name,
                    }, prefs.sort);
                    if (chosen != null && mounted)
                      setState(() => prefs.sort = chosen);
                  }),
                ],
              ),
            ),
            if (from &&
                m.target != null &&
                m.sourceChoices[m.edition?['id']] == null &&
                m.error != null &&
                rows.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: _tag('可用起点待官网确认', c),
              ),
            if (rows.isEmpty && m.loading) const CupertinoActivityIndicator(),
            if (rows.isEmpty && !m.loading)
              _info(
                from && m.ships.isNotEmpty || prefs.query.trim().isNotEmpty
                    ? '没有符合条件的舰船'
                    : m.error ?? '没有符合条件的舰船',
                c,
                retry: m.error == null ? null : m.loadShips,
              ),
            Expanded(
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.depth == 0) prefs.offset = n.metrics.pixels;
                  return false;
                },
                child: ListView.builder(
                  controller: scroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  itemCount: rows.length,
                  itemBuilder: (c, i) {
                    final r = rows[i], discount = saving(r);
                    return m.option(
                      r,
                      [r['manufacturer'], r['focus']]
                          .whereType<String>()
                          .where((v) => v.isNotEmpty)
                          .join('  '),
                      !from &&
                              m.source != null &&
                              !m.offersBySource.containsKey(m.source!['id'])
                          ? 'MSRP ${m.price(r['msrp'])}'
                          : m.price(amount(r)),
                      () => Navigator.pop(c, r),
                      index: i,
                      count: rows.length,
                      isSource: from,
                      inHangar: from && m.owned(r),
                      savings: discount > 0 ? m.price(discount) : null,
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
