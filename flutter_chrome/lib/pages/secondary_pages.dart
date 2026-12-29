import '../interface_language.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:io' show File;
import 'dart:typed_data';
import 'dart:ui' as ui;

// The Android module uses the Cupertino widgets shipped by the pinned SDK.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../app_api.dart';
import '../category_strip.dart';
import '../catalog_controls.dart';
import '../refuge_glyphs.dart';
import '../network_photo.dart';
import 'fire_profile.dart';
import '../page_header.dart';
import '../refuge_preferences.dart';
import '../root_tab_actions.dart';
import '../refuge_dialogs.dart';
import 'package:flutter/services.dart'
    show
        FilteringTextInputFormatter,
        LengthLimitingTextInputFormatter,
        Clipboard,
        ClipboardData;
import 'store_page.dart' show openCatalogProduct;
import 'secondary_components.dart';
import 'game_dashboard.dart';
import 'secondary_data.dart';
import 'secondary_loadout.dart';

export 'secondary_account.dart' show ProfilePage, SettingsPage, ToolsPage;

part 'ship_visuals.dart';
part 'flight_scene.dart';
part 'ship_measure.dart';
part 'holo_view.dart';
part 'wiki_overview.dart';
part 'reference_search.dart';
part 'field_guide.dart';
part 'trade.dart';
part 'retail.dart';
part 'supply.dart';
part 'mining.dart';
part 'crafting.dart';
part 'armor_panel.dart';
part 'item_acquisition.dart';
part 'ballistics.dart';
part 'weapon_view.dart';
part 'mission_summary.dart';
part 'ship_charts.dart';

const _categories = {
  'VEHICLES': '载具',
  'SHIP_COMPONENTS': '舰载',
  'PERSONAL': '单兵',
  'ATTACHMENTS': '配件',
  'SHIELDS': '护盾',
  'COOLERS': '冷却器',
  'POWER_PLANTS': '发电机',
  'QUANTUM_DRIVES': '量子',
};
const _titles = {'terminal': '终端', 'blueprints': '制造蓝图', 'missions': '任务数据库'};

class TerminalPage extends StatefulWidget {
  const TerminalPage({
    super.key,
    this.initialCategory = 'VEHICLES',
    this.kind = 'terminal',
    this.initialQuery = '',
    this.root = true,
  });
  final String initialCategory, kind, initialQuery;
  final bool root;
  @override
  State<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends State<TerminalPage> {
  late final catalog = CatalogPageState(
    widget.kind == 'terminal' ? 'terminal.list' : 'knowledge.list',
  );
  final ScrollController _scroll = ScrollController();
  double _previous = 0;
  void _start() {
    if (_scroll.hasClients && _scroll.offset > 0) _scroll.jumpTo(0);
  }

  final discovery = CatalogPageState('terminal.search');
  late final feeds = Listenable.merge([catalog, discovery]);
  bool get searching => wiki && widget.root && query.trim().isNotEmpty;
  String scope = '';
  Future<void> _discover() => discovery.select({
    'query': query.trim(),
    'scope': scope,
    'chinese': chinese,
  });
  late String category = widget.initialCategory;
  late String query = widget.initialQuery;
  bool descending = false;
  int dictionaryVersion = 0;
  bool? chinese, missionLanguage;
  bool get missionChinese => missionLanguage ?? chinese ?? true;
  void setMissionLanguage(bool value) {
    setState(() => missionLanguage = value);
    _select();
  }

  final filters = <String, dynamic>{};
  Timer? debounce;
  bool get wiki => widget.kind == 'terminal';
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final preferences = RefugePreferences.of(context);
    final changed = dictionaryVersion != preferences.dictionaryVersion;
    dictionaryVersion = preferences.dictionaryVersion;
    final next = preferences.values['translation'];
    if (chinese == next && changed && wiki) {
      catalog.relabel();
      if (searching) _discover();
    }
    if (chinese != next) {
      final first = chinese == null;
      chinese = next;
      _select(revalidate: first);
      if (searching) _discover();
    }
  }

