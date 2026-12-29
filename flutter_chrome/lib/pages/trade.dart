part of 'secondary_pages.dart';

class _TradePage extends StatefulWidget {
  const _TradePage({
    this.capacity = 32,
    this.maxBox = 32,
    this.ship = '',
    this.cargo,
    this.from,
    this.to,
    this.station,
  });
  final int capacity, maxBox;
  final RecordMap? cargo, from, to;
  final String ship;
  final RecordMap? station;
  @override
  State<_TradePage> createState() => _TradeState();
}

class _TradeState extends _FieldState<_TradePage> {
  late int tab = widget.station == null ? 0 : 2;
  bool get listing => tab == 1;
  bool get shops => tab == 2;
  String shopSystem = '', shopCategory = '', shopSort = '';
  bool rentals = false;
  Map? selectedSupplies;
  Map get supplies => selectedSupplies ?? info['counts'] as Map? ?? const {};
  bool savingSupply = false;

  Future<void> changeSupply([String? id]) async {
    if (!mounted || savingSupply) return;
    final chosen = supplies.containsKey(id);
    setState(() => savingSupply = true);
    try {
      final value = await appMap('market.supply', {
        'summary': true,
        if (id != null) ...{
          'action': 'set',
          'id': id,
          'quantity': chosen ? 0 : 1,
        },
      });
      if (mounted) setState(() => selectedSupplies = value['counts'] as Map?);
    } catch (e) {
      if (mounted) await notice(context, '采购清单', errorText(e));
    } finally {
      if (mounted) setState(() => savingSupply = false);
    }
  }

  Future<void> openSupplies() async {
    if (savingSupply) return;
    await openPage(context, const _SupplyPage());
    await changeSupply();
  }

  late RecordMap? station = widget.station;
  String selectedGroup = '全部类别';
  late int capacity = widget.capacity, maxBox = widget.maxBox;
  late String ship = widget.ship;
  int? budget;
  late RecordMap? cargo = widget.cargo, from = widget.from, to = widget.to;
  late bool legal = cargo?['restricted'] != true;
  bool local = false;
  String sort = 'profit';
  int days = 0;
  static const sorts = {
    'profit': '总毛利',
    'unit': '每 SCU 毛利',
    'return': '回报率',
    'time': '最新报价',
  };
  static const freshness = {'0': '不限时间', '1': '一天内', '3': '三天内', '7': '七天内'};

  @override
  String get endpoint => shops
      ? 'market.retail'
      : listing
      ? 'market.goods'
      : 'market.routes';
  @override
  bool get purchases => shops;
  @override
  bool get quotes => true;
  @override
  RecordMap get parameters => shops
      ? {
          'category': shopCategory,
          'system': shopSystem,
          'rent': rentals,
          'sort': shopSort,
          'station': station?['id'],
        }
      : listing
      ? {}
      : {
          'capacity': capacity,
          'maxBox': maxBox,
          'budget': budget,
          'from': from?['id'],
          'to': to?['id'],
          'legal': legal,
          'local': local,
          'sort': sort,
          'cargo': cargo?['id'],
          'days': days,
        };

  Future<void> choose(String type) async {
    try {
      final data = await appMap('market.options', {
        'type': type,
        'chinese': chinese,
      });
      if (!mounted) return;
      final options = records(data['rows']);
      final target = switch (type) {
        'ship' => '选择载具',
        'goods' => '选择货物',
        'from' => '选择起点',
        _ => '选择终点',
      };
      final current = switch (type) {
        'from' => from,
        'to' => to,
        'goods' => cargo,
        _ => null,
      };
      final result = await chooseItem(context, target, [
        if (type != 'ship') {'id': '', 'name': _label(context, '不限')},
        ...options,
      ], current == null ? null : field(current, 'id'));
      if (result == null || !mounted) return;
      final value = options.where((o) => field(o, 'id') == result).firstOrNull;
      switch (type) {
        case 'ship':
          if (value == null) return;
          ship = field(value, 'name');
          capacity = value['capacity'] as int;
          maxBox = (value['maxBox'] as int?) ?? 32;
        case 'from':
          from = value;
        case 'to':
          to = value;
        case 'goods':
          cargo = value;
          if (cargo?['restricted'] == true) legal = false;
      }
      select();
    } catch (e) {
      if (mounted) await notice(context, '读取失败', errorText(e));
    }
  }

