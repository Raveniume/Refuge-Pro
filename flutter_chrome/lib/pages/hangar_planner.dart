part of 'hangar_page.dart';

class _Planner extends StatefulWidget {
  const _Planner({
    super.key,
    required this.groups,
    required this.account,
    required this.translate,
    required this.after,
  });
  final List<_Row> groups;
  final String? account;
  final bool translate;
  final Future<void> Function() after;
  @override
  State<_Planner> createState() => _PlannerState();
}

class _PlannerState extends State<_Planner> {
  List<_Row> starts = [], targets = [];
  _Row? start, target, plan;
  int objective = 0, epoch = 0;
  bool loading = true, calculating = false;
  String error = '';
  @override
  void initState() {
    super.initState();
    _catalog();
  }

  @override
  void didUpdateWidget(_Planner old) {
    super.didUpdateWidget(old);
    if (old.translate != widget.translate) _catalog();
  }

  Future<void> _catalog() async {
    final stamp = ++epoch;
    setState(() {
      loading = starts.isEmpty;
      error = '';
      calculating = false;
    });
    unawaited(_refreshSources(stamp));
    void accept(_Row data) {
      setState(() {
        starts = _rows(data['starts']);
        targets = _rows(data['targets']);
        start = starts
            .where(
              (s) =>
                  s['id'] == start?['id'] &&
                  s['inventoryKey'] == start?['inventoryKey'],
            )
            .firstOrNull;
        target = targets
            .where(
              (s) =>
                  s['id'] == target?['id'] &&
                  (start == null || s['price'] > start!['price']),
            )
            .firstOrNull;
        if (start == null || target == null) plan = null;
        loading = starts.isEmpty;
      });
    }

    try {
      if (starts.isEmpty) {
        try {
          final saved = await appMap('hangar.catalog', {
            'translate': widget.translate,
            'cacheOnly': true,
          });
          if (!mounted || stamp != epoch) return;
          if (_rows(saved['starts']).isNotEmpty) accept(saved);
        } on PlatformException {
          // The live catalogue may still be available on a first installation.
        }
      }
      final data = await appMap('hangar.catalog', {
        'translate': widget.translate,
      });
      if (!mounted || stamp != epoch) return;
      accept(data);
      if (plan != null && start != null && target != null) await _calculate();
    } catch (e) {
      if (mounted && stamp == epoch) setState(() => error = _error(e));
    } finally {
      if (mounted && stamp == epoch) setState(() => loading = false);
    }
  }

  Future<void> _refreshSources(int stamp) async {
    try {
      final response = await appMap('hangar.plannerSources');
      if (response['updated'] == true &&
          mounted &&
          stamp == epoch &&
          plan != null)
        await _calculate();
    } on Exception {
      // The planner still has the last account-scoped market snapshot.
    }
  }

  Future<void> _pick(bool from) async {
    final choices = (from ? starts : targets)
        .where(
          (s) => from
              ? target == null || s['price'] < target!['price']
              : start == null || s['price'] > start!['price'],
        )
        .toList();
    choices.sort((a, b) => (a['price'] as int).compareTo(b['price'] as int));
    final selected = await _showHangarSheet<_Row>(
      context,
      _ShipPicker(
        title: from ? '选择起始舰船' : '选择目标舰船',
        ships: choices,
        current: from ? start : target,
      ),
    );
    if (mounted && selected != null)
      setState(() {
        if (from) {
          start = selected;
        } else {
          target = selected;
        }
        plan = null;
        error = '';
      });
  }

  Future<void> _calculate() async {
    if (calculating || start == null || target == null) return;
    final stamp = epoch;
    setState(() {
      calculating = true;
      error = '';
    });
    try {
      final args = {
        'start': start!['id'],
        if (start!['inventoryKey'] != null)
          'inventoryKey': start!['inventoryKey'],
        'target': target!['id'],
        'objective': objective,
        'translate': widget.translate,
      };
      final data = await appMap('hangar.plan', args);
      if (!mounted || stamp != epoch) return;
      setState(() => plan = data);
      if (_rows(data['steps']).any((step) => step['owned'] != true)) {
        unawaited(_verifyRoute(args, data, stamp));
      }
    } catch (e) {
      if (mounted && stamp == epoch) setState(() => error = _error(e));
    } finally {
      if (mounted && stamp == epoch) setState(() => calculating = false);
    }
  }

  Future<void> _verifyRoute(
    Map<String, dynamic> args,
    _Row preview,
    int stamp,
  ) async {
    try {
      final verified = await appMap('hangar.plan', {
        ...args,
        'verifyStore': true,
      });
      if (mounted && epoch == stamp && identical(plan, preview))
        setState(() => plan = verified);
    } on Exception {
      // Keep the estimate if this account's live source quotes cannot be read.
    }
  }

