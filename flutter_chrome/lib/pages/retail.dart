part of 'secondary_pages.dart';

extension _RetailBrowser on _TradeState {
  static const order = {'': '默认排序', 'price': '价格从低到高', 'priceDesc': '价格从高到低'};
  List<Widget> retailFilters(BuildContext c) {
    final systems = _systemChoices(
      (info['systems'] as List?)?.whereType<String>() ?? _systems.keys,
    );
    final groups = records(info['groups']);
    final category = groups
        .where((entry) => entry['id'] == shopCategory)
        .firstOrNull;
    return [
      if (station != null)
        inset(
          RefugeActiveFilters(
            values: {
              'station': field(info, 'stationName', field(station!, 'name')),
            },
            onRemove: (_) {
              station = null;
              select();
            },
          ),
        ),
      inset(
        Wrap(
          spacing: 7,
          runSpacing: 0,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _FilterButton(
              category == null ? selectedGroup : field(category, 'name'),
              () async {
                final group = await chooseItem(c, '选择类别', [
                  {'id': '', 'name': _label(c, '全部类别')},
                  ...groups,
                ], shopCategory);
                if (!mounted || group == null) return;
                shopCategory = group;
                selectedGroup = group.isEmpty
                    ? '全部类别'
                    : field(groups.firstWhere((e) => e['id'] == group), 'name');
                if (shopCategory != '0') rentals = false;
                select();
              },
              active: shopCategory.isNotEmpty,
              maxWidth: 142,
            ),
            if (station == null)
              _FilterButton(systems[shopSystem] ?? '全星系', () async {
                final s = await _pick(c, '星系', systems, shopSystem);
                if (!mounted || s == null) return;
                shopSystem = s;
                select();
              }, active: shopSystem.isNotEmpty),
            _FilterButton(
              order[shopSort]!,
              () async {
                final s = await _pick(c, '排序', order, shopSort);
                if (!mounted || s == null) return;
                shopSort = s;
                select();
              },
              active: shopSort.isNotEmpty,
              icon: CupertinoIcons.arrow_up_arrow_down,
            ),
            if (shopCategory == '0' || station == null && shopCategory.isEmpty)
              _FilterButton(
                '可租赁',
                () {
                  rentals = !rentals;
                  if (rentals) {
                    shopCategory = '0';
                    selectedGroup = '载具';
                  }
                  select();
                },
                active: rentals,
                icon: rentals
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.circle,
              ),
          ],
        ),
        bottom: 4,
      ),
    ];
  }

  Widget retailRow(BuildContext c, RecordMap row) {
    final vehicle = row['vehicle'] == true;
    final count = row['places'] as int;
    final amount = row['price'];
    final rent = row['rentOnly'] == true;
    final thumb = field(row, 'imageUrl');
    final cs = prism.Theme.of(c).colorScheme;
    final big =
        MediaQuery.sizeOf(c).width / MediaQuery.textScalerOf(c).scale(1) < 330;
    final fallback = Icon(
      vehicle ? CupertinoIcons.airplane : CupertinoIcons.bag,
      size: 20,
      color: cs.onSurfaceVariant,
    );
    Widget price() =>
        Text(_auec(amount), style: _value(c, size: 15), maxLines: 1);
    final id = field(row, 'id');
    final picked = supplies.containsKey(id);
    final product = CupertinoButton(
      padding: EdgeInsets.fromLTRB(13, 11, rent ? 13 : 0, 11),
      onPressed: () async {
        await openPage(
          c,
          _RetailArticle(
            row,
            initialRent: rentals || rent,
            system: shopSystem,
            station: station,
          ),
        );
        await changeSupply();
      },
      child: Row(
        children: [
          ClipRSuperellipse(
            borderRadius: BorderRadius.circular(12),
            child: ColoredBox(
              color: cs.surfaceContainerHigh,
              child: SizedBox(
                width: vehicle ? 72 : 52,
                height: 52,
                child: field(row, 'photo').isNotEmpty
                    ? _InventoryPhoto(row, pixels: 188)
                    : thumb.isEmpty
                    ? fallback
                    : networkPhoto(
                        thumb,
                        fit: vehicle ? BoxFit.cover : BoxFit.contain,
                        cacheWidth: 188,
                        errorBuilder: (_, _, _) => fallback,
                      ),
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  field(row, 'name'),
                  style: _value(c, size: 15),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    field(row, 'categoryName'),
                    if (station == null) field(row, 'port'),
                  ].where((x) => x.isNotEmpty).join('  '),
                  style: _small(c),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (big) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      price(),
                      if (rent) _Tag('租赁', color: cs.primary),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (!big) ...[
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(c).width * .28,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FittedBox(fit: BoxFit.scaleDown, child: price()),
                  const SizedBox(height: 4),
                  if (rent)
                    _Tag('租赁', color: cs.primary)
                  else if (count > 1)
                    Text('$count ${_label(c, "家商店")}', style: _small(c))
                  else if (row['rent'] != null)
                    _Tag('可租赁', color: cs.primary),
                ],
              ),
            ),
          ],
          if (rent) ...[
            const SizedBox(width: 6),
            Icon(
              CupertinoIcons.chevron_forward,
              size: 13,
              color: cs.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );
    if (rent) return product;
    return Row(
      children: [
        Expanded(child: product),
        SizedBox(
          width: 48,
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: savingSupply ? null : () => changeSupply(id),
            child: Icon(
              picked
                  ? CupertinoIcons.check_mark_circled_solid
                  : CupertinoIcons.plus_circle,
              color: cs.primary,
              size: 22,
              semanticLabel:
                  _label(c, picked ? '从清单移除' : '加入采购清单') +
                  ' ' +
                  field(row, 'name'),
            ),
          ),
        ),
      ],
    );
  }
}

class _RetailArticle extends StatefulWidget {
  const _RetailArticle(
    this.seed, {
    this.initialRent,
    this.system = '',
    this.station,
  });
  final RecordMap seed;
  final bool? initialRent;
  final String system;
  final RecordMap? station;
  @override
  State<_RetailArticle> createState() => _RetailDetails();
}

class _RetailDetails extends _FieldState<_RetailArticle>
    with _SavedReference<_RetailArticle> {
  @override
  String get libraryKind => 'retail';
  @override
  String get endpoint => 'market.article';
  @override
  RecordMap get parameters => {'id': field(widget.seed, 'id')};
  @override
  bool get purchases => true;
  late RecordMap? station = widget.station;
  @override
  void initState() {
    super.initState();
    unawaited(register(field(widget.seed, 'id')));
  }

  @override
  Widget build(BuildContext context) {
    final c = context, cs = prism.Theme.of(c).colorScheme;
    final item = {...widget.seed, ...info};
    final name = field(item, 'name'), en = field(item, 'originalName');
    final full = field(item, 'hero'), small = field(item, 'imageUrl');
    final ship = item['vehicle'] == true;
    final wiki = info['wiki'] as RecordMap?;
    final plans = records(info['plans']);
    return SecondaryPage(
      title: '购租详情',
      back: true,
      controller: scroll,
      actions: saveActions,
      refresh: recheck,
      onHour: () => recheck(force: false),
      slivers: [
        if (refreshError != null)
          inset(RequestStatus(error: refreshError, onRetry: recheck)),
        inset(
          _block(
            Row(
              children: [
                if (full.isNotEmpty ||
                    small.isNotEmpty ||
                    field(item, 'photo').isNotEmpty) ...[
                  ClipRSuperellipse(
                    borderRadius: BorderRadius.circular(13),
                    child: SizedBox.square(
                      dimension: MediaQuery.sizeOf(c).width * .22,
                      child: field(item, 'photo').isNotEmpty
                          ? _InventoryPhoto(item, pixels: 320)
                          : networkPhoto(
                              full.isEmpty ? small : full,
                              fit: ship ? BoxFit.cover : BoxFit.contain,
                              cacheWidth: 320,
                              fallbackUrl: small,
                              errorBuilder: (_, _, _) => Icon(
                                CupertinoIcons.bag,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 13),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (field(item, 'categoryName').isNotEmpty) ...[
                        Text(field(item, 'categoryName'), style: _small(c)),
                        const SizedBox(height: 5),
                      ],
                      Text(name, style: _value(c, size: 19)),
                      if (en.isNotEmpty && en != name) ...[
                        const SizedBox(height: 5),
                        Text(en, style: _small(c)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (feed.error != null || info.isEmpty)
          inset(
            RequestStatus(
              empty: true,
              busy: feed.busy,
              error: feed.error,
              onRetry: feed.relabel,
            ),
          ),
        if (wiki != null || plans.isNotEmpty)
          inset(
            DataGroup(
              children: [
                if (wiki != null)
                  DataRowItem(
                    ship ? '载具资料' : '物品详情',
                    onTap: () => _openReference(c, wiki),
                  ),
                for (final plan in plans)
                  DataRowItem(
                    '制造蓝图',
                    subtitle: plans.length > 1 ? field(plan, 'name') : null,
                    onTap: () => _openReference(c, plan),
                  ),
              ],
            ),
          ),
        if (station != null)
          inset(
            RefugeActiveFilters(
              values: {'station': field(station!, 'name')},
              onRemove: (_) => setState(() => station = null),
            ),
          ),
        if (info.isNotEmpty)
          inset(
            _Retail(
              info,
              vehicle: ship,
              chinese: chinese ?? true,
              initialRent: widget.initialRent,
              initialSystem: widget.system,
              stationId: station == null ? '' : field(station!, 'id'),
            ),
            top: 5,
          ),
      ],
    );
  }
}
