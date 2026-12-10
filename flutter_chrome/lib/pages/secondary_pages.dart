import '../interface_language.dart';
import 'dart:async';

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
import '../page_header.dart';
import '../refuge_preferences.dart';
import '../root_tab_actions.dart';
import 'secondary_components.dart';
import 'secondary_data.dart';
import 'secondary_loadout.dart';

export 'secondary_account.dart' show ProfilePage, SettingsPage, ToolsPage;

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
  late String category = widget.initialCategory;
  late String query = widget.initialQuery;
  bool descending = false;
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
    final next = RefugePreferences.of(context).values['translation'];
    if (chinese != next) {
      final first = chinese == null;
      chinese = next;
      _select(revalidate: first);
    }
  }

  Future<void> _select({bool revalidate = false}) => catalog.select({
    if (wiki) 'category': category,
    if (!wiki) 'kind': widget.kind,
    'query': query,
    'descending': descending,
    'filters': {...filters},
    'chinese': widget.kind == 'missions' ? missionChinese : chinese,
  }, revalidate: revalidate);
  void search(String value) {
    query = value;
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 200), _select);
  }

  @override
  void dispose() {
    debounce?.cancel();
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
              : [('rewardSort', '按报酬排序')])
        PageMenuItem(
          label: label,
          checked: filters[key] == true,
          onPressed: () {
            filters[key] = filters[key] != true;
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
    final key = await chooseItem(context, '筛选', [
      for (final facet in facets) {'id': facet['id'], 'name': facet['label']},
    ], null);
    if (!mounted || key == null) return;
    final facet = facets.firstWhere((v) => v['id'] == key);
    final value = await chooseItem(context, field(facet, 'label'), [
      {'id': '', 'name': '全部'},
      ...records(facet['values']),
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
    listenable: catalog,
    builder: (context, _) {
      final source = [
        field(catalog.metadata, 'source'),
        field(catalog.metadata, 'version'),
      ].where((s) => s.isNotEmpty).join('  ');
      final page = SecondaryPage(
        title: _titles[widget.kind]!,
        root: widget.root,
        back: !widget.root,
        searchLabel: wiki ? '搜索终端' : '搜索${_titles[widget.kind]}',
        onQuery: search,
        menu: wiki ? const [] : options,
        refresh: catalog.refresh,
        slivers: [
          if (wiki) ...[
            inset(
              LayoutBuilder(
                builder: (context, c) {
                  final boxes = [
                    (
                      '改船',
                      RefugeGlyphs.loadout,
                      () => openPage(context, const LoadoutPage()),
                    ),
                    (
                      '制造蓝图',
                      RefugeGlyphs.tools,
                      () => openPage(
                        context,
                        const TerminalPage(kind: 'blueprints', root: false),
                      ),
                    ),
                    (
                      '任务数据库',
                      RefugeGlyphs.terminal,
                      () => openPage(
                        context,
                        const TerminalPage(kind: 'missions', root: false),
                      ),
                    ),
                  ];
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, box) in boxes.indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: prism.Card(
                            onPressed: box.$3,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 14,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                GlyphIcon(
                                  box.$2,
                                  color: prism.Theme.of(
                                    context,
                                  ).colorScheme.primary,
                                ),
                                const SizedBox(height: 8),
                                RefugeText(
                                  box.$1,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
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
                    _select();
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
                          descending ? RefugeGlyphs.down : RefugeGlyphs.up,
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
                  if (missionChinese && catalog.metadata['hasChinese'] == false)
                    '中文包未载入',
                ].join('  '),
                chinese: missionChinese,
                onChanged: setMissionLanguage,
              ),
              top: 0,
              bottom: 6,
            )
          else if (!wiki && source.isNotEmpty)
            inset(SectionLabel(source)),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: wiki ? 24 : 16),
            sliver: SliverList.builder(
              itemCount: catalog.rows.length,
              itemBuilder: (context, index) {
                final r = catalog.rows[index],
                    name = field(r, 'name', field(r, 'title'));
                final metadata = [
                  field(r, 'manufacturer'),
                  field(r, 'subtitle'),
                  if (r['tags'] is List)
                    (r['tags'] as List).take(3).join('  '),
                ].where((s) => s.isNotEmpty).join('  ');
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
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceContainer,
                      borderRadius: BorderRadius.vertical(
                        top: index == 0
                            ? const Radius.circular(16)
                            : Radius.zero,
                        bottom: index == catalog.rows.length - 1
                            ? const Radius.circular(16)
                            : Radius.zero,
                      ),
                    ),
                    child: CupertinoButton(
                      onPressed: openRecord,
                      padding: const EdgeInsets.only(left: 13, right: 12),
                      minimumSize: const Size.fromHeight(48),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        decoration: BoxDecoration(
                          border: index == catalog.rows.length - 1
                              ? null
                              : Border(
                                  bottom: BorderSide(
                                    color: colors.outlineVariant,
                                    width:
                                        1 /
                                        MediaQuery.devicePixelRatioOf(context),
                                  ),
                                ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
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
                                    ].where((s) => s.isNotEmpty).join('  '),
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 1.15,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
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
                  padding: const EdgeInsets.only(bottom: 4),
                  child: DataGroup(
                    children: [
                      DataRowItem(
                        name,
                        subtitle: metadata,
                        leading: image.isEmpty
                            ? null
                            : ClipRSuperellipse(
                                borderRadius: BorderRadius.circular(9),
                                child: networkPhoto(
                                  image,
                                  width: 54,
                                  height: 54,
                                  fit: BoxFit.contain,
                                  cacheWidth:
                                      (54 *
                                              MediaQuery.devicePixelRatioOf(
                                                context,
                                              ))
                                          .round(),
                                  errorBuilder: (_, _, _) =>
                                      const SizedBox(width: 54, height: 54),
                                ),
                              ),
                        onTap: openRecord,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          if (catalog.hasMore)
            inset(
              CupertinoButton(
                onPressed: catalog.busy ? null : catalog.next,
                child: RefugeText('加载更多（${catalog.rows.length} / ${catalog.total}）'),
              ),
            ),
        ],
      );
      return widget.root
          ? RootTabActions(onRefresh: catalog.refresh, child: page)
          : page;
    },
  );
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
    final fallback = Image.asset(
      'assets/hangar/ship_placeholder.png',
      fit: BoxFit.cover,
    );
    final manufacturer = field(record, 'manufacturer');
    final tags = (record['tags'] as List?)?.take(3).join(' / ') ?? '';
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
                        child: image.isEmpty
                            ? fallback
                            : networkPhoto(
                                image,
                                fit: BoxFit.cover,
                                placeholder: fallback,
                                cacheWidth:
                                    (92 *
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
                                    field(record, 'value'),
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                RefugeText(
                                  field(record, 'usd'),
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
  const _MissionText(this.text, {required this.style});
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
    return Text.rich(TextSpan(children: spans), style: style);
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

class _RecordDetailPageState extends State<RecordDetailPage> {
  late RecordMap data = widget.seed;
  final materials = <String, RecordMap>{};
  String? error;
  bool busy = false;
  int generation = 0;
  bool? chinese;
  late bool? missionLanguage = widget.missionChinese;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = RefugePreferences.of(context).values['translation'];
    if (next != chinese) {
      chinese = next;
      load(revalidate: true);
    }
  }

  Future<void> load({bool refresh = false, bool revalidate = false}) async {
    final serial = ++generation;
    setState(() {
      busy = data.isEmpty;
      error = null;
    });
    try {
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
        },
      );
      if (mounted && serial == generation)
        setState(() => data = {...widget.seed, ...value});
    } catch (e) {
      if (mounted && serial == generation) setState(() => error = errorText(e));
    } finally {
      if (mounted && serial == generation) setState(() => busy = false);
    }
    if (mounted && serial == generation && revalidate)
      await load(refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    final title = field(data, 'title', widget.title),
        image = field(data, 'imageUrl');
    return SecondaryPage(
      title: widget.kind == 'missions'
          ? '任务详情'
          : widget.kind == 'blueprints'
          ? '蓝图详情'
          : widget.kind == 'terminal'
          ? '物品详情'
          : title,
      back: true,
      refresh: () => load(refresh: true),
      slivers: [
        if (widget.kind == 'missions') ...[
          inset(
            _MissionLanguageBar(
              caption: field(data, 'version'),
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
        inset(RequestStatus(error: error, busy: busy, onRetry: load)),
        if (widget.kind == 'blueprints' || widget.kind == 'terminal')
          inset(
            ClipRSuperellipse(
              borderRadius: BorderRadius.circular(18),
              child: ColoredBox(
                color: prism.Theme.of(context).colorScheme.surfaceContainer,
                child: Row(
                  children: [
                    if (image.isNotEmpty)
                      networkPhoto(
                        image,
                        width: 92,
                        height: 92,
                        fit: BoxFit.cover,
                        cacheWidth:
                            (92 * MediaQuery.devicePixelRatioOf(context))
                                .ceil(),
                        errorBuilder: (_, _, _) => const SizedBox(
                          width: 92,
                          height: 92,
                          child: Icon(CupertinoIcons.cube_box),
                        ),
                      ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            RefugeText(
                              title,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (field(data, 'originalName').isNotEmpty &&
                                field(data, 'originalName') != title)
                              RefugeText(
                                field(data, 'originalName'),
                                style: TextStyle(
                                  fontSize: 14,
                                  color: prism.Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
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
        if (field(data, 'description').isNotEmpty)
          inset(
            Padding(
              padding: const EdgeInsets.all(8),
              child: widget.kind == 'missions'
                  ? _MissionText(
                      field(
                        data,
                        'descriptionMarkup',
                        field(data, 'description'),
                      ),
                      style: const TextStyle(fontSize: 16, height: 1.40),
                    )
                  : RefugeText(
                      field(data, 'description'),
                      style: const TextStyle(height: 1.45),
                    ),
            ),
          ),
        if (widget.kind == 'terminal' &&
            (data['category'] == 'VEHICLES' || data['isVehicle'] == true))
          inset(
            DataGroup(
              children: [
                DataRowItem(
                  '改船',
                  onTap: () => openPage(
                    context,
                    LoadoutPage(
                      initialShip: field(data, 'className', widget.id),
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (widget.kind == 'terminal' &&
            data['category'] != 'VEHICLES' &&
            field(data, 'originalName').isNotEmpty)
          inset(
            DataGroup(
              children: [
                DataRowItem(
                  '查询制造蓝图',
                  onTap: () => openPage(
                    context,
                    TerminalPage(
                      kind: 'blueprints',
                      root: false,
                      initialQuery: field(data, 'originalName'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ...detailSections(data),
        if (field(data, 'finderUrl').isNotEmpty)
          inset(DataGroup(children: [
            DataRowItem('Erkul Finder', onTap: () async {
              try {
                await appCall('app.openUrl', {'url': data['finderUrl']});
              } catch (e) {
                if (context.mounted) await notice(context, '无法打开链接', errorText(e));
              }
            }),
          ])),
        for (final slot in records(data['materials']))
          inset(
            MaterialChoice(
              key: ValueKey(field(slot, 'id')),
              slot: slot,
              choice: materials[field(slot, 'id')],
              onChange: (v) {
                materials[field(slot, 'id')] = v;
                load();
              },
            ),
          ),
        if (records(data['links']).isNotEmpty)
          inset(
            DataGroup(
              children: [
                for (final link in records(data['links']))
                  DataRowItem(
                    field(link, 'title'),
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
  @override
  Widget build(BuildContext context) {
    final options = records(widget.slot['options']);
    if (options.isEmpty) return const SizedBox.shrink();
    final selected = options.firstWhere(
      (o) => o['id'] == widget.choice?['option'],
      orElse: () => options.first,
    );
    final min = (selected['minQuality'] as num? ?? 0).toDouble().clamp(
      0.0,
      1000.0,
    );
    final value =
        (editing ?? (widget.choice?['quality'] as num? ?? 500).toDouble())
            .clamp(min, 1000.0);
    return DataGroup(
      children: [
        DataRowItem(
          field(widget.slot, 'label'),
          value: field(selected, 'name'),
          onTap: () async {
            final result = await chooseItem(
              context,
              '选择材料',
              options,
              field(selected, 'id'),
            );
            if (result != null && mounted)
              widget.onChange({'option': result, 'quality': value.round()});
          },
        ),
        for (final stat in records(widget.slot['rows']))
          DataRowItem(field(stat, 'label'), value: field(stat, 'value')),
        DataRowItem('品质', value: value.round().toString()),
        if (min < 1000)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Semantics(
              label: '${field(widget.slot, 'label')}品质',
              child: prism.Slider(
                liquid: true,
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
          ),
      ],
    );
  }
}
