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
  String query = '', currency = '';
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
      eligible = {};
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
      if (current(version)) setState(() => quote = d);
    } catch (e) {
      if (current(version)) setState(() => error = storeError(e));
    } finally {
      if (current(version)) setState(() => loading = false);
    }
  }

  void resetTo(int index) {
    generation++;
    setState(() {
      query = '';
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
    String? badge,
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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row['title'],
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -.2,
                      ),
                    ),
                    if (subtitle.isNotEmpty) _tag(subtitle, context),
                    if (badge != null)
                      Text(
                        badge,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: CupertinoColors.secondaryLabel.resolveFrom(
                            context,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                flex: 0,
                child: Text(
                  cost,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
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
    if (stage == 2)
      matches.sort((a, b) => (a['msrp'] as int).compareTo(b['msrp']));
    final stageTitle = ['选择目标舰船', '选择升级版本', '选择起始舰船', '确认升级与价格'][stage];
    final retry = stage == 0
        ? loadShips
        : stage == 2
        ? loadSources
        : loadQuote;
    return VisiblePageRefresh(
      onRefresh: () async {
        if (submitting || loading) return;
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
                  onQuery: (q) => setState(() => query = q),
                  moreLabel: '升级更多操作',
                  menu: [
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
                if (error != null)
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
                      key: ValueKey(stage),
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
                                query = '';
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
                            if (stage == 0)
                              setState(() {
                                target = s;
                                query = '';
                              });
                            else {
                              setState(() {
                                source = s;
                                query = '';
                              });
                              unawaited(loadQuote());
                            }
                          },
                          index: i,
                          count: matches.length,
                          badge: stage == 0 && difference > 0
                              ? '节省 ${price(difference)}'
                              : owned(s)
                              ? '已拥有'
                              : null,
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
                              _tag('起始舰船', c),
                              Text(
                                source!['title'],
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 12),
                              _tag('目标舰船', c),
                              Text(
                                target!['title'],
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              _tag(edition!['title'], c),
                              const SizedBox(height: 16),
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
                            '确认升级与价格',
                            quote == null || submitting ? null : submit,
                            primary: true,
                          ),
                        if (outcome == 'CONFIRMED') _info('升级已加入 RSI 购物车', c),
                        if (outcome == 'CONFIRMED' || outcome == 'UNCERTAIN')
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