  Future<void> editHold() async {
    final value = await refugeOptionsSheet<RecordMap>(
      context,
      (c) => _FreightBudget(capacity: capacity, budget: budget, maxBox: maxBox),
      height: .68,
    );
    if (!mounted || value == null) return;
    if (capacity != value['capacity'] || maxBox != value['maxBox']) ship = '';
    capacity = value['capacity'];
    maxBox = value['maxBox'];
    budget = value['budget'];
    select();
  }

  Widget control(BuildContext c) {
    final cs = prism.Theme.of(c).colorScheme;
    Widget port(bool origin) {
      final chosen = origin ? from : to;
      return Expanded(
        child: CupertinoButton(
          onPressed: () => choose(origin ? 'from' : 'to'),
          padding: EdgeInsets.zero,
          alignment: AlignmentDirectional.centerStart,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RefugeText(origin ? '起点' : '终点', style: _small(c)),
              const SizedBox(height: 4),
              Row(
                children: [
                  Flexible(
                    child: RefugeText(
                      chosen == null ? '不限' : field(chosen, 'name'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _value(c, size: 15, color: cs.primary),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    CupertinoIcons.chevron_down,
                    size: 12,
                    color: cs.primary,
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return _block(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: CupertinoButton(
                  alignment: Alignment.centerLeft,
                  padding: EdgeInsets.zero,
                  onPressed: editHold,
                  child: Row(
                    children: [
                      Expanded(
                        child: _Stat(
                          '货舱',
                          '${_count(capacity)} SCU',
                          color: cs.primary,
                          size: 19,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _Stat(
                          '本金',
                          budget == null ? _label(c, '不限') : _count(budget!),
                          color: cs.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _FilterButton(
                ship.isEmpty ? '选船' : ship,
                () => choose('ship'),
                icon: CupertinoIcons.cube,
                active: ship.isNotEmpty,
                maxWidth: MediaQuery.sizeOf(c).width * .29,
              ),
            ],
          ),
          Container(
            height: 1 / MediaQuery.devicePixelRatioOf(c),
            margin: const EdgeInsets.symmetric(vertical: 11),
            color: cs.outlineVariant,
          ),
          Row(
            children: [
              port(true),
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () {
                  final origin = from;
                  from = to;
                  to = origin;
                  select();
                },
                child: Icon(
                  CupertinoIcons.arrow_swap,
                  semanticLabel: _label(c, '交换起终点'),
                  size: 20,
                  color: cs.primary,
                ),
              ),
              const SizedBox(width: 10),
              port(false),
            ],
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
    );
  }

  Future<void> selectSort() async {
    final next = await _pick(context, '排序', sorts, sort);
    if (mounted && next != null && next != sort) {
      sort = next;
      select();
    }
  }

  void widen() {
    RecordMap? group(RecordMap? mark) {
      if (mark == null || field(mark, 'system').isEmpty) return mark;
      final system = field(mark, 'system');
      return {'name': system, 'id': 'system/$system'};
    }

    from = group(from);
    to = group(to);
    select();
  }

  void resetAll() {
    from = null;
    to = null;
    legal = true;
    local = false;
    days = 0;
    cargo = null;
    select();
  }

  Widget route(BuildContext c, RecordMap r) {
    final origin = r['from'] as RecordMap;
    final end = r['to'] as RecordMap;
    final cs = prism.Theme.of(c).colorScheme;
    final metric = switch (sort) {
      'unit' => '+${_auec(r["margin"])} / SCU',
      'return' => '+${_count(r["return"], 1)}%',
      'time' => _timeOf(r['date']),
      _ => '+${_auec(r["profit"])}',
    };
    Widget stop(RecordMap step, bool source) => Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(
          source ? CupertinoIcons.circle : CupertinoIcons.location_solid,
          size: 14,
          color: source ? cs.primary : cs.onSurfaceVariant,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            field(step, 'name'),
            style: _value(c, size: 15),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          _auec(step['price']),
          style: _value(c, size: 14, color: cs.onSurfaceVariant),
        ),
      ],
    );
    return _block(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  field(r, 'name'),
                  style: _value(c, size: 17),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                metric,
                style: _value(
                  c,
                  size: sort == 'time' ? 14 : 17,
                  color: sort == 'time' ? cs.onSurfaceVariant : _gain(c),
                ),
              ),
              const SizedBox(width: 5),
              Icon(
                CupertinoIcons.chevron_forward,
                size: 13,
                color: cs.onSurfaceVariant,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            runSpacing: 5,
            spacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Tag('${r["quantity"]} SCU'),
              if (r['restricted'] == true) _Tag('违禁品', color: _risk(c)),
              Text(
                origin['system'] == end['system']
                    ? field(origin, 'system')
                    : '${origin["system"]} → ${end["system"]}',
                style: _small(c),
              ),
              if (sort != 'time') _ReportDate(r['date'] as int),
            ],
          ),
          const SizedBox(height: 13),
          stop(origin, true),
          const SizedBox(height: 7),
          stop(end, false),
        ],
      ),
      tap: () async {
        final flipped = await openPage<bool>(c, _TripDetail(r));
        if (!mounted || flipped != true) return;
        from = end;
        to = origin;
        cargo = null;
        select();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return SecondaryPage(
      title: '贸易行情',
      back: true,
      actions: [
        if (shops)
          PageAction(
            label: '采购清单',
            icon: 'cart',
            badge: supplies.length,
            onPressed: savingSupply ? null : openSupplies,
          ),
      ],
      controller: scroll,
      searchLabel: shops ? '物品、载具或商店' : '货物或交易点',
      onQuery: search,
      refresh: recheck,
      onHour: () => recheck(force: false),
      menu: [
        if (tab == 0) ...[
          PageMenuItem(
            label: '同星系',
            checked: local,
            onPressed: () {
              local = !local;
              select();
            },
          ),
          PageMenuItem(
            label: '排除违禁品',
            checked: legal,
            onPressed: () {
              legal = !legal;
              if (legal && cargo?['restricted'] == true) cargo = null;
              select();
            },
          ),
          PageMenuItem(
            label: '报价时间',
            children: [
              for (final row in freshness.entries)
                PageMenuItem(
                  label: row.value,
                  checked: days.toString() == row.key,
                  onPressed: () {
                    days = int.parse(row.key);
                    select();
                  },
                ),
            ],
          ),
          PageMenuItem(label: '清除筛选', onPressed: resetAll),
        ],
        PageMenuItem(
          label: '刷新',
          icon: 'refresh',
          onPressed: checking ? null : recheck,
        ),
        PageMenuItem(
          label: '报价说明',
          onPressed: () => notice(
            context,
            '报价说明',
            _label(
              context,
              '报价来自玩家上报，时间按本机时区显示。路线按两端较早的报价标时。毛利只计买卖差价，按本金、库存、可收量和整箱规格取量。',
            ),
          ),
        ),
      ],
      slivers: [
        inset(
          RefugeSegments(
            labels: const ['跑商路线', '货物价格', '购租'],
            value: tab,
            onChanged: (i) {
              tab = i;
              refreshError = null;
              unawaited(
                select().then((_) {
                  if (mounted && tab == i) unawaited(recheck(force: false));
                }),
              );
            },
          ),
          top: 3,
        ),
        if (tab == 0) ...[
          inset(control(context), top: 12),
          inset(
            Wrap(
              spacing: 7,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _FilterButton(
                  cargo == null ? '全部货物' : field(cargo!, 'name'),
                  () => choose('goods'),
                  active: cargo != null,
                  maxWidth: 147,
                ),
                _FilterButton(
                  sorts[sort]!,
                  selectSort,
                  icon: CupertinoIcons.arrow_up_arrow_down,
                ),
                _FilterButton(
                  local ? '同星系' : '全星系',
                  () {
                    local = !local;
                    select();
                  },
                  active: local,
                  icon: local
                      ? CupertinoIcons.check_mark
                      : CupertinoIcons.globe,
                ),
                if (!legal)
                  _FilterButton(
                    '含违禁品',
                    () {
                      legal = true;
                      if (cargo?['restricted'] == true) cargo = null;
                      select();
                    },
                    active: true,
                    icon: CupertinoIcons.xmark,
                  ),
                if (days != 0)
                  _FilterButton(
                    freshness['$days']!,
                    () {
                      days = 0;
                      select();
                    },
                    active: true,
                    icon: CupertinoIcons.xmark,
                  ),
              ],
            ),
            top: 4,
          ),
        ],
        if (shops) ...retailFilters(context),
        inset(
          Row(
            children: [
              Expanded(
                child: RefugeText(
                  shops
                      ? '${_label(context, "购租")}  ${feed.total}'
                      : listing
                      ? '交易点报价'
                      : '${_label(context, "可选路线")}  ${feed.total}',
                  style: _small(context),
                ),
              ),
              if (checking)
                const Padding(
                  padding: EdgeInsets.only(right: 7),
                  child: CupertinoActivityIndicator(radius: 7),
                ),
              Text(shops ? 'aUEC' : 'aUEC / SCU', style: _small(context)),
            ],
          ),
          top: listing ? 18 : 0,
          bottom: 9,
          horizontal: 23,
        ),
        if (tab == 0 &&
            !feed.busy &&
            feed.error == null &&
            rows.isEmpty &&
            (from != null ||
                to != null ||
                local ||
                days > 0 ||
                cargo != null)) ...[
          inset(const _FieldMessage('没有符合当前条件的盈利路线'), top: 0),
          inset(
            Wrap(
              spacing: 9,
              children: [
                if ([
                  from,
                  to,
                ].any((o) => o != null && field(o, 'system').isNotEmpty))
                  _FilterButton(
                    '按星系查找',
                    widen,
                    active: true,
                    icon: CupertinoIcons.globe,
                  ),
                _FilterButton('清除筛选', resetAll, icon: CupertinoIcons.xmark),
              ],
            ),
            top: 0,
          ),
          if (refreshError != null)
            inset(RequestStatus(error: refreshError, onRetry: recheck)),
        ] else
          ...result(
            shops
                ? retailRow
                : listing
                ? _commodityRow
                : route,
            cards: tab == 0,
          ),
      ],
    );
  }
}

Widget _commodityRow(BuildContext c, RecordMap row) {
  Widget metric(String k, String label, Color? shade) => _Stat(
    label,
    _auec(row[k]),
    size: 15,
    color: shade,
    align: CrossAxisAlignment.end,
  );
  return CupertinoButton(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    onPressed: () => openPage(c, _CargoPage(row)),
    child: Row(
      children: [
        Expanded(
          flex: 4,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                field(row, 'name'),
                style: _value(c),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              if (row['restricted'] == true)
                _Tag('违禁品', color: _risk(c))
              else
                Text(field(row, 'code'), style: _small(c)),
              if (field(row, 'matchedPorts').isNotEmpty)
                Text(
                  field(row, 'matchedPorts'),
                  style: _small(
                    c,
                  ).copyWith(color: prism.Theme.of(c).colorScheme.primary),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(flex: 3, child: metric('buy', '最低买价', null)),
        const SizedBox(width: 8),
        Expanded(
          flex: 3,
          child: metric('sell', '最高卖价', row['sell'] == null ? null : _gain(c)),
        ),
      ],
    ),
  );
}

class _TripDetail extends StatelessWidget {
  const _TripDetail(this.row);
  final RecordMap row;
  @override
  Widget build(BuildContext context) {
    final r = row, from = r['from'] as RecordMap, to = r['to'] as RecordMap;
    final cs = prism.Theme.of(context).colorScheme;
    Widget stop(RecordMap p, bool origin) => _block(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Tag(
                origin ? '买入' : '卖出',
                color: origin ? cs.primary : _gain(context),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(field(p, 'name'), style: _value(context, size: 17)),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(field(p, 'subtitle'), style: _small(context)),
          const SizedBox(height: 16),
          _stats([
            _Stat('单价', _auec(p['price'])),
            _Stat(origin ? '库存' : '可收量', '${_count(p['quantity'])} SCU'),
            _Stat('报价时间', _timeOf(p['date']), size: 14),
          ]),
          if (p['box'] != null ||
              p['automatic'] == true ||
              p['elevator'] == true) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 7,
              runSpacing: 4,
              children: [
                if (p['automatic'] == true) const _Tag('自动装卸'),
                if (p['elevator'] == true || p['box'] != null)
                  _Tag(
                    [
                      _label(context, '货梯'),
                      if (p['box'] != null) '${p['box']} SCU',
                    ].join('  '),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
    return SecondaryPage(
      title: '路线详情',
      back: true,
      slivers: [
        inset(
          _block(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        field(r, 'name'),
                        style: _value(context, size: 22),
                      ),
                    ),
                    if (r['restricted'] == true)
                      _Tag('违禁品', color: _risk(context)),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  runSpacing: 8,
                  spacing: 8,
                  children: [
                    for (final pack in records(r['boxes']))
                      _Tag('${pack['size']} SCU × ${pack['count']}'),
                  ],
                ),
                const SizedBox(height: 17),
                _stats([
                  _Stat(
                    '预估毛利',
                    '+${_auec(r["profit"])}',
                    size: 23,
                    color: _gain(context),
                  ),
                  _Stat('回报率', '+${_count(r["return"], 1)}%', size: 21),
                ]),
                const SizedBox(height: 17),
                _stats([
                  _Stat('买入总额', _auec(r['outlay'], withUnit: true)),
                  _Stat(
                    '卖出总额',
                    _auec(r['outlay'] + r['profit'], withUnit: true),
                  ),
                ]),
              ],
            ),
          ),
        ),
        inset(stop(from, true), top: 12),
        inset(stop(to, false)),
        inset(
          DataGroup(
            children: [
              DataRowItem(
                '查看货物价格',
                leading: Icon(CupertinoIcons.chart_bar, color: cs.primary),
                onTap: () => openPage(context, _CargoPage(r)),
              ),
              DataRowItem(
                '查找返程货物',
                leading: Icon(CupertinoIcons.arrow_swap, color: cs.primary),
                onTap: () => Navigator.pop(context, true),
              ),
              DataRowItem(
                '复制路线',
                leading: Icon(CupertinoIcons.doc_on_doc, color: cs.primary),
                onTap: () async {
                  await Clipboard.setData(
                    ClipboardData(
                      text: [
                        '${r["name"]}   ${r["quantity"]} SCU',
                        for (final p in [from, to])
                          '${p["name"]}  ${p["subtitle"]}   ${_auec(p["price"])} aUEC / SCU',
                        '${_label(context, "预估毛利")} +${_auec(r["profit"], withUnit: true)}  ${_timeOf(r["date"])}',
                      ].join('\n'),
                    ),
                  );
                  if (context.mounted)
                    await notice(context, '已复制', _label(context, '路线已复制到剪贴板'));
                },
              ),
            ],
          ),
          top: 14,
        ),
      ],
    );
  }
}

class _FreightBudget extends StatefulWidget {
  const _FreightBudget({
    required this.capacity,
    required this.maxBox,
    required this.budget,
  });
  final int capacity, maxBox;
  final int? budget;
  @override
  State<_FreightBudget> createState() => _FreightBudgetState();
}

class _FreightBudgetState extends State<_FreightBudget> {
  late final space = TextEditingController(text: '${widget.capacity}');
  late final cash = TextEditingController(
    text: widget.budget?.toString() ?? '',
  );
  late int size = widget.maxBox;
  String? error;
  void submit() {
    final room = int.tryParse(space.text);
    final capital = int.tryParse(cash.text);
    if (room == null || room < 1 || room > 100000) {
      setState(() => error = '货舱容量须为 1 至 100,000 SCU');
      return;
    }
    if (cash.text.isNotEmpty && (capital == null || capital <= 0)) {
      setState(() => error = '请输入本金，留空则不限');
      return;
    }
    Navigator.pop(context, {
      'capacity': room,
      'maxBox': size,
      'budget': capital,
    });
  }

  @override
  void dispose() {
    space.dispose();
    cash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    Widget input(String name, TextEditingController ctrl, bool cargo) =>
        Padding(
          padding: const EdgeInsets.only(top: 9, bottom: 14),
          child: CupertinoTextField(
            controller: ctrl,
            placeholder: _label(context, cargo ? '货舱容量' : '不限'),
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(cargo ? 6 : 12),
            ],
            textInputAction: cargo
                ? TextInputAction.next
                : TextInputAction.done,
            onSubmitted: cargo ? null : (_) => submit(),
            clearButtonMode: OverlayVisibilityMode.editing,
            style: _value(context, size: 17),
            padding: const EdgeInsets.all(14),
            cursorColor: cs.primary,
            suffix: Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Text(name, style: _small(context)),
            ),
            onTap: () {
              ctrl.selection = TextSelection(
                baseOffset: 0,
                extentOffset: ctrl.text.length,
              );
            },
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(13),
            ),
          ),
        );
    return RefugeSheetPanel(
      title: '货舱与本金',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 22),
        children: [
          const RefugeText('货舱容量'),
          input('SCU', space, true),
          const RefugeText('本金'),
          input('aUEC', cash, false),
          const RefugeText('最大货箱'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            children: [
              for (final value in [1, 2, 4, 8, 16, 24, 32])
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: () => setState(() => size = value),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: value == size ? cs.primary : cs.surface,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SizedBox(
                      width: 44,
                      height: 38,
                      child: Center(
                        child: Text(
                          '$value',
                          style: _value(
                            context,
                            size: 15,
                            color: value == size ? cs.onPrimary : cs.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: RefugeText(
                error!,
                style: TextStyle(color: _risk(context)),
              ),
            ),
          const SizedBox(height: 18),
          CupertinoButton.filled(
            onPressed: submit,
            child: const RefugeText('应用'),
          ),
        ],
      ),
    );
  }
}

class _CargoPage extends StatefulWidget {
  const _CargoPage(this.item);
  final RecordMap item;
  @override
  State<_CargoPage> createState() => _CargoState();
}

class _CargoState extends _FieldState<_CargoPage>
    with _SavedReference<_CargoPage> {
  bool? buy;
  bool available = false;
  @override
  String get libraryKind => 'commodities';
  @override
  String get endpoint => 'market.cargo';
  @override
  bool get quotes => true;
  @override
  RecordMap get parameters => {'id': widget.item['id']};
  @override
  void initState() {
    super.initState();
    query = field(widget.item, 'portQuery');
    unawaited(register(field(widget.item, 'id')));
  }

  @override
  Widget build(BuildContext context) {
    final c = context;
    final name = field(info, 'name', field(widget.item, 'name'));
    final buys = records(info['buy']), sales = records(info['sell']);
    final buying = buy ?? (buys.isNotEmpty || sales.isEmpty);
    final entries = (buying ? buys : sales)
        .where((r) => !available || r['quantity'] > 0)
        .toList();
    final ore = field(info, 'ore');
    final use = info['recipes'] as int? ?? 0;
    return SecondaryPage(
      title: name,
      controller: scroll,
      back: true,
      searchLabel: '筛选交易点',
      initialQuery: field(widget.item, 'portQuery'),
      onQuery: search,
      refresh: recheck,
      onHour: () => recheck(force: false),
      actions: saveActions,
      slivers: [
        if (feed.busy && info.isEmpty || feed.error != null)
          inset(
            RequestStatus(
              empty: true,
              busy: feed.busy,
              error: feed.error,
              onRetry: feed.relabel,
            ),
          ),
        if (info.isNotEmpty) ...[
          inset(
            _block(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 7,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (field(info, 'code').isNotEmpty)
                        _Tag(field(info, 'code')),
                      if (info['restricted'] == true)
                        _Tag('违禁品', color: _risk(c)),
                      if (name != field(info, 'originalName'))
                        Text(field(info, 'originalName'), style: _small(c)),
                    ],
                  ),
                  const SizedBox(height: 15),
                  _stats([
                    _Stat('最低买价', _auec(buys.firstOrNull?['price']), size: 21),
                    _Stat(
                      '最高卖价',
                      _auec(sales.firstOrNull?['price']),
                      size: 21,
                      color: sales.isEmpty ? null : _gain(c),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  Text('aUEC / SCU', style: _small(c)),
                ],
              ),
            ),
          ),
          if (query.isEmpty)
            inset(
              DataGroup(
                children: [
                  if (buys.isNotEmpty && sales.isNotEmpty)
                    DataRowItem(
                      '查找跑商路线',
                      onTap: () => openPage(c, _TradePage(cargo: info)),
                    ),
                  if (ore.isNotEmpty)
                    DataRowItem(
                      '采矿与精炼',
                      onTap: () =>
                          openPage(c, _OrePage({'id': ore, 'name': name})),
                    ),
                  if (use > 0)
                    DataRowItem(
                      '使用此材料的蓝图',
                      value: '$use',
                      onTap: () => openPage(
                        c,
                        _UsesPage(field(info, 'originalName'), name),
                      ),
                    ),
                ],
              ),
            ),
          inset(
            RefugeSegments(
              labels: const ['买入', '卖出'],
              value: buying ? 0 : 1,
              onChanged: (i) => setState(() => buy = i == 0),
            ),
            top: 13,
          ),
          inset(
            Row(
              children: [
                Expanded(
                  child: RefugeText(
                    buying ? '按买价从低到高' : '按卖价从高到低',
                    style: _small(c),
                  ),
                ),
                _FilterButton(
                  buying ? '有库存' : '可收货',
                  () => setState(() => available = !available),
                  active: available,
                  icon: available
                      ? CupertinoIcons.checkmark_circle_fill
                      : CupertinoIcons.circle,
                ),
              ],
            ),
            top: 2,
          ),
          if (refreshError != null)
            inset(RequestStatus(error: refreshError, onRetry: recheck)),
          if (entries.isEmpty) inset(const RequestStatus(empty: true)),
          _groupSliver(
            entries,
            (c, p) => _PriceRow(
              p,
              buying: buying,
              onTap: () => refugeOptionsSheet<void>(
                c,
                (sheet) => RefugeSheetPanel(
                  title: field(p, 'name'),
                  body: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    children: [
                      Text(field(p, 'subtitle'), style: _small(c)),
                      const SizedBox(height: 14),
                      _stats([
                        _Stat('单价', _auec(p['price'], withUnit: true)),
                        _Stat(
                          buying ? '库存' : '可收量',
                          '${_count(p["quantity"])} SCU',
                        ),
                      ]),
                      const SizedBox(height: 14),
                      if ((p['sizes'] as List).isNotEmpty) ...[
                        const RefugeText('货箱规格'),
                        const SizedBox(height: 7),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final s in p['sizes']) _Tag('$s SCU'),
                          ],
                        ),
                      ],
                      const SizedBox(height: 16),
                      _Stat('报价时间', _timeOf(p['date']), size: 15),
                      if (p['quantity'] > 0) ...[
                        const SizedBox(height: 18),
                        CupertinoButton.filled(
                          onPressed: () {
                            Navigator.pop(sheet);
                            openPage(
                              c,
                              _TradePage(
                                cargo: info,
                                from: buying ? p : null,
                                to: buying ? null : p,
                              ),
                            );
                          },
                          child: RefugeText(buying ? '从这里出发' : '运到这里'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _PriceRow extends StatelessWidget {
  const _PriceRow(this.data, {this.buying, this.onTap});
  final RecordMap data;
  final bool? buying;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final order = buying != null;
    final price = _auec(data['price']);
    final amount = (data['quantity'] as int?) ?? 0;
    final subtitle = field(data, 'subtitle');
    final child = Padding(
      padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(field(data, 'name'), style: _value(context, size: 15)),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(subtitle, style: _small(context)),
                ],
                if (order) ...[
                  const SizedBox(height: 4),
                  Text(_timeOf(data['date']), style: _small(context)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .40,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(price, style: _value(context, size: 16)),
                ),
                const SizedBox(height: 5),
                if (order)
                  RefugeText(
                    amount > 0
                        ? '${_count(amount)} SCU'
                        : data['known'] == false
                        ? '数量未知'
                        : buying == true
                        ? '暂无库存'
                        : '暂无收量',
                    style: _small(context).copyWith(
                      color: amount > 0 ? cs.onSurfaceVariant : _risk(context),
                    ),
                  )
                else
                  Text(_timeOf(data['date']), style: _small(context)),
              ],
            ),
          ),
        ],
      ),
    );
    return onTap == null
        ? child
        : CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: onTap,
            child: child,
          );
  }
}

class _VehicleTools extends StatelessWidget {
  const _VehicleTools(this.item);
  final RecordMap item;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final capacity = item['cargoCapacity'] as int? ?? 0;
    Widget action(Widget icon, String label, Widget target) => Expanded(
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        onPressed: () => openPage(context, target),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            icon,
            const SizedBox(width: 8),
            Flexible(
              child: RefugeText(
                label,
                style: _value(context, size: 15, color: cs.primary),
              ),
            ),
          ],
        ),
      ),
    );
    return _block(
      Row(
        children: [
          action(
            GlyphIcon(RefugeGlyphs.loadout, color: cs.primary, size: 20),
            '改船',
            LoadoutPage(
              initialShip: field(item, 'className', field(item, 'id')),
            ),
          ),
          if (capacity > 0) ...[
            Container(
              width: 1 / MediaQuery.devicePixelRatioOf(context),
              height: 24,
              color: cs.outlineVariant,
            ),
            action(
              Icon(
                CupertinoIcons.chart_bar_alt_fill,
                color: cs.primary,
                size: 19,
              ),
              '跑商路线',
              _TradePage(
                capacity: capacity,
                maxBox: item['maxBox'] as int? ?? 32,
                ship: field(item, 'title', field(item, 'name')),
              ),
            ),
          ],
        ],
      ),
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 5),
    );
  }
}

class _Retail extends StatefulWidget {
  const _Retail(
    this.data, {
    required this.vehicle,
    required this.chinese,
    this.initialRent,
    this.initialSystem = '',
    this.stationId = '',
  });
  final String initialSystem, stationId;
  final bool? initialRent;
  final RecordMap data;
  final bool vehicle, chinese;
  @override
  State<_Retail> createState() => _RetailState();
}

class _RetailState extends State<_Retail> {
  late List<RecordMap> current = records(widget.data['gameOffers']);
  bool fetching = false;
  late bool? rent = widget.initialRent;
  late String system = widget.initialSystem;
  String? failure;
  @override
  void initState() {
    super.initState();
    if (widget.vehicle) unawaited(load(false));
  }

  @override
  void didUpdateWidget(_Retail old) {
    super.didUpdateWidget(old);
    if (widget.chinese != old.chinese ||
        old.data['id'] != widget.data['id'] ||
        old.data['gameOffers'] != widget.data['gameOffers']) {
      ++_generation;
      fetching = false;
      failure = null;
      current = records(widget.data['gameOffers']);
      if (widget.vehicle &&
          (widget.chinese != old.chinese ||
              old.data['id'] != widget.data['id']))
        unawaited(load(false));
    }
  }

  int _generation = 0;
  Future<void> load(bool force) async {
    if (fetching) return;
    final request = ++_generation;
    setState(() {
      failure = null;
      fetching = true;
    });
    try {
      final value = await appMap('market.offers', {
        'id': widget.data['id'],
        'chinese': widget.chinese,
        'refresh': true,
        'force': force,
      });
      if (mounted && request == _generation) {
        current = records(value['rows']);
        if (force) _pricesChecked(context);
      }
    } catch (e) {
      if (mounted && request == _generation && (force || current.isEmpty))
        failure = errorText(e);
    } finally {
      if (mounted && request == _generation) setState(() => fetching = false);
    }
  }

  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final shown = widget.stationId.isEmpty
        ? current
        : current.where((q) => q['id'] == widget.stationId).toList();
    final buy = shown.where((v) => v['type'] != 'rent').toList();
    final rentals = shown.where((v) => v['type'] == 'rent').toList();
    final renting = rentals.isNotEmpty && (buy.isEmpty || rent == true);
    final offers = renting ? rentals : buy;
    final systems = offers
        .map((r) => field(r, 'system'))
        .where((s) => s.isNotEmpty)
        .toSet();
    final active = systems.contains(system) ? system : '';
    final choices = _systemChoices(systems);
    final places = active.isEmpty
        ? offers
        : offers.where((r) => r['system'] == active).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (buy.isNotEmpty && rentals.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: RefugeSegments(
              labels: const ['购买', '租赁'],
              value: renting ? 1 : 0,
              onChanged: (n) => setState(() {
                rent = n == 1;
                system = '';
                expanded = false;
              }),
            ),
          ),
        Row(
          children: [
            Expanded(child: SectionLabel(renting ? '租赁地点' : '购买地点')),
            if (!renting &&
                buy.isNotEmpty &&
                field(widget.data, 'id').isNotEmpty)
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () => openPage(
                  context,
                  _SupplyPage(include: field(widget.data, 'id')),
                ),
                child: Icon(
                  CupertinoIcons.plus_circle,
                  size: 21,
                  semanticLabel: _label(context, '加入采购清单'),
                ),
              ),
            if (systems.length > 1) ...[
              _FilterButton(
                choices[active]!,
                () async {
                  final value = await _pick(context, '星系', choices, active);
                  if (mounted && value != null)
                    setState(() {
                      system = value;
                      expanded = false;
                    });
                },
                active: active.isNotEmpty,
                maxWidth: MediaQuery.sizeOf(context).width * .29,
              ),
              const SizedBox(width: 9),
            ],
            Text('aUEC', style: _small(context)),
            if (fetching)
              const Padding(
                padding: EdgeInsets.all(14),
                child: CupertinoActivityIndicator(radius: 8),
              )
            else
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () => load(true),
                child: Icon(
                  CupertinoIcons.refresh,
                  semanticLabel: _label(context, '刷新报价'),
                  size: 19,
                ),
              ),
          ],
        ),
        if (failure != null)
          RequestStatus(error: failure, onRetry: () => load(true)),
        if (places.isEmpty)
          const _FieldMessage('暂无报价')
        else
          DataGroup(
            children: [
              for (final row in places.take(expanded ? places.length : 4))
                _PriceRow(
                  row,
                  onTap: () => openPage(context, _TradePage(station: row)),
                ),
              if (places.length > 4)
                CupertinoButton(
                  onPressed: () => setState(() => expanded = !expanded),
                  padding: EdgeInsets.zero,
                  child: Text(
                    expanded
                        ? _label(context, '收起')
                        : '${_label(context, '全部交易点')}  ${places.length}',
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _ReportDate extends StatelessWidget {
  const _ReportDate(this.seconds);
  final int seconds;
  @override
  Widget build(BuildContext context) {
    final days = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(seconds * 1000))
        .inDays;
    if (days < 3) return Text(_timeOf(seconds), style: _small(context));
    return Text(
      _label(context, '天前') == 'days ago' ? '$days days ago' : '$days 天前',
      style: _small(context).copyWith(color: _risk(context)),
    );
  }
}
