part of 'secondary_pages.dart';

Widget fittingSupplyPage({
  required RecordMap fitting,
  required String vessel,
}) => _SupplyPage(fitting: fitting, vessel: vessel);

/// Notes for aUEC purchases, independent of RSI's real-money cart.
class _SupplyPage extends StatefulWidget {
  const _SupplyPage({this.include, this.fitting, this.vessel});
  final String? include, vessel;
  final RecordMap? fitting;
  @override
  State<_SupplyPage> createState() => _SupplyState();
}

class _SupplyState extends State<_SupplyPage> {
  bool get readOnly => widget.fitting != null;
  bool lowest = false, busy = false, checking = false;
  String system = '';
  bool? chinese;
  String? error;
  RecordMap plan = {};
  List<RecordMap> get stops => records(plan['stops']);
  List<RecordMap> get missing => records(plan['missing']);
  int get kinds => (plan['counts'] as Map?)?.length ?? 0;
  int generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = RefugePreferences.of(context).values['translation'] ?? true;
    if (next == chinese) return;
    final first = chinese == null;
    chinese = next;
    if (first && widget.include != null) {
      load(action: 'include', id: widget.include);
    } else {
      load();
    }
  }

  Future<void> load({String? action, String? id, int? quantity}) async {
    final current = ++generation;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await appMap('market.supply', {
        'chinese': chinese,
        'lowest': lowest,
        'system': system,
        if (readOnly) 'fitting': widget.fitting,
        if (action != null) 'action': action,
        if (id != null) 'id': id,
        if (quantity != null) 'quantity': quantity,
      });
      if (mounted && current == generation) plan = data;
    } catch (e) {
      if (mounted && current == generation) error = errorText(e);
    } finally {
      if (mounted && current == generation) setState(() => busy = false);
    }
  }

  Future<void> refresh() async {
    if (checking || busy) return;
    setState(() {
      checking = true;
      error = null;
    });
    try {
      await appMap('market.offers', {'refresh': true, 'force': true});
      if (mounted) await load();
      if (mounted && error == null) _pricesChecked(context);
    } catch (e) {
      if (mounted) error = errorText(e);
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  Future<void> clear() async {
    if (!await confirmAction(context, '清空采购清单', '移除清单里的所有商品。', '清空') ||
        !mounted)
      return;
    await load(action: 'clear');
  }

  Future<void> copy() async {
    final lines = <String>[
      if (readOnly) widget.vessel ?? _label(context, '配装采购单'),
      '${_label(context, missing.isEmpty ? "合计" : "有报价的小计")}  ${_auec(plan["cost"], withUnit: true)}',
      for (final stop in stops) ...[
        '',
        '${stop['system']} / ${stop['name']}',
        for (final shop in records(stop['stores'])) ...[
          field(shop, 'name'),
          for (final item in records(shop['lines']))
            '${field(item, 'name')} ×${item['quantity']}  ${_auec(item["cost"], withUnit: true)}',
        ],
      ],
      if (missing.isNotEmpty) ...[
        '',
        _label(context, '没有购买报价'),
        for (final item in missing)
          '${field(item, 'name')} ×${item['quantity']}',
      ],
    ];
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (mounted) await notice(context, '已复制', _label(context, '采购清单已复制到剪贴板'));
  }

  Widget product(RecordMap item) {
    final c = context, cs = prism.Theme.of(c).colorScheme;
    final id = field(item, 'id'),
        name = field(item, 'name'),
        price = item['price'];
    final count = item['quantity'] as int;
    final large =
        MediaQuery.sizeOf(c).width / MediaQuery.textScalerOf(c).scale(1) < 345;
    Widget change(bool plus) {
      final remove = !plus && count == 1;
      final label = remove
          ? '从清单移除'
          : plus
          ? '增加数量'
          : '减少数量';
      return CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: busy || plus && (count >= 999 || item['available'] != true)
            ? null
            : () => load(
                action: 'set',
                id: id,
                quantity: count + (plus ? 1 : -1),
              ),
        child: Icon(
          remove
              ? CupertinoIcons.trash
              : plus
              ? CupertinoIcons.plus
              : CupertinoIcons.minus,
          size: 17,
          color: remove ? cs.onSurfaceVariant : cs.primary,
          semanticLabel: '${_label(c, label)} $name',
        ),
      );
    }

    final controls = readOnly
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _Tag('× $count', color: cs.primary),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              change(false),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 26),
                child: Text(
                  '$count',
                  textAlign: TextAlign.center,
                  style: _value(c, size: 16),
                ),
              ),
              change(true),
            ],
          );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: _value(c, size: 15)),
        if (price != null) ...[
          const SizedBox(height: 3),
          Text(
            '${_auec(price)} × $count   ${_timeOf(item["date"])}',
            style: _small(c),
          ),
        ],
      ],
    );
    final amount = price == null
        ? null
        : Text(_auec(item['cost']), style: _value(c, size: 14));
    return Padding(
      padding: const EdgeInsets.fromLTRB(15, 10, 8, 10),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                info,
                Row(
                  children: [
                    if (amount != null)
                      Expanded(child: amount)
                    else
                      const Spacer(),
                    controls,
                  ],
                ),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      info,
                      if (amount != null && count > 1) ...[
                        const SizedBox(height: 3),
                        amount,
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 7),
                controls,
              ],
            ),
    );
  }

  Widget group(RecordMap stop) {
    final c = context, cs = prism.Theme.of(c).colorScheme;
    return DataGroup(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(15, 14, 15, 13),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(field(stop, 'name'), style: _value(c, size: 17)),
                    const SizedBox(height: 3),
                    Text(field(stop, 'system'), style: _small(c)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(_auec(stop['cost']), style: _value(c, size: 16)),
                ),
              ),
            ],
          ),
        ),
        for (final shop in records(stop['stores'])) ...[
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
            onPressed: () async {
              await openPage(context, _TradePage(station: shop));
              if (mounted) await load();
            },
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    field(shop, 'name'),
                    style: _value(c, size: 14, color: cs.primary),
                  ),
                ),
                const SizedBox(width: 10),
                Icon(
                  CupertinoIcons.chevron_forward,
                  size: 14,
                  color: cs.primary,
                ),
              ],
            ),
          ),
          for (final item in records(shop['lines'])) product(item),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context, cs = prism.Theme.of(context).colorScheme;
    final options = _systemChoices({
      ...(plan['systems'] as List?)?.whereType<String>() ?? const <String>[],
      if (system.isNotEmpty) system,
    });
    final hasProducts = kinds > 0;
    final difference = plan['difference'] as num? ?? 0;
    return SecondaryPage(
      title: readOnly ? '配装采购单' : '采购清单',
      back: true,
      refresh: hasProducts ? refresh : null,
      menu: hasProducts
          ? [
              PageMenuItem(label: '复制清单', onPressed: busy ? null : copy),
              PageMenuItem(
                label: '刷新报价',
                icon: 'refresh',
                onPressed: busy || checking ? null : refresh,
              ),
              if (!readOnly)
                PageMenuItem(label: '清空采购清单', onPressed: busy ? null : clear),
            ]
          : const [],
      slivers: [
        if (error != null || busy && plan.isEmpty)
          inset(
            RequestStatus(
              error: error,
              busy: busy,
              empty: plan.isEmpty,
              onRetry: load,
            ),
          ),
        if (readOnly && plan.isNotEmpty)
          inset(SectionLabel(widget.vessel ?? '新增组件'), top: 0),
        if (readOnly && !hasProducts && !busy && error == null)
          inset(const _FieldMessage('没有需要添置的组件')),
        if (!readOnly && !hasProducts && !busy && error == null)
          inset(
            _block(
              Column(
                children: [
                  const SizedBox(height: 14),
                  Icon(CupertinoIcons.bag, size: 39, color: cs.primary),
                  const SizedBox(height: 12),
                  RefugeText('还没有商品', style: _value(c, size: 19)),
                  const SizedBox(height: 7),
                  RefugeText('点购租列表的加号，比较各站总价。', style: _small(c)),
                  const SizedBox(height: 10),
                  CupertinoButton(
                    onPressed: () => Navigator.of(c).maybePop(),
                    child: const RefugeText('选择商品'),
                  ),
                ],
              ),
            ),
          ),
        if (hasProducts) ...[
          inset(
            RefugeSegments(
              labels: const ['少跑几站', '最低总价'],
              value: lowest ? 1 : 0,
              onChanged: (n) {
                if (!busy && (n == 1) != lowest) {
                  lowest = n == 1;
                  load();
                }
              },
            ),
            top: 2,
          ),
          inset(
            _block(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: RefugeText(
                          missing.isEmpty ? '合计' : '有报价的小计',
                          style: _small(c),
                        ),
                      ),
                      if (checking)
                        const Padding(
                          padding: EdgeInsets.all(10),
                          child: CupertinoActivityIndicator(),
                        ),
                      if (options.length > 1)
                        _FilterButton(options[system]!, () async {
                          final pick = await _pick(c, '星系', options, system);
                          if (pick != null && pick != system && mounted) {
                            system = pick;
                            load();
                          }
                        }, active: system.isNotEmpty),
                    ],
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _auec(plan['cost'], withUnit: true),
                      style: _value(c, size: 25),
                    ),
                  ),
                  const SizedBox(height: 9),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      _Tag('${plan["priced"]}/$kinds ${_label(c, "种商品")}'),
                      _Tag(
                        '${stops.length} ${_label(c, "个地点")}',
                        color: cs.primary,
                      ),
                      if (difference > 0)
                        _Tag(
                          '${_label(c, lowest ? '少花' : '多花')} ${_auec(difference, withUnit: true)}',
                          color: lowest ? _gain(c) : cs.onSurfaceVariant,
                        ),
                      if (missing.isNotEmpty)
                        _Tag(
                          '${missing.length} ${_label(c, "种缺报价")}',
                          color: _risk(c),
                        ),
                    ],
                  ),
                ],
              ),
              padding: const EdgeInsets.fromLTRB(16, 7, 16, 15),
            ),
            top: 0,
          ),
          for (final stop in stops) inset(group(stop), top: 4),
          if (missing.isNotEmpty) ...[
            inset(const SectionLabel('没有购买报价')),
            inset(
              DataGroup(children: [for (final item in missing) product(item)]),
              top: 0,
            ),
          ],
          inset(
            CupertinoButton(
              onPressed: busy ? null : copy,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(CupertinoIcons.doc_on_doc, size: 18),
                  const SizedBox(width: 7),
                  RefugeText(
                    '复制清单',
                    style: _value(c, size: 16, color: cs.primary),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