  Future<void> _select({bool revalidate = false}) => catalog.select({
    if (wiki) 'category': category,
    if (!wiki) 'kind': widget.kind,
    'query': wiki && widget.root ? '' : query,
    'descending': descending,
    'filters': {...filters},
    'chinese': widget.kind == 'missions' ? missionChinese : chinese,
  }, revalidate: revalidate);
  void search(String value) {
    debounce?.cancel();
    debounce = Timer(Duration(milliseconds: value.isEmpty ? 0 : 155), () {
      if (!mounted) return;
      final hadSearch = searching;
      if (!hadSearch && _scroll.hasClients) _previous = _scroll.offset;
      query = value;
      _start();
      if (wiki && widget.root) {
        scope = '';
        if (searching) {
          _discover();
        } else {
          setState(() {});
          if (hadSearch && _previous > 0)
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !searching && _scroll.hasClients) {
                _scroll.jumpTo(
                  _previous.clamp(0.0, _scroll.position.maxScrollExtent),
                );
              }
            });
        }
      } else {
        _select();
      }
    });
  }

  @override
  void dispose() {
    debounce?.cancel();
    _scroll.dispose();
    discovery.dispose();
    catalog.dispose();
    super.dispose();
  }

  List<PageMenuItem> get options => [
    if (wiki)
      PageMenuItem(
        label: '按名称排序',
        icon: 'sort',
        children: [
          for (final reverse in [false, true])
            PageMenuItem(
              label: reverse ? '名称降序' : '名称升序',
              checked: descending == reverse,
              onPressed: () {
                descending = reverse;
                _select();
              },
            ),
        ],
      ),
    if (!wiki)
      for (final (key, label)
          in widget.kind == 'blueprints'
              ? [('rewardOnly', '只显示任务奖励蓝图')]
              : [
                  ('rewardSort', '按报酬排序'),
                  ('schematics', '有蓝图奖励'),
                  ('cargo', '有交货要求'),
                  ('share', '仅可共享'),
                ])
        PageMenuItem(
          label: label,
          checked: filters[key] == true,
          onPressed: () {
            if (filters[key] == true) {
              filters.remove(key);
            } else {
              filters[key] = true;
            }
            _start();
            _select();
          },
        ),
    for (final facet in records(catalog.metadata['facets']))
      PageMenuItem(
        label: field(facet, 'label'),
        children: [
          PageMenuItem(
            label: '全部',
            checked: !filters.containsKey(facet['id']),
            onPressed: () {
              filters.remove(facet['id']);
              _select();
            },
          ),
          for (final option in records(facet['values']))
            PageMenuItem(
              label: field(option, 'name'),
              checked: filters[facet['id']] == option['id'],
              onPressed: () {
                _start();
                filters[field(facet, 'id')] = option['id'];
                _select();
              },
            ),
        ],
      ),
    PageMenuItem(
      label: '刷新',
      icon: 'refresh',
      onPressed: catalog.busy ? null : catalog.refresh,
    ),
  ];

  Future<void> chooseFilter() async {
    final facets = records(catalog.metadata['facets']);
    if (facets.isEmpty) {
      await notice(context, '筛选', '当前分类没有可用筛选项');
      return;
    }
    final key = facets.length == 1
        ? field(facets.single, 'id')
        : await chooseItem(context, '筛选', [
            for (final facet in facets)
              {'id': facet['id'], 'name': facet['label']},
          ], null);
    if (!mounted || key == null) return;
    final facet = facets.firstWhere((v) => v['id'] == key);
    final value = await chooseItem(context, field(facet, 'label'), [
      {'id': '', 'name': '全部'},
      for (final item in records(facet['values']))
        if (widget.kind == 'blueprints')
          {...item, 'name': _blueprintCategory(field(item, 'name'))}
        else
          item,
    ], filters[key]?.toString() ?? '');
    if (!mounted || value == null) return;
    if (value.isEmpty) {
      filters.remove(key);
    } else {
      filters[key] = value;
    }
    await _select();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: feeds,
    builder: (context, _) {
      final page = SecondaryPage(
        title: _titles[widget.kind]!,
        root: widget.root,
        controller: _scroll,
        back: !widget.root,
        searchLabel: wiki ? '搜索终端' : '搜索${_titles[widget.kind]}',
        initialQuery: widget.initialQuery,
        onQuery: search,
        actions: [
          if (wiki && widget.root)
            PageAction(
              label: '资料夹',
              icon: 'bookmark',
              onPressed: () => openPage(context, const _LibraryPage()),
            ),
        ],
        menu: wiki ? const [] : options,
        refresh: searching ? null : catalog.refresh,
        slivers: searching
            ? [
                _DiscoveryResults(
                  state: discovery,
                  scope: scope,
                  onScope: (next) {
                    _start();
                    scope = next;
                    _discover();
                  },
                ),
              ]
            : [
                if (wiki) ...[
                  inset(const _TerminalTools()),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: RefugeCategoryStrip(
                        items: _categories.values.toList(),
                        selected: _categories[category]!,
                        onSelect: (label) {
                          category = _categories.entries
                              .firstWhere((e) => e.value == label)
                              .key;
                          filters.clear();
                          _select(revalidate: true);
                        },
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          RefugeText(
                            '${_categories[category]}资料',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Wrap(
                            spacing: 6,
                            children: [
                              refugeCatalogTool(
                                context,
                                filters.isEmpty ? '筛选' : '已筛选',
                                RefugeGlyphs.filter,
                                chooseFilter,
                              ),
                              refugeCatalogTool(
                                context,
                                descending ? '排序：Z-A' : '排序：默认',
                                descending
                                    ? RefugeGlyphs.down
                                    : RefugeGlyphs.up,
                                () {
                                  descending = !descending;
                                  _select();
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                inset(
                  RequestStatus(
                    error: catalog.error,
                    busy: catalog.busy,
                    empty: catalog.rows.isEmpty,
                    refreshed: catalog.refreshed,
                    onRetry: catalog.refresh,
                  ),
                ),
                if (widget.kind == 'missions')
                  inset(
                    _MissionLanguageBar(
                      caption: [
                        if (catalog.total > 0) '${catalog.total} 条任务',
                        if (missionChinese &&
                            catalog.metadata['hasChinese'] == false)
                          '中文包未载入',
                      ].join('  '),
                      chinese: missionChinese,
                      onChanged: setMissionLanguage,
                    ),
                    top: 0,
                    bottom: 6,
                  )
                else if (!wiki &&
                    (catalog.rows.isNotEmpty || filters.isNotEmpty))
                  inset(
                    Row(
                      children: [
                        Expanded(child: SectionLabel('${catalog.total} 项')),
                        refugeCatalogTool(
                          context,
                          filters.isEmpty ? '筛选' : '已筛选',
                          RefugeGlyphs.filter,
                          chooseFilter,
                        ),
                      ],
                    ),
                    top: 0,
                    bottom: 6,
                  ),
                if (filters.isNotEmpty)
                  inset(
                    _ActiveFilters(
                      filters: filters,
                      facets: records(catalog.metadata['facets']),
                      remove: (key) {
                        if (key == null) {
                          filters.clear();
                        } else {
                          filters.remove(key);
                        }
                        _select();
                      },
                    ),
                    top: 0,
                    bottom: 6,
                  ),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: wiki ? 24 : 16),
                  sliver: SliverList.builder(
                    itemCount: catalog.rows.length,
                    itemBuilder: (context, index) {
                      if (catalog.hasMore &&
                          !catalog.busy &&
                          catalog.error == null &&
                          index == math.max(0, catalog.rows.length - 6)) {
                        final snapshot = catalog.rows;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted &&
                              identical(snapshot, catalog.rows) &&
                              catalog.error == null) {
                            unawaited(catalog.next());
                          }
                        });
                      }
                      final r = catalog.rows[index],
                          name = field(r, 'name', field(r, 'title'));
                      final metadata =
                          [
                                field(r, 'manufacturer'),
                                _blueprintCategory(field(r, 'subtitle')),
                                if (r['tags'] is List)
                                  ...(r['tags'] as List)
                                      .whereType<String>()
                                      .take(3),
                              ]
                              .where((s) => s.isNotEmpty && s != name)
                              .toSet()
                              .join('  ');
                      final image = field(r, 'imageUrl');
                      void openRecord() => openPage(
                        context,
                        RecordDetailPage(
                          kind: widget.kind,
                          id: field(r, 'id'),
                          title: name,
                          missionChinese: widget.kind == 'missions'
                              ? missionChinese
                              : null,
                          onMissionLanguage: widget.kind == 'missions'
                              ? setMissionLanguage
                              : null,
                          seed: {...r, if (wiki) 'category': category},
                        ),
                      );
                      if (wiki)
                        return _TerminalCatalogRow(
                          record: r,
                          first: index == 0,
                          last: index == catalog.rows.length - 1,
                          onTap: openRecord,
                        );
                      if (widget.kind == 'missions') {
                        final colors = prism.Theme.of(context).colorScheme;
                        final textScale =
                            MediaQuery.textScalerOf(context).scale(14) / 14;
                        final reward = field(r, 'reward');
                        final tail = Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (r['blueprint'] == true) ...[
                              Icon(
                                CupertinoIcons.hammer,
                                semanticLabel: interfaceLabel(context, '有蓝图奖励'),
                                size: 15,
                                color: _gain(context),
                              ),
                              const SizedBox(width: 5),
                            ],
                            if (reward.isNotEmpty && textScale < 1.4)
                              RefugeText(
                                reward,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            const SizedBox(width: 6),
                            Icon(
                              CupertinoIcons.chevron_forward,
                              size: 14,
                              color: colors.onSurfaceVariant,
                            ),
                          ],
                        );
                        return _ReferenceListRow(
                          first: index == 0,
                          last: index == catalog.rows.length - 1,
                          dividerInset: 13,
                          child: CupertinoButton(
                            onPressed: openRecord,
                            padding: const EdgeInsets.only(left: 13, right: 12),
                            minimumSize: const Size.fromHeight(48),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _MissionText(
                                          field(r, 'titleMarkup', name),
                                          style: TextStyle(
                                            fontSize: 15,
                                            height: 1.2,
                                            fontWeight: FontWeight.w600,
                                            color: colors.onSurface,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        RefugeText(
                                          [
                                                metadata,
                                                if (textScale >= 1.4) reward,
                                              ]
                                              .where((s) => s.isNotEmpty)
                                              .join('  '),
                                          style: TextStyle(
                                            fontSize: 12,
                                            height: 1.15,
                                            color: colors.onSurfaceVariant,
                                          ),
                                        ),
                                        if (field(r, 'hint').isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            field(r, 'hint'),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: _small(context).copyWith(
                                              fontSize: 12,
                                              color: colors.primary,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  tail,
                                ],
                              ),
                            ),
                          ),
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: openRecord,
                          child: _BlueprintCard(
                            title: name,
                            subtitle: metadata,
                            photo: field(r, "photo"),
                            image: image,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (catalog.hasMore && catalog.busy)
                  inset(const Center(child: CupertinoActivityIndicator())),
              ],
      );
      return widget.root
          ? RootTabActions(onRefresh: catalog.refresh, child: page)
          : page;
    },
  );
}

class _ReferenceListRow extends StatelessWidget {
  const _ReferenceListRow({
    required this.first,
    required this.last,
    required this.dividerInset,
    required this.child,
  });
  final bool first, last;
  final double dividerInset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = prism.Theme.of(context).colorScheme;
    return ClipRSuperellipse(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(first ? 16 : 0),
        bottom: Radius.circular(last ? 16 : 0),
      ),
      child: ColoredBox(
        color: colors.surface,
        child: Column(
          children: [
            child,
            if (!last)
              Container(
                margin: EdgeInsetsDirectional.only(
                  start: dividerInset,
                  end: 12,
                ),
                height: 1 / MediaQuery.devicePixelRatioOf(context),
                color: colors.outlineVariant,
              ),
          ],
        ),
      ),
    );
  }
}

class _TerminalCatalogRow extends StatelessWidget {
  const _TerminalCatalogRow({
    required this.record,
    required this.first,
    required this.last,
    required this.onTap,
  });
  final RecordMap record;
  final bool first, last;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final colors = prism.Theme.of(context).colorScheme;
    final image = field(record, 'imageUrl');
    const fallback = PhotoLoading(pending: false);
    final isShip = record['category'] == 'VEHICLES';
    final gun = record['gun'] as RecordMap?;
    final maker = field(record, 'manufacturer');
    final manufacturer = gun != null && (maker.length > 23 || maker == '—')
        ? field(gun, 'brand', maker)
        : maker;
    final rating = field(record, 'rating');
    final metrics = records(record['metrics']);
    if (rating.isNotEmpty || metrics.isNotEmpty) {
      final size = record['size'];
      final price = field(record, 'value');
      Widget code() => Center(
        child: RefugeText(
          size == null ? '—' : 'S$size',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: colors.onSurfaceVariant,
            fontSize: 14,
          ),
        ),
      );
      return _ReferenceListRow(
        first: first,
        last: last,
        dividerInset: 80,
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
          onPressed: onTap,
          child: Row(
            children: [
              ClipRSuperellipse(
                borderRadius: BorderRadius.circular(11),
                child: ColoredBox(
                  color: colors.surfaceContainerHigh,
                  child: SizedBox.square(
                    dimension: 54,
                    child: image.isEmpty
                        ? code()
                        : networkPhoto(
                            image,
                            fallbackUrl: field(record, 'fallbackImage'),
                            fit: BoxFit.contain,
                            cacheWidth: 192,
                            placeholder: code(),
                            errorBuilder: (_, _, _) => code(),
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RefugeText(
                      field(record, 'name'),
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 6,
                      runSpacing: 3,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (rating.isNotEmpty) EquipmentMark(rating),
                        if (size != null && image.isNotEmpty && rating.isEmpty)
                          RefugeText(
                            'S$size',
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .30,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (metrics.isNotEmpty)
                      EquipmentNumbers(
                        metrics
                            .take(price.isEmpty || price == '—' ? 2 : 1)
                            .toList(),
                      ),
                    if (price.isNotEmpty && price != '—')
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: RefugeText(
                          price,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    final kind = gun == null ? '' : field(gun, 'kind');
    final en = Localizations.maybeLocaleOf(context)?.languageCode == 'en';
    final tags = kind.isNotEmpty
        ? [
            en ? kind : _gunKind(kind),
            if (record['size'] != null) 'S${record['size']}',
          ].join(' / ')
        : (record['tags'] as List?)
                  ?.whereType<String>()
                  .where(
                    (tag) =>
                        tag.isNotEmpty &&
                        tag != manufacturer &&
                        tag != field(record, 'name'),
                  )
                  .toSet()
                  .take(3)
                  .join(' / ') ??
              '';
    final primaryValue = field(record, 'value');
    final secondaryValue = field(record, 'usd');
    final cadence = gun?['rpm'] != null
        ? '${gun!['rpm']} RPM'
        : gun?['beam'] != null
        ? '${gun!['beam']} DPS'
        : '';
    final leading = primaryValue == '—' ? cadence : primaryValue;
    final trailing = secondaryValue == '—'
        ? (primaryValue == '—' ? '' : cadence)
        : secondaryValue;
    return ClipRSuperellipse(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(first ? 16 : 0),
        bottom: Radius.circular(last ? 16 : 0),
      ),
      child: ColoredBox(
        color: colors.surface,
        child: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: onTap,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRSuperellipse(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox.square(
                        dimension: 92,
                        child: field(record, "photo").isNotEmpty
                            ? _InventoryPhoto(record, pixels: 320)
                            : image.isEmpty
                            ? fallback
                            : networkPhoto(
                                image,
                                fallbackUrl: field(record, 'fallbackImage'),
                                fit: isShip ? BoxFit.cover : BoxFit.contain,
                                placeholder: const PhotoLoading(),
                                cacheWidth:
                                    ((isShip ? 164 : 92) *
                                            MediaQuery.devicePixelRatioOf(
                                              context,
                                            ))
                                        .ceil(),
                                errorBuilder: (_, _, _) => fallback,
                              ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 100),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                RefugeText(
                                  field(record, 'name'),
                                  style: TextStyle(
                                    fontSize: 16,
                                    height: 1.25,
                                    fontWeight: FontWeight.w700,
                                    color: colors.onSurface,
                                  ),
                                ),
                                if (manufacturer.isNotEmpty)
                                  RefugeText(
                                    manufacturer,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                if (tags.isNotEmpty)
                                  RefugeText(
                                    tags,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: colors.primary,
                                    ),
                                  ),
                              ],
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: RefugeText(
                                    leading,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                RefugeText(
                                  trailing,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: colors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!last)
                Container(
                  margin: const EdgeInsets.only(left: 118, right: 10),
                  height: 1 / MediaQuery.devicePixelRatioOf(context),
                  color: colors.outlineVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MissionLanguageBar extends StatelessWidget {
  const _MissionLanguageBar({
    required this.caption,
    required this.chinese,
    required this.onChanged,
  });
  final String caption;
  final bool chinese;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: RefugeText(
          caption,
          style: TextStyle(
            fontSize: 13,
            color: prism.Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      SizedBox(
        width: 128,
        child: RefugeSegments(
          labels: const ['中文', 'EN'],
          value: chinese ? 0 : 1,
          onChanged: (i) => onChanged(i == 0),
        ),
      ),
    ],
  );
}

class _MissionText extends StatelessWidget {
  const _MissionText(this.text, {required this.style, this.maxLines});
  final int? maxLines;
  final String text;
  final TextStyle style;
  static final _markers = RegExp(r'<[^>]+>|\[[^\[\]\n]+\]');
  @override
  Widget build(BuildContext context) {
    final accent = prism.Theme.of(context).colorScheme.primary;
    final spans = <TextSpan>[];
    var start = 0, emphasis = 0;
    void add(String value, {bool field = false}) {
      if (value.isEmpty) return;
      spans.add(
        TextSpan(
          text: value,
          style: field || emphasis > 0
              ? TextStyle(
                  color: accent,
                  fontWeight: FontWeight.w600,
                  backgroundColor: field ? accent.withValues(alpha: .10) : null,
                )
              : null,
        ),
      );
    }

    for (final marker in _markers.allMatches(text)) {
      add(text.substring(start, marker.start));
      final token = marker[0]!;
      switch (token.toUpperCase()) {
        case '<EM4>':
        case '<EM>':
          emphasis++;
        case '</EM4>':
        case '</EM>':
          if (emphasis > 0) emphasis--;
        case '<BR>':
        case '<BR/>':
          add('\n');
        default:
          if (token.startsWith('[')) add(token, field: true);
      }
      start = marker.end;
    }
    add(text.substring(start));
    return Text.rich(
      TextSpan(children: spans),
      style: style,
      maxLines: maxLines,
      overflow: maxLines == null ? TextOverflow.visible : TextOverflow.ellipsis,
    );
  }
}

class RecordDetailPage extends StatefulWidget {
  const RecordDetailPage({
    super.key,
    required this.kind,
    required this.id,
    required this.title,
    this.seed = const {},
    this.missionChinese,
    this.onMissionLanguage,
  });
  final String kind, id, title;
  final RecordMap seed;
  final bool? missionChinese;
  final ValueChanged<bool>? onMissionLanguage;
  @override
  State<RecordDetailPage> createState() => _RecordDetailPageState();
}

class _RecordDetailPageState extends State<RecordDetailPage>
    with _SavedReference<RecordDetailPage> {
  late RecordMap data = widget.seed;
  late bool articleReady = widget.seed.containsKey('sections');
  final materials = <String, RecordMap>{};
  int count = 1;
  int editing = 0;
  Future<void> calculate({int? quantity}) async {
    final current = ++editing;
    if (quantity != null) setState(() => count = quantity.clamp(1, 999));
    try {
      final next = await appMap('knowledge.calculate', {
        'kind': 'blueprints',
        'id': field(data, 'id', widget.id),
        'count': count,
        'materials': {...materials},
        'chinese': chinese,
      });
      if (!mounted || current != editing) return;
      setState(() {
        data = {...data, ...next};
      });
    } catch (e) {
      if (mounted && current == editing) {
        setState(() => count = data['count'] as int? ?? 1);
        await notice(context, '计算失败', errorText(e));
      }
    }
  }

  String? error;
  bool busy = false;
  int generation = 0;
  bool buying = false;
  @override
  String get libraryKind => widget.kind;
  bool? chinese;
  int dictionaryVersion = 0;
  late bool? missionLanguage = widget.missionChinese;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final prefs = RefugePreferences.of(context);
    final next = prefs.values['translation'];
    final changed = dictionaryVersion != prefs.dictionaryVersion;
    dictionaryVersion = prefs.dictionaryVersion;
    if (next != chinese || changed && widget.kind == 'terminal') {
      chinese = next;
      load(revalidate: true);
    }
  }

  Future<void> load({
    bool refresh = false,
    bool revalidate = false,
    bool quiet = false,
  }) async {
    final serial = ++generation;
    final initialEdit = editing;
    setState(() {
      busy = data.isEmpty;
      error = null;
    });
    try {
      if (revalidate &&
          widget.kind == 'terminal' &&
          data['category'] == 'VEHICLES' &&
          data['visuals'] == null) {
        try {
          final card = await appMap('terminal.shipCard', {
            'id': widget.id,
            'chinese': chinese,
          });
          if (!mounted || serial != generation) return;
          if (card.isNotEmpty) setState(() => data = {...data, ...card});
        } on Exception {
          // The complete article can still resolve an uncached vehicle.
          if (!mounted || serial != generation) return;
        }
      }
      final value = await appMap(
        widget.kind == 'terminal' ? 'terminal.detail' : 'knowledge.detail',
        {
          'id': widget.id,
          if (widget.kind == 'terminal' && revalidate) 'cacheOnly': true,
          if (widget.kind == 'terminal') 'category': data['category'],
          'kind': widget.kind,
          'refresh': refresh,
          'chinese': widget.kind == 'missions'
              ? missionLanguage ?? chinese
              : chinese,
          'materials': {...materials},
          if (widget.kind == 'blueprints') 'count': count,
        },
      );
      if (mounted && serial == generation) {
        if (initialEdit != editing && widget.kind == 'blueprints') {
          for (final key in [
            'materials',
            'shopping',
            'craftSeconds',
            'volume',
            'count',
          ]) {
            if (data.containsKey(key)) value[key] = data[key];
          }
        }
        setState(() {
          articleReady = true;
          data = {...widget.seed, ...value};
        });
        if (initialEdit != editing && widget.kind == 'blueprints')
          unawaited(calculate());
        if (value.isNotEmpty &&
            const {
              'terminal',
              'missions',
              'blueprints',
            }.contains(widget.kind)) {
          unawaited(register(field(value, 'id', widget.id)));
        }
      }
    } catch (e) {
      if (mounted && serial == generation && (!quiet || data.isEmpty))
        setState(() => error = errorText(e));
    } finally {
      if (mounted && serial == generation) setState(() => busy = false);
    }
    if (mounted && serial == generation && revalidate)
      await load(
        refresh: true,
        quiet:
            data.containsKey("id") &&
            (data.containsKey("materials") || data.containsKey("sections")),
      );
  }

  @override
  Widget build(BuildContext context) {
    final title = field(data, 'title', widget.title),
        image = field(data, 'imageUrl');
    final vehicle =
        widget.kind == 'terminal' &&
        (data['category'] == 'VEHICLES' || data['isVehicle'] == true);
    final weapon = data['weaponView'] as RecordMap?;
    final curve = (data['falloff'] as List?)
        ?.whereType<num>()
        .map((v) => v.toDouble())
        .toList();
    final hasCurve =
        curve != null && curve.length == 4 && curve.first > 0 && curve.last > 0;
    final combined = weapon != null || hasCurve;
    final modes = [...records(weapon?['modes'])];
    if (modes.isEmpty && hasCurve && data['category'] == 'PERSONAL') {
      final stats = _keyStats(data);
      double number(String key) {
        final row = stats.where((r) => field(r, 'label') == key).firstOrNull;
        return row == null
            ? 0
            : double.tryParse(
                    field(row, 'value').replaceAll(',', '').split(' ').first,
                  ) ??
                  0;
      }

      final rpm = number('射速');
      if (rpm > 0)
        modes.add({
          'kind': 'standard',
          'damage': curve.first,
          'curve': curve,
          'rpm': rpm,
          'reach': math.max(curve.last, number('射程')),
        });
    }
    final visuals = data['visuals'] as RecordMap? ?? const <String, dynamic>{};
    final waitingForCard =
        vehicle && !articleReady && visuals.isEmpty && error == null;
    final related = records(visuals['related']);
    final photos = [
      for (final r in records(visuals['views']))
        if (const {'oblique', 'iso'}.contains(r['angle']) &&
            field(r, 'url').isNotEmpty)
          {...r, 'title': title},
      for (final url
          in (data['images'] as List? ?? const []).whereType<String>().toSet())
        if (url.startsWith('https://') &&
            url != image &&
            !url.contains('/thumb/'))
          <String, dynamic>{'url': url, 'preview': url, 'title': title},
    ];
    return SecondaryPage(
      title: widget.kind == 'missions'
          ? '任务详情'
          : widget.kind == 'blueprints'
          ? '蓝图详情'
          : vehicle
          ? '载具详情'
          : widget.kind == 'terminal'
          ? '物品详情'
          : title,
      back: true,
      actions: saveActions,
      refresh: () => load(refresh: true),
      onHour: () => load(refresh: true, quiet: true),
      slivers: [
        if (widget.kind == 'missions') ...[
          inset(
            _MissionLanguageBar(
              caption: interfaceLabel(context, '任务语言'),
              chinese: missionLanguage ?? chinese ?? true,
              onChanged: (v) {
                setState(() => missionLanguage = v);
                widget.onMissionLanguage?.call(v);
                load();
              },
            ),
            top: 0,
          ),
          inset(
            _MissionText(
              field(data, 'titleMarkup', title),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
          ),
        ],
        if (error != null || (busy && data.isEmpty))
          inset(
            RequestStatus(
              error: error,
              busy: busy,
              empty: data.isEmpty,
              onRetry: load,
            ),
          ),
        if (widget.kind == 'blueprints')
          inset(
            _BlueprintCard(
              title: title,
              subtitle: field(
                data,
                'originalName',
                _blueprintCategory(field(widget.seed, 'subtitle')),
              ),
              photo: field(data, 'photo', field(widget.seed, 'photo')),
              image: image.startsWith('https://')
                  ? image
                  : field(widget.seed, 'imageUrl'),
              duration: (data['craftSeconds'] as num?)?.toInt(),
              detail: true,
            ),
          )
        else if (weapon != null || vehicle)
          inset(
            _CatalogHero(
              title: title,
              original: field(data, 'originalName'),
              image: image,
              weapon: weapon,
              facts: data,
            ),
          )
        else if (widget.kind == 'terminal')
          inset(
            _RecordIdentity(
              title: title,
              original: field(data, 'originalName'),
              rating: field(data, 'rating', field(widget.seed, 'rating')),
              fallbackImage: field(data, 'fallbackImage'),
              size: data['size'] as int?,
              image: image,
              vehicle: vehicle,
            ),
          )
        else if (image.isNotEmpty)
          inset(
            ClipRSuperellipse(
              borderRadius: BorderRadius.circular(20),
              child: networkPhoto(
                image,
                height: 190,
                width: double.infinity,
                fit: BoxFit.contain,
                cacheWidth:
                    (MediaQuery.sizeOf(context).width *
                            MediaQuery.devicePixelRatioOf(context))
                        .round(),
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        if (widget.kind == 'terminal' && data['hasShopTab'] == true)
          inset(
            RefugeSegments(
              value: buying ? 1 : 0,
              labels: const ['基本数据', '获取方式'],
              onChanged: (value) => setState(() => buying = value == 1),
            ),
          ),
        if (waitingForCard)
          inset(
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(child: CupertinoActivityIndicator()),
            ),
          ),
        if (vehicle && !buying && !waitingForCard)
          inset(_VehicleTools({'id': widget.id, ...data})),
        if (vehicle && !buying && visuals.isNotEmpty)
          inset(
            _ShipViews(visuals: visuals, key: ValueKey(widget.id)),
            top: 14,
          ),
        if (widget.kind == 'missions') ...[
          ..._missionTerms(data, overview: true),
          ..._missionObjectives(context, data),
        ],
        if (!buying && combined)
          inset(
            modes.isNotEmpty
                ? _Ballistics(key: ValueKey(data['id']), modes: modes)
                : _WeaponPerformance(
                    data: data,
                    curve: hasCurve ? curve : null,
                  ),
          ),
        if (!buying && widget.kind == 'terminal')
          ..._wikiOverview(context, data, hideStats: combined),
        if (!buying && records(data['skins']).length > 1)
          inset(_PaintStrip(records(data['skins']))),
        if (!buying &&
            widget.kind != 'missions' &&
            field(data, 'description').isNotEmpty)
          inset(
            Padding(
              padding: const EdgeInsets.all(8),
              child: _ExpandableProse(field(data, 'description')),
            ),
          ),
        if (widget.kind == 'blueprints' && data['product'] is RecordMap)
          inset(
            DataGroup(
              children: [
                DataRowItem(
                  '查看成品',
                  value: field(data['product'], 'name'),
                  onTap: () => openPage(
                    context,
                    RecordDetailPage(
                      kind: 'terminal',
                      id: field(data['product'], 'id'),
                      title: field(data['product'], 'name'),
                      seed: data['product'] as RecordMap,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (buying) ...[
          if (records(data['gameOffers']).isNotEmpty)
            inset(_Retail(data, vehicle: vehicle, chinese: chinese ?? true)),
          if (weapon != null &&
              records(data['gameOffers']).isEmpty &&
              field(data, 'lowestPrice').isNotEmpty &&
              records(data['shopSections']).isEmpty &&
              records(
                data['acquisition'],
              ).every((r) => field(r, 'title') != '购买地点'))
            inset(
              DataGroup(
                children: [
                  DataRowItem('游戏内最低价', value: field(data, 'lowestPrice')),
                ],
              ),
            ),
          if (records(data['plans']).isNotEmpty) ...[
            inset(const SectionLabel('制造蓝图')),
            inset(
              DataGroup(
                children: [
                  for (final plan in records(data['plans']))
                    DataRowItem(
                      field(plan, 'name'),
                      leading: _planThumb(plan),
                      onTap: () => openPage(
                        context,
                        RecordDetailPage(
                          kind: 'blueprints',
                          id: field(plan, 'id'),
                          title: field(plan, 'name'),
                          seed: plan,
                        ),
                      ),
                    ),
                ],
              ),
              top: 2,
            ),
          ],
          ..._acquisition(context, [
            ...records(data['shopSections']),
            ...records(data['acquisition']),
          ]),
          if (records(data['plans']).isEmpty &&
              records(data['gameOffers']).isEmpty &&
              records(data['shopSections']).isEmpty &&
              records(data['acquisition']).isEmpty)
            inset(const SectionLabel('暂无获取记录')),
        ] else if (widget.kind == 'missions') ...[
          ..._missionTerms(data, overview: false),
          if (field(data, 'description').isNotEmpty) inset(_MissionBrief(data)),
        ] else if (widget.kind == 'terminal')
          ..._wikiFacts(_catalogFacts(context, data, weapon))
        else if (widget.kind != 'blueprints')
          ...detailSections(data),
        if (records(data['materials']).isNotEmpty) ...[
          inset(_BatchPlan(data, count, (n) => calculate(quantity: n))),
          inset(const SectionLabel('材料品质')),
        ],
        for (final slot in records(data['materials']))
          inset(
            MaterialChoice(
              key: ValueKey(field(slot, 'id')),
              slot: slot,
              choice: materials[field(slot, 'id')],
              onChange: (v) {
                setState(() => materials[field(slot, 'id')] = v);
                calculate();
              },
            ),
          ),
        if (records(data['links']).isNotEmpty)
          inset(SectionLabel(widget.kind == 'missions' ? '制造蓝图' : '任务')),
        if (records(data['links']).isNotEmpty)
          inset(
            DataGroup(
              children: [
                for (final link in records(data['links']))
                  DataRowItem(
                    field(link, 'title'),
                    leading:
                        field(link, 'photo').isNotEmpty ||
                            field(link, 'imageUrl').startsWith('https://')
                        ? _planThumb(link)
                        : null,
                    subtitle: field(link, 'subtitle'),
                    value: field(link, 'chance'),
                    onTap: () => openPage(
                      context,
                      RecordDetailPage(
                        kind: field(link, 'kind'),
                        id: field(link, 'id'),
                        title: field(link, 'title'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (!buying &&
            widget.kind == 'terminal' &&
            (vehicle ? articleReady : photos.isNotEmpty))
          ..._relatedImages(context, photos, vehicle, related),
        if (field(data, 'externalUrl').isNotEmpty)
          inset(
            DataGroup(
              children: [
                DataRowItem(
                  '查看来源',
                  onTap: () async {
                    try {
                      await appCall('app.openUrl', {
                        'url': data['externalUrl'],
                      });
                    } catch (e) {
                      if (context.mounted)
                        await notice(context, '无法打开来源', errorText(e));
                    }
                  },
                ),
              ],
            ),
          ),
      ],
    );
  }
}

List<Widget> _wikiFacts(List<RecordMap> groups, {bool outlets = false}) => [
  for (final group in groups)
    if (records(group['rows']).isNotEmpty) ...[
      inset(SectionLabel(field(group, 'title'))),
      inset(
        _WikiFactGroup(
          rows: records(group['rows']),
          chart: const {'姿态机动', '游戏伤害衰减'}.contains(field(group, 'title')),
          outlets: outlets,
        ),
        top: 2,
      ),
    ],
];

class _WikiFactGroup extends StatelessWidget {
  const _WikiFactGroup({
    required this.rows,
    required this.chart,
    required this.outlets,
  });
  final List<RecordMap> rows;
  final bool chart, outlets;

  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final labels = TextStyle(
      fontSize: 13,
      height: 1.25,
      color: cs.onSurfaceVariant,
    );
    final values = TextStyle(
      fontSize: 16,
      height: 1.28,
      fontWeight: FontWeight.w600,
      color: cs.onSurface,
    );
    final speeds = [
      for (final row in rows)
        double.tryParse(
          field(row, 'value').replaceAll(' °/s', '').replaceAll(',', ''),
        ),
    ];
    final largest = chart
        ? speeds.whereType<double>().fold<double>(0, (a, b) => a > b ? a : b)
        : 0.0;
    return LayoutBuilder(
      builder: (c, box) {
        final scale = MediaQuery.textScalerOf(c).scale(16) / 16;
        final columns = outlets || scale > 1.45 || box.maxWidth < 270
            ? 1
            : box.maxWidth > 560
            ? 3
            : 2;
        return DataGroup(
          children: [
            for (var start = 0; start < rows.length; start += columns)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var col = 0; col < columns; col++) ...[
                      if (col > 0) const SizedBox(width: 14),
                      Expanded(
                        child: start + col >= rows.length
                            ? const SizedBox.shrink()
                            : Semantics(
                                container: true,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    RefugeText(
                                      field(rows[start + col], 'label'),
                                      style: labels,
                                    ),
                                    const SizedBox(height: 2),
                                    RefugeText(
                                      field(rows[start + col], 'value'),
                                      style: values,
                                    ),
                                    if (chart &&
                                        largest > 0 &&
                                        speeds[start + col] != null) ...[
                                      const SizedBox(height: 6),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(3),
                                        child: SizedBox(
                                          height: 4,
                                          child: ColoredBox(
                                            color: cs.surfaceContainerHigh,
                                            child: Align(
                                              alignment: AlignmentDirectional
                                                  .centerStart,
                                              child: MeterEntrance(
                                                child: FractionallySizedBox(
                                                  widthFactor:
                                                      (speeds[start + col]! /
                                                              largest)
                                                          .clamp(0.0, 1.0),
                                                  heightFactor: 1,
                                                  child: ColoredBox(
                                                    color: cs.primary,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

String _blueprintCategory(String name) => switch (name) {
  'ShipWeapons' => '舰载武器',
  'FPSWeapons' => '单兵武器',
  'FPSArmours' => '单兵护甲',
  'Ammo' => '弹药',
  'Components' => '舰船组件',
  _ => name,
};

Widget _planThumb(RecordMap plan) => field(plan, 'photo').isNotEmpty
    ? SizedBox.square(dimension: 44, child: _InventoryPhoto(plan, pixels: 144))
    : _partThumb(field(plan, 'imageUrl'));

class _BlueprintCard extends StatelessWidget {
  const _BlueprintCard({
    required this.title,
    required this.subtitle,
    required this.image,
    required this.photo,
    this.duration,
    this.detail = false,
  });
  final String title, subtitle, image, photo;
  final bool detail;
  final int? duration;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final seconds = duration ?? 0;
    final time = [
      if (seconds >= 3600)
        '${seconds ~/ 3600} ${interfaceLabel(context, '小时')}',
      if (seconds ~/ 60 % 60 > 0)
        '${seconds ~/ 60 % 60} ${interfaceLabel(context, '分钟')}',
      if (seconds % 60 > 0) '${seconds % 60} ${interfaceLabel(context, '秒')}',
    ].join(' ');
    final caption = subtitle.trim();
    final fallback = ColoredBox(
      color: cs.surfaceContainerHigh,
      child: Icon(
        CupertinoIcons.cube_box,
        size: detail ? 32 : 24,
        color: cs.onSurfaceVariant,
      ),
    );
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(detail ? 22 : 18),
      child: ColoredBox(
        color: cs.surfaceContainer,
        child: Padding(
          padding: EdgeInsets.all(detail ? 14 : 10),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
              final side = math.min(
                detail ? 112.0 : 66.0,
                bounds.maxWidth * (detail ? .34 : .23) / scale.clamp(1, 1.4),
              );
              return Row(
                children: [
                  ClipRSuperellipse(
                    borderRadius: BorderRadius.circular(detail ? 16 : 12),
                    child: SizedBox.square(
                      dimension: side,
                      child: photo.isNotEmpty
                          ? _InventoryPhoto({
                              'photo': photo,
                              'imageUrl': image,
                            }, pixels: detail ? 440 : 240)
                          : image.startsWith('https://')
                          ? networkPhoto(
                              image,
                              fit: BoxFit.contain,
                              // One decoded image is shared between the row and the detail page.
                              cacheWidth:
                                  (112 * MediaQuery.devicePixelRatioOf(context))
                                      .ceil(),
                              placeholder: fallback,
                              errorBuilder: (_, _, _) => fallback,
                            )
                          : fallback,
                    ),
                  ),
                  SizedBox(width: detail ? 14 : 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RefugeText(
                          title,
                          style: TextStyle(
                            color: cs.onSurface,
                            fontSize: detail ? 21 : 16,
                            height: 1.24,
                            fontWeight: detail
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                        if (caption.isNotEmpty &&
                            caption != title &&
                            caption != 'null') ...[
                          const SizedBox(height: 4),
                          RefugeText(
                            caption,
                            style: TextStyle(
                              color: cs.onSurfaceVariant,
                              fontSize: 14,
                              height: 1.25,
                            ),
                          ),
                        ],
                        if (time.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Icon(
                                CupertinoIcons.timer,
                                size: 17,
                                color: cs.primary,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Wrap(
                                  spacing: 6,
                                  runSpacing: 3,
                                  children: [
                                    RefugeText(
                                      '制造时间',
                                      style: TextStyle(
                                        color: cs.onSurfaceVariant,
                                        fontSize: 13,
                                      ),
                                    ),
                                    RefugeText(
                                      time,
                                      style: TextStyle(
                                        color: cs.onSurface,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!detail) ...[
                    const SizedBox(width: 8),
                    Icon(
                      CupertinoIcons.chevron_right,
                      color: cs.onSurfaceVariant,
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _RecordIdentity extends StatelessWidget {
  const _RecordIdentity({
    required this.title,
    required this.original,
    required this.image,
    required this.vehicle,
    required this.rating,
    this.fallbackImage,
    this.size,
  });
  final int? size;
  final String title, original, image, rating;
  final String? fallbackImage;
  final bool vehicle;

  @override
  Widget build(BuildContext context) {
    final colors = prism.Theme.of(context).colorScheme;
    final identity = Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RefugeText(
            title,
            style: TextStyle(
              fontSize: vehicle ? 24 : 20,
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
            ),
          ),
          if (original.isNotEmpty && original != title) ...[
            const SizedBox(height: 4),
            RefugeText(
              original,
              style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant),
            ),
          ],
          if (rating.isNotEmpty) ...[
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EquipmentMark(rating),
                  if (size != null) ...[
                    const SizedBox(width: 8),
                    RefugeText(
                      'S$size',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(18),
      child: ColoredBox(
        color: colors.surfaceContainer,
        child: LayoutBuilder(
          builder: (c, constraints) {
            if (image.isEmpty) return identity;
            // RefugeNext vehicle_detail_page: on phones the image spans the page.
            final stacked = vehicle && constraints.maxWidth < 500;
            final width = stacked
                ? constraints.maxWidth
                : vehicle
                ? constraints.maxWidth * .45
                : 92.0;
            final height = stacked
                ? width * 9 / 16
                : vehicle
                ? width * 2 / 3
                : width;
            final picture = GestureDetector(
              onTap: () => _viewPhoto(context, {
                'url': image,
                'preview': image,
                'title': title,
              }),
              child: networkPhoto(
                image,
                fallbackUrl: fallbackImage,
                width: width,
                height: height,
                fit: vehicle ? BoxFit.cover : BoxFit.contain,
                cacheWidth: (width * MediaQuery.devicePixelRatioOf(c)).ceil(),
                placeholder: SizedBox(
                  width: width,
                  height: height,
                  child: const Center(child: CupertinoActivityIndicator()),
                ),
                errorBuilder: (_, _, _) => SizedBox(
                  width: width,
                  height: height,
                  child: Icon(
                    vehicle ? CupertinoIcons.airplane : CupertinoIcons.cube_box,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            );
            return stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [picture, identity],
                  )
                : Row(
                    children: [
                      picture,
                      Expanded(child: identity),
                    ],
                  );
          },
        ),
      ),
    );
  }
}

class MaterialChoice extends StatefulWidget {
  const MaterialChoice({
    super.key,
    required this.slot,
    required this.choice,
    required this.onChange,
  });
  final RecordMap slot;
  final RecordMap? choice;
  final ValueChanged<RecordMap> onChange;
  @override
  State<MaterialChoice> createState() => _MaterialChoiceState();
}

class _MaterialChoiceState extends State<MaterialChoice> {
  double? editing;
  double _minimum(RecordMap option) =>
      (option['minQuality'] as num? ?? 0).toDouble().clamp(0, 1000);

  @override
  Widget build(BuildContext context) {
    final options = records(widget.slot['options']);
    if (options.isEmpty) return const SizedBox.shrink();
    final selected = options.firstWhere(
      (o) => o['id'] == (widget.choice?['option'] ?? widget.slot['selected']),
      orElse: () => options.first,
    );
    final min = _minimum(selected);
    final grades =
        (selected['grades'] as List?)?.whereType<int>().toList() ??
        const <int>[];
    final value =
        (editing ?? (widget.choice?['quality'] as num? ?? 500).toDouble())
            .clamp(min, 1000.0);
    final cs = prism.Theme.of(context).colorScheme;
    final slot = field(widget.slot, 'label');
    final material = field(selected, 'name', slot);
    final stats = records(widget.slot['rows']);
    final quantities = stats.where((r) => r['label'] == '数量');
    final modifiers = stats.where((r) => r['label'] != '数量');
    final labelStyle = TextStyle(
      color: cs.onSurfaceVariant,
      fontSize: 13,
      height: 1.24,
    );
    final amountStyle = TextStyle(
      color: cs.onSurface,
      fontSize: 16,
      fontWeight: FontWeight.w600,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );

    final heading = Row(
      children: [
        if (field(selected, 'code').isNotEmpty) ...[
          _OreCode(selected),
          const SizedBox(width: 11),
        ] else if (field(selected, 'imageUrl').startsWith('https://')) ...[
          _partThumb(field(selected, 'imageUrl'), size: 42),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (slot.isNotEmpty && slot != material) ...[
                RefugeText(slot, style: labelStyle),
                const SizedBox(height: 3),
              ],
              Row(
                children: [
                  Flexible(
                    child: RefugeText(
                      material,
                      style: amountStyle.copyWith(fontSize: 17),
                    ),
                  ),
                  if (options.length > 1) ...[
                    const SizedBox(width: 6),
                    Icon(
                      CupertinoIcons.chevron_up_chevron_down,
                      size: 15,
                      color: cs.primary,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        for (final row in quantities) ...[
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .35,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                RefugeText('数量', style: labelStyle),
                const SizedBox(height: 3),
                RefugeText(
                  field(row, 'value'),
                  style: amountStyle,
                  textAlign: TextAlign.end,
                ),
              ],
            ),
          ),
        ],
      ],
    );

    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(18),
      child: ColoredBox(
        color: cs.surfaceContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (options.length < 2)
                heading
              else
                CupertinoButton(
                  minimumSize: const Size(48, 48),
                  padding: EdgeInsets.zero,
                  onPressed: () async {
                    final result = await chooseItem(
                      context,
                      '选择材料',
                      options,
                      field(selected, 'id'),
                    );
                    if (result == null || !mounted || result == selected['id'])
                      return;
                    final next = options.firstWhere((o) => o['id'] == result);
                    widget.onChange({
                      'option': result,
                      'quality': value.clamp(_minimum(next), 1000).round(),
                    });
                  },
                  child: heading,
                ),
              const SizedBox(height: 12),
              SizedBox(
                height: 1 / MediaQuery.devicePixelRatioOf(context),
                child: ColoredBox(color: cs.outlineVariant),
              ),
              const SizedBox(height: 10),
              OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                spacing: 8,
                overflowSpacing: 4,
                children: [
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      RefugeText(
                        '品质',
                        style: labelStyle.copyWith(fontSize: 14),
                      ),
                      RefugeText(
                        value.round().toString(),
                        style: amountStyle.copyWith(color: cs.primary),
                      ),
                    ],
                  ),
                  if (grades.isNotEmpty)
                    _FilterButton('矿物档位', () async {
                      final chosen = await _pick(context, '选择矿物品质', {
                        for (final grade in grades) '$grade': '$grade',
                      }, value.round().toString());
                      if (!mounted || chosen == null) return;
                      widget.onChange({
                        'option': selected['id'],
                        'quality': int.parse(chosen),
                      });
                    }, maxWidth: 135),
                  if (min > 1 && min < 1000)
                    RefugeText(
                      "${interfaceLabel(context, '最低品质')} ${min.round()}",
                      style: labelStyle,
                    ),
                ],
              ),
              if (min < 1000)
                Semantics(
                  label:
                      "${interfaceLabel(context, slot)} ${interfaceLabel(context, '品质')}",
                  child: prism.Slider(
                    liquid: prism.LiquidGlassScope.of(context),
                    min: min,
                    max: 1000,
                    value: value,
                    onChanged: (v) => setState(() => editing = v),
                    onChangeEnd: (v) {
                      setState(() => editing = null);
                      widget.onChange({
                        'option': selected['id'],
                        'quality': v.round(),
                      });
                    },
                  ),
                ),
              for (final stat in modifiers)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: OverflowBar(
                    alignment: MainAxisAlignment.spaceBetween,
                    overflowAlignment: OverflowBarAlignment.end,
                    spacing: 12,
                    overflowSpacing: 3,
                    children: [
                      RefugeText(
                        field(stat, 'label'),
                        style: labelStyle.copyWith(fontSize: 14),
                      ),
                      RefugeText(
                        field(stat, 'value'),
                        style: amountStyle.copyWith(fontSize: 14),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