  @override
  Widget build(BuildContext c) {
    final upgrades = widget.groups
        .where((g) => _rows(g['members']).firstOrNull?['upgrade'] == true)
        .toList();
    final count = upgrades.fold<int>(0, (n, g) => n + (g['quantity'] as int));
    final route = plan;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.start,
          spacing: 10,
          children: [
            const RefugeText(
              '升级规划',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            refugeCatalogTool(
              c,
              '机库 CCU $count',
              RefugeGlyphs.save,
              () => _push(
                c,
                _OwnedUpgrades(upgrades, widget.account, widget.after),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _group(c, [
          _tile(
            c,
            '起始舰船',
            leading: Icon(CupertinoIcons.circle, size: 16, color: _sub(c)),
            subtitle: start?['owned'] != true
                ? null
                : [
                    '现价 ${_usd(start!['price'])}',
                    if (start!['paid'] is int)
                      '已省 ${_usd((start!['price'] as int) - (start!['paid'] as int))}'
                    else
                      '按舰船标价估算',
                  ].join('  '),
            trailing: _selection(c, start),
            tap: calculating || starts.isEmpty ? null : () => _pick(true),
          ),
          _tile(
            c,
            '目标舰船',
            leading: Icon(
              CupertinoIcons.location_fill,
              size: 16,
              color: _accent(c),
            ),
            trailing: _selection(c, target),
            tap: calculating || targets.isEmpty ? null : () => _pick(false),
          ),
        ]),
        _title('路线偏好'),
        _group(c, [
          for (final (i, name) in ['最低总成本', '最少追加支出'].indexed)
            _tile(
              c,
              name,
              subtitle: i == 0 ? null : '仅计算还需购买的 CCU',
              selected: objective == i,
              tap: calculating
                  ? null
                  : () => setState(() {
                      objective = i;
                      plan = null;
                    }),
            ),
        ]),
        if (loading)
          const Padding(
            padding: EdgeInsets.all(8),
            child: CupertinoActivityIndicator(),
          ),
        if (error.isNotEmpty)
          _tile(c, error, trailing: _pill(c, '重试', _catalog)),
        const SizedBox(height: 12),
        if (route == null)
          CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: loading || calculating || start == null || target == null
                ? null
                : _calculate,
            child: RefugeControlCapsule(
              active: !loading && start != null && target != null,
              child: SizedBox(
                width: double.infinity,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Center(
                    child: calculating
                        ? const CupertinoActivityIndicator()
                        : RefugeText(
                            '计算升级路线',
                            style: TextStyle(
                              color: loading || start == null || target == null
                                  ? _sub(c)
                                  : _accent(c).computeLuminance() > .179
                                  ? CupertinoColors.black
                                  : CupertinoColors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          )
        else ...[
          Row(
            children: [
              const Expanded(
                child: RefugeText(
                  '升级路线',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
              ),
              refugeCatalogTool(c, '重新计算', RefugeGlyphs.refresh, _calculate),
            ],
          ),
          const SizedBox(height: 6),
          _group(c, [
            if (start != null)
              _tile(
                c,
                _s(start!['name']),
                leading: _image(c, start!['image'], side: 44),
                subtitle: start!['owned'] == true ? '机库已有' : '起始舰船',
                trailing: RefugeText(
                  "${start!['paid'] == null ? '≈' : ''}${_usd(start!['paid'] ?? start!['price'])}",
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            for (final step in _rows(route['steps']))
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          CupertinoIcons.arrow_right_circle,
                          size: 21,
                          color: _stepColor(c, step),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: RefugeText(
                            "${step['from']} → ${step['to']}",
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        RefugeText(
                          "${step['estimated'] == true ? '≈' : ''}${_usd(step['price'])}",
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 12,
                      runSpacing: 3,
                      children: [
                        RefugeText(
                          _originLabel(step),
                          style: TextStyle(
                            color: _stepColor(c, step),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if ((step['hangarCopies'] ?? 0) > 1 ||
                            (step['owned'] != true &&
                                (step['hangarCopies'] ?? 0) == 1))
                          _muted(
                            c,
                            "${interfaceLabel(c, '机库')} ×${step['hangarCopies']}",
                          ),
                        if ((step['buybackCopies'] ?? 0) > 0 &&
                            step['origin'] != 'BUYBACK')
                          _muted(
                            c,
                            "${interfaceLabel(c, '回购')} ×${step['buybackCopies']}",
                          ),
                      ],
                    ),
                    if (step['msrp'] != null) _stepTotals(c, step),
                  ],
                ),
              ),
          ]),
          _title('成本明细'),
          _group(c, [
            _value(
              c,
              route['estimatedTotal'] == true ? '预估 CCU 链可融价值' : 'CCU 链可融价值',
              _usd(route['total']),
            ),
            if (start?['owned'] == true) ...[
              _value(c, '起始舰船现价', _usd(start!['price'])),
              if (start!['paid'] is int) ...[
                _value(c, '起点认购可融价', _usd(start!['paid'])),
                _value(
                  c,
                  '起始舰船优惠',
                  _usd((start!['price'] as int) - (start!['paid'] as int)),
                ),
              ],
            ],
            _value(
              c,
              '机库 CCU 成本',
              "${route['estimatedOwned'] == true ? '≈' : ''}${_usd(route['owned'])}",
            ),
            _value(
              c,
              '补入金额',
              "${route['estimatedRemaining'] == true ? '≈' : ''}${_usd(route['remaining'])}",
            ),
            _value(c, '标准差价', _usd(route['standard'])),
            _value(
              c,
              '节省现金',
              "${route['estimatedRemaining'] == true ? '≈' : ''}${_usd(route['savings'])}",
            ),
            if (start?['paid'] is int &&
                target?['price'] is int &&
                route['total'] is int)
              _value(
                c,
                '含起始舰船的总优惠',
                "${route['estimatedTotal'] == true ? '≈' : ''}${_usd((target!['price'] as int) - (route['total'] as int))}",
              ),
          ]),
        ],
      ],
    );
  }

  Widget _stepTotals(BuildContext c, _Row step) {
    final estimate = step['runningEstimate'] == true ? '≈' : '';
    final values = [
      ('MSRP', _routeAmount(step['msrp'])),
      ('预计累计可融价', '$estimate${_routeAmount(step['melt'])}'),
      (
        '累计优惠',
        '$estimate${_routeAmount(step['savings'])}${_percentage(step['savings'], step['msrp'])}',
      ),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: LayoutBuilder(
        builder: (context, box) {
          final stacked =
              box.maxWidth < MediaQuery.textScalerOf(context).scale(13) * 21;
          if (stacked) {
            return Column(
              children: [
                for (final (label, value) in values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Expanded(child: _muted(c, label)),
                        Flexible(
                          child: RefugeText(value, textAlign: TextAlign.end),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (index, entry) in values.indexed)
                Expanded(
                  flex: index == 2 ? 5 : 3,
                  child: Column(
                    crossAxisAlignment: index == 2
                        ? CrossAxisAlignment.end
                        : CrossAxisAlignment.start,
                    children: [
                      RefugeText(
                        entry.$1,
                        style: TextStyle(color: _sub(c), fontSize: 12),
                      ),
                      const SizedBox(height: 3),
                      RefugeText(
                        entry.$2,
                        style: TextStyle(
                          color: _text(c),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  String _percentage(dynamic savings, dynamic msrp) =>
      savings is num && msrp is num && msrp > 0
      ? ' (${(100 * savings / msrp).toStringAsFixed(1)}%)'
      : '';

  String _originLabel(_Row step) => switch (step['origin']) {
    'STORE' => step['storeQuoteVerified'] == true ? '商店在售' : '商店候选',
    'BUYBACK' =>
      (step['buybackCopies'] ?? 0) > 1
          ? "${interfaceLabel(context, '回购')} ×${step['buybackCopies']}"
          : '回购',
    'MISSING' => '缺少',
    'UNKNOWN' => '库存待确认',
    _ => step['owned'] == true ? '机库已有' : '待购买',
  };

  Color _stepColor(BuildContext c, _Row step) => switch (step['origin']) {
    'STORE' => _accent(c),
    'BUYBACK' => CupertinoColors.systemOrange.resolveFrom(c),
    'MISSING' => CupertinoColors.systemRed.resolveFrom(c),
    'UNKNOWN' => _sub(c),
    _ =>
      step['owned'] == true
          ? CupertinoColors.systemGreen.resolveFrom(c)
          : _sub(c),
  };

  Widget _selection(BuildContext c, _Row? ship) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(c).width * .47),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: RefugeText(
            _s(ship?['name'], '选择'),
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 15, color: _sub(c)),
          ),
        ),
        const SizedBox(width: 6),
        Icon(CupertinoIcons.chevron_right, color: _sub(c), size: 14),
      ],
    ),
  );
}

class _ShipPicker extends StatefulWidget {
  const _ShipPicker({
    required this.title,
    required this.ships,
    required this.current,
  });
  final String title;
  final List<_Row> ships;
  final _Row? current;
  @override
  State<_ShipPicker> createState() => _ShipPickerState();
}

class _ShipPickerState extends State<_ShipPicker>
    with prism.ArrivalCacheExtentMixin<_ShipPicker> {
  String query = '';
  @override
  Widget build(BuildContext c) {
    final q = CatalogQuery(query);
    final matching = widget.ships.where(
      (s) => q.matches([s['name'], s['original'], s['alias']]),
    );
    final rows = <dynamic>[];
    for (final owned in [true, false]) {
      final part = matching.where((s) => s['owned'] == owned);
      if (part.isNotEmpty) rows.addAll([owned ? '机库已有' : '舰船目录', ...part]);
    }
    return _panel(
      c,
      widget.title,
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: CupertinoSearchTextField(
              placeholder: interfaceLabel(c, '搜索舰船'),
              onChanged: (v) {
                final scroll = PrimaryScrollController.maybeOf(c);
                if (scroll != null && scroll.positions.length == 1)
                  scroll.jumpTo(0);
                setState(() => query = v);
              },
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? const Center(child: RefugeText('没有符合条件的舰船'))
                : ListView.builder(
                    scrollCacheExtent: arrivalCacheExtent,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: rows.length,
                    itemBuilder: (c, i) {
                      final value = rows[i];
                      if (value is String) return _title(value);
                      final r = value as _Row;
                      final chosen =
                          r['id'] == widget.current?['id'] &&
                          r['inventoryKey'] == widget.current?['inventoryKey'];
                      return Column(
                        children: [
                          _tile(
                            c,
                            _s(r['name']),
                            leading: _image(c, r['image'], side: 52),
                            subtitle: r['owned'] == true
                                ? (r['paid'] is num
                                      ? '可融 ${_usd(r['paid'])}${r['inventoryKey'] == null ? '' : "  #${r['inventoryKey'].toString().split('/').first}"}'
                                      : '参考标价')
                                : null,
                            selected: chosen,
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                RefugeText(
                                  _routeAmount(r['price']),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 16,
                                    color: chosen ? _accent(c) : _text(c),
                                  ),
                                ),
                                if (chosen)
                                  Padding(
                                    padding: const EdgeInsets.only(left: 6),
                                    child: Icon(
                                      CupertinoIcons.check_mark,
                                      size: 18,
                                      color: _accent(c),
                                    ),
                                  ),
                              ],
                            ),
                            tap: () => Navigator.pop(c, r),
                          ),
                          _line(c),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _OwnedUpgrades extends StatefulWidget {
  const _OwnedUpgrades(this.groups, this.account, this.after);
  final List<_Row> groups;
  final String? account;
  final Future<void> Function() after;
  @override
  State<_OwnedUpgrades> createState() => _OwnedUpgradesState();
}

class _OwnedUpgradesState extends State<_OwnedUpgrades> {
  String query = '';
  int order = 0;
  bool eligible = false;
  @override
  Widget build(BuildContext c) {
    final q = CatalogQuery(query);
    final rows = [
      for (final group in widget.groups)
        for (final r in _rows(group['members']))
          if ((!eligible || r['canApply'] == true) &&
              q.matches([
                for (final key in const [
                  'name',
                  'original',
                  'alias',
                  'from',
                  'to',
                  'rawFrom',
                  'rawTo',
                  'aliasFrom',
                  'aliasTo',
                ])
                  r[key],
              ]))
            (r, group),
    ];
    rows.sort(
      (a, b) => order == 2
          ? _price(b.$1['price']).compareTo(_price(a.$1['price']))
          : _s(
              a.$1[order == 1 ? 'to' : 'from'],
            ).compareTo(_s(b.$1[order == 1 ? 'to' : 'from'])),
    );
    return _screen(
      c,
      '机库 CCU',
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: CupertinoSearchTextField(
              placeholder: interfaceLabel(c, '搜索 CCU'),
              onChanged: (v) => setState(() => query = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.start,
              spacing: 6,
              children: [
                _muted(c, '${rows.length} 件'),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _pill(c, ['来源', '目标', '可融价'][order], () async {
                      final n = await _choose(c, '排序', {
                        0: '来源',
                        1: '目标',
                        2: '可融价',
                      }, order);
                      if (mounted && n != null) setState(() => order = n);
                    }),
                    _pill(
                      c,
                      eligible ? '仅可应用' : '全部',
                      () => setState(() => eligible = !eligible),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? const Center(child: RefugeText('没有匹配的 CCU'))
                : ListView.builder(
                    itemCount: rows.length,
                    itemBuilder: (c, i) {
                      final (r, g) = rows[i];
                      return _tile(
                        c,
                        '${_s(r['from'])} → ${_s(r['to'])}',
                        subtitle: '#${r['id']}  可融 ${r['price']}',
                        tap: () => _showHangarSheet(
                          c,
                          _Detail(
                            r: r,
                            members: _rows(g['members']),
                            account: widget.account,
                            after: widget.after,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

String _routeAmount(dynamic cents) =>
    _usd(cents).replaceFirst(RegExp(r'\.00$'), '');
