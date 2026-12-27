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
  Map<int, _Row> upgradePrices = {};
  _Row? start, target, plan;
  int objective = 0, epoch = 0;
  final pinned = <String, String>{}, excluded = <String, String>{};
  String? selection;
  String fingerprint(_Row v) =>
      _rows(v['steps']).map((step) => step['key']).join('/');
  Future<void> _constrain(_Row step, bool pin) async {
    if (calculating) return;
    final id = _s(step['key']);
    final changed = pin ? pinned : excluded;
    final original = Map<String, String>.of(changed);
    final other = pin ? excluded : pinned;
    final before = other.remove(id);
    if (changed.remove(id) == null)
      changed[id] = "${step['from']} → ${step['to']}";
    final ticket = ++epoch;
    await _calculate();
    if (mounted && ticket == epoch && error.isNotEmpty) {
      setState(() {
        changed
          ..clear()
          ..addAll(original);
        if (before != null) other[id] = before;
      });
    }
  }

  Future<void> refreshQuotes() async {
    if (calculating || loading) return;
    final stamp = ++epoch;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final status = await appMap('hangar.plannerSources');
      if (!mounted || stamp != epoch) return;
      await _calculate();
      if (mounted &&
          stamp == epoch &&
          status['storeUpdated'] != true &&
          error.isEmpty) {
        setState(() => error = '未能刷新商店，保留已有报价');
      }
    } on Exception catch (e) {
      if (mounted && stamp == epoch) setState(() => error = _error(e));
    } finally {
      if (mounted && stamp == epoch) setState(() => loading = false);
    }
  }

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
        upgradePrices = {
          for (final row in _rows(data['upgrades'])) row['id'] as int: row,
        };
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
        epoch++;
        pinned.clear();
        excluded.clear();
        selection = null;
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
        'pinned': pinned.keys.toList(),
        'excluded': excluded.keys.toList(),
        'translate': widget.translate,
      };
      final data = await appMap('hangar.plan', args);
      if (!mounted || stamp != epoch) return;
      setState(() => plan = data);
      if ([data,..._rows(data['routes'])].any((row)=>_rows(row['steps']).any((step) => step['owned'] != true))) {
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
    final routes = _rows(plan?['routes']);
    final route =
        routes.where((r) => fingerprint(r) == selection).firstOrNull ??
        routes.firstOrNull ??
        plan;
    final canEdit = !loading && !calculating;
    Widget constraintButton(_Row step, bool pin) {
      final active = (pin ? pinned : excluded).containsKey(step['key']);
      final label = pin
          ? (active ? '取消固定' : '固定此步')
          : (active ? '取消排除' : '排除此步');
      return CupertinoButton(
        minimumSize: const Size(44, 44),
        padding: EdgeInsets.zero,
        onPressed: canEdit ? () => _constrain(step, pin) : null,
        child: Icon(
          pin
              ? (active ? CupertinoIcons.pin_fill : CupertinoIcons.pin)
              : CupertinoIcons.nosign,
          size: 18,
          semanticLabel: interfaceLabel(c, label),
          color: active ? _accent(c) : _sub(c),
        ),
      );
    }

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
                _OwnedUpgrades(
                  upgrades,
                  widget.account,
                  widget.after,
                  upgradePrices,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _group(c, [
          _tile(
            c,
            '起始舰船',
            leading: start?['image'] != null ? _image(c,start!['image'],side:48) : Icon(CupertinoIcons.circle, size: 16, color: _sub(c)),
            subtitle: start?['owned'] != true
                ? null
                : [
                    '现价 ${_usd(start!['price'])}',
                    if (start!['paid'] is int)
                      '已省 ${_usd((start!['price'] as int) - (start!['paid'] as int))}',
                  ].join('  '),
            trailing: _selection(c, start),
            tap: calculating || starts.isEmpty ? null : () => _pick(true),
          ),
          _tile(
            c,
            '目标舰船',
            leading: target?['image'] != null ? _image(c,target!['image'],side:48) : Icon(
              CupertinoIcons.location_fill,
              size: 16,
              color: _accent(c),
            ),
            trailing: _selection(c, target),
            tap: calculating || targets.isEmpty ? null : () => _pick(false),
          ),
        ]),
        _title('路线偏好'),
        IgnorePointer(
          ignoring: !canEdit,
          child: RefugeSegments(
            labels: const ['最低总成本','最少追加支出','优先在售'],
            value: objective,
            onChanged: (i) {
              if (!canEdit || objective == i) return;
              setState(() {
                objective = i;
                epoch++;
                selection = null;
                plan = null;
              });
            },
          ),
        ),
        if (objective != 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(12,7,12,0),
            child: RefugeText(objective == 1 ? '仅计算还需购买的 CCU' : '优先减少未开放购买的差价',
              style: TextStyle(color:_sub(c),fontSize:13)),
          ),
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
              refugeCatalogTool(
                c,
                '刷新商店并重算',
                RefugeGlyphs.refresh,
                refreshQuotes,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (pinned.isNotEmpty || excluded.isNotEmpty) ...[
            _group(c, [
              for (final group in [pinned, excluded])
                for (final entry in group.entries)
                  _tile(
                    c,
                    entry.value,
                    subtitle: group == pinned ? '已固定' : '已排除',
                    trailing: Icon(
                      CupertinoIcons.xmark_circle,
                      size: 19,
                      color: _accent(c),
                    ),
                    tap: canEdit
                        ? () => _constrain({'key': entry.key}, group == pinned)
                        : null,
                  ),
            ]),
            const SizedBox(height: 10),
          ],
          if (routes.isNotEmpty) ...[
            _group(c, [
              for (final (i, option) in routes.indexed)
                _tile(
                  c,
                  "${interfaceLabel(c, '方案')} ${i + 1}    ${interfaceLabel(c, '补入')} ${_usd(option['remaining'])}",
                  subtitle: _routeSummary(c, option),
                  selected: identical(option, route),
                  tap: canEdit
                      ? () => setState(() => selection = fingerprint(option))
                      : null,
                ),
            ]),
            const SizedBox(height: 10),
            _group(c, [
              Padding(padding:const EdgeInsets.symmetric(vertical:12,horizontal:14),child:Wrap(spacing:14,runSpacing:10,children:[
                for(final entry in [('机库已有','owned'),('升级链成本','chain'),('升级链节省','chainDiscount')])
                  Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
                    _muted(c,interfaceLabel(c,entry.$1)),
                    const SizedBox(height:4),
                    RefugeText(_usd(route[entry.$2]),style:const TextStyle(fontSize:16,fontWeight:FontWeight.w600))
                  ])
              ])),
              if ((route['credit'] ?? 0) > 0)
                _value(c, '可用信用点', _usd(route['credit'])),
              if ((route['cash'] ?? 0) > 0)
                _value(c, '仅现金', _usd(route['cash'])),
              if ((route['pending'] ?? 0) > 0)
                _value(c, '支付方式待核实', _usd(route['pending'])),
            ]),
            const SizedBox(height: 10),
          ],
          _group(c, [
            if (start != null)
              _tile(
                c,
                _s(start!['name']),
                leading: _image(c, start!['image'], side: 44),
                subtitle: start!['owned'] == true ? '机库已有' : '起始舰船',
                trailing: RefugeText(
                  _usd(start!['paid'] ?? start!['price']),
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
                          _usd(step['price']),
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
                    if (step['key'] != null)
                      Row(
                        children: [
                          Expanded(
                            child: (step['saving'] ?? 0) > 0
                                ? RefugeText(
                                    "${interfaceLabel(c, '本步节省')} ${_usd(step['saving'])}",
                                    style: TextStyle(
                                      color: _accent(c),
                                      fontSize: 14,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                          constraintButton(step, false),
                          constraintButton(step, true),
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
            _value(
              c,
              route['estimatedRemaining'] == true ? '预计补入金额' : '补入金额',
              _usd(route['remaining']),
            ),
            if (target?['price'] is int && route['total'] is int)
              _value(
                c,
                route['estimatedTotal'] == true ? '预计总优惠' : '累计优惠',
                _usd((target!['price'] as int) - (route['total'] as int)),
              ),
          ]),
        ],
      ],
    );
  }

  String _routeSummary(BuildContext c, _Row option) {
    final steps = _rows(option['steps']);
    final labels = {
      'HANGAR': '机库中',
      'BUYBACK': '回购',
      'STORE': '可购买',
      'MISSING': '未开放购买',
      'UNKNOWN': '库存待确认',
    };
    return [
      "${steps.length} ${interfaceLabel(c, '步')}    ${interfaceLabel(c, '总计')} ${_usd(option['chain'])}",
      [
        for (final e in labels.entries)
          if (steps.any((s) => s['origin'] == e.key))
            "${interfaceLabel(c, e.value)} ${steps.where((s) => s['origin'] == e.key).length}",
      ].join('    '),
    ].join('\n');
  }

  Widget _stepTotals(BuildContext c, _Row step) {
    final values = [
      ('MSRP', _routeAmount(step['msrp'])),
      (
        step['runningEstimate'] == true ? '预计累计可融价' : '累计可融价',
        _routeAmount(step['melt']),
      ),
      (
        '累计优惠',
        '${_routeAmount(step['savings'])}${_percentage(step['savings'], step['msrp'])}',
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
  const _OwnedUpgrades(this.groups, this.account, this.after, this.prices);
  final Map<int, _Row> prices;
  final List<_Row> groups;
  final String? account;
  final Future<void> Function() after;
  @override
  State<_OwnedUpgrades> createState() => _OwnedUpgradesState();
}

class _OwnedUpgradesState extends State<_OwnedUpgrades> {
  String query = '';
  int order = 0, filter = 0;
  static const filters = {0: '全部', 1: '有优惠', 2: '仅可应用', 3: '可赠送'};
  static const orders = {
    0: '起始价从低到高',
    1: '目标价从低到高',
    2: '节约从高到低',
    3: '可融价从高到低',
    4: '可融价从低到高',
  };

  _Row _priced(_Row row) {
    final extra = widget.prices[row['id']];
    // A delayed catalogue must not replace newer pledge data after a refresh.
    if (extra == null ||
        extra['price'] != row['price'] ||
        (row['fromPrice'] != null && row['toPrice'] != null)) {
      return row;
    }
    return {...row, ...extra};
  }

  bool _include(_Row row, CatalogQuery q) {
    if (filter == 1 && _price(row['savings']) <= 0 ||
        filter == 2 && row['canApply'] != true ||
        filter == 3 && row['gift'] != true) {
      return false;
    }
    return q.matches([
      '#${row['id']}',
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
        row[key],
    ]);
  }

  int _compare(_Row a, _Row b) {
    final field = switch (order) {
      0 => 'fromPrice',
      1 => 'toPrice',
      2 => 'savings',
      _ => 'price',
    };
    double? amount(_Row row) =>
        row[field] == null || row[field] == '—' ? null : _price(row[field]);
    final x = amount(a), y = amount(b);
    if (x == null && y != null) return 1;
    if (y == null && x != null) return -1;
    final result = (x ?? 0).compareTo(y ?? 0);
    if (result != 0) return order == 2 || order == 3 ? -result : result;
    return (a['id'] as int).compareTo(b['id'] as int);
  }

  Future<void> _chooseControl(bool sorting) async {
    final value = await _choose(
      context,
      sorting ? '排序' : '筛选',
      sorting ? orders : filters,
      sorting ? order : filter,
    );
    if (!mounted || value == null) return;
    setState(() {
      if (sorting) {
        order = value;
      } else {
        filter = value;
      }
    });
  }

  @override
  Widget build(BuildContext c) {
    final q = CatalogQuery(query);
    final rows = <(_Row, List<_Row>)>[];
    for (final group in widget.groups) {
      final members = _rows(group['members']).map(_priced).toList();
      for (final row in members) {
        if (_include(row, q)) rows.add((row, members));
      }
    }
    rows.sort((a, b) => _compare(a.$1, b.$1));
    final theme = prism.Theme.of(c);
    final dark = theme.brightness == Brightness.dark;
    return _screen(
      c,
      '机库 CCU',
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: CupertinoSearchTextField(
              placeholder: interfaceLabel(c, '搜索 CCU'),
              onChanged: (v) => setState(() => query = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.start,
              spacing: 6,
              children: [
                _muted(c, '${rows.length} 件'),
                Wrap(
                  spacing: 8,
                  children: [
                    refugeCatalogTool(
                      c,
                      filter == 0 ? '筛选' : filters[filter]!,
                      RefugeGlyphs.filter,
                      () => _chooseControl(false),
                    ),
                    refugeCatalogTool(
                      c,
                      '排序',
                      RefugeGlyphs.sort,
                      () => _chooseControl(true),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? const Center(child: RefugeText('没有匹配的 CCU'))
                : ListView.separated(
                    key: ValueKey((query, filter, order)),
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (c, i) {
                      final (row, members) = rows[i];
                      return _OwnedUpgradeCard(
                        row: row,
                        onTap: () => _showHangarSheet(
                          c,
                          _Detail(
                            r: row,
                            members: members,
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
      background: dark
          ? theme.colorScheme.surface
          : theme.scaffoldBackgroundColor,
    );
  }
}

class _OwnedUpgradeCard extends StatelessWidget {
  const _OwnedUpgradeCard({required this.row, required this.onTap});
  final _Row row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) {
    final theme = prism.Theme.of(c);
    final saving = _price(row['savings']);
    final green = theme.brightness == Brightness.dark
        ? CupertinoColors.systemGreen.darkColor
        : const Color(0xff147a39);
    Widget endpoint(bool destination) => Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(
          destination ? CupertinoIcons.arrow_down : CupertinoIcons.circle,
          color: destination ? _accent(c) : _sub(c),
          size: 15,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: RefugeText(
            _s(row[destination ? 'to' : 'from']),
            style: TextStyle(
              fontSize: destination ? 17 : 15,
              height: 1.3,
              fontWeight: destination ? FontWeight.w600 : FontWeight.w500,
              color: destination ? _text(c) : _sub(c),
            ),
          ),
        ),
        const SizedBox(width: 10),
        RefugeText(
          _s(row[destination ? 'toPrice' : 'fromPrice']),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: destination ? _text(c) : _sub(c),
          ),
        ),
      ],
    );
    return CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: onTap,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: theme.brightness == Brightness.dark
              ? theme.colorScheme.surfaceContainerHigh
              : theme.colorScheme.surfaceContainer,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              endpoint(false),
              const SizedBox(height: 6),
              endpoint(true),
              const SizedBox(height: 10),
              _line(c, inset: 0),
              const SizedBox(height: 9),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 5,
                children: [
                  _muted(c, '#${row['id']}'),
                  Wrap(
                    spacing: 14,
                    runSpacing: 4,
                    children: [
                      for (final (label, amount, color) in [
                        ('可融', row['price'], _text(c)),
                        ('节约', row['savings'], saving > 0 ? green : _sub(c)),
                      ])
                        RefugeText(
                          "${interfaceLabel(c, label)} ${_s(amount)}",
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: color,
                            fontSize: 14,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _routeAmount(dynamic cents) =>
    _usd(cents).replaceFirst(RegExp(r'\.00$'), '');
