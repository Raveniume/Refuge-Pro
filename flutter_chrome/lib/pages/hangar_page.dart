import '../catalog_query.dart';
import '../session_notice.dart';
import '../interface_language.dart';
import '../refuge_dialogs.dart';
import 'dart:async';
// This SDK still ships the Cupertino widgets used throughout this module.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/services.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:prism_ui/icons/icons.dart' show Glyph, GlyphIcon;
import '../refuge_glyphs.dart';
import '../app_api.dart';
import '../account_avatar.dart';
import '../catalog_controls.dart';
import '../network_photo.dart';
import '../page_header.dart';
import '../refuge_preferences.dart';
import '../root_tab_actions.dart';
import 'secondary_pages.dart' show RecordDetailPage;

part 'hangar_detail.dart';
part 'hangar_reclaim.dart';
part 'hangar_fleet.dart';
part 'hangar_planner.dart';
part 'hangar_logs.dart';

typedef _Row = Map<String, dynamic>;
List<_Row> _rows(dynamic v) => v is List<_Row>
    ? v
    : v is List
    ? v.whereType<_Row>().toList(growable: false)
    : const [];
String _s(dynamic v, [String fallback = '—']) =>
    v == null || v == '' ? fallback : v.toString();
double _price(dynamic v) =>
    double.tryParse(_s(v, '').replaceAll(RegExp(r'[^\d.-]'), '')) ?? 0;
String _usd(dynamic cents) =>
    '\$${((cents as num? ?? 0) / 100).toStringAsFixed(2)}';
String _error(Object e) =>
    e is PlatformException ? (e.message ?? '无法完成操作') : '无法加载，请重试';
Color _surface(BuildContext c) =>
    prism.Theme.of(c).colorScheme.surfaceContainer;
Color _text(BuildContext c) => prism.Theme.of(c).colorScheme.onSurface;
Color _sub(BuildContext c) => prism.Theme.of(c).colorScheme.onSurfaceVariant;
Color _accent(BuildContext c) => prism.Theme.of(c).colorScheme.primary;
Widget _title(String value) => Padding(
  padding: const EdgeInsets.fromLTRB(2, 16, 2, 7),
  child: RefugeText(
    value,
    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
  ),
);
Widget _muted(BuildContext c, String value) =>
    RefugeText(value, style: TextStyle(color: _sub(c), fontSize: 14));
Widget _group(BuildContext c, List<Widget> rows) => ClipRRect(
  borderRadius: BorderRadius.circular(16),
  child: ColoredBox(
    color: _surface(c),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, row) in rows.indexed) ...[if (i > 0) _line(c), row],
      ],
    ),
  ),
);
Widget _line(BuildContext c, {double inset = 15}) => Padding(
  padding: EdgeInsets.only(left: inset),
  child: Container(
    height: 1 / MediaQuery.devicePixelRatioOf(c),
    color: CupertinoColors.separator.resolveFrom(c),
  ),
);
Widget _image(
  BuildContext c,
  dynamic url, {
  double side = 46,
  double? height,
  bool m80 = false,
}) {
  final px = (side * MediaQuery.devicePixelRatioOf(c)).ceil();
  final fallback = m80
      ? Image.asset(
          'assets/hangar/m80_hero.jpg',
          fit: BoxFit.cover,
          cacheWidth: px,
          excludeFromSemantics: true,
        )
      : const PhotoLoading(pending: false);
  return ClipRSuperellipse(
    borderRadius: BorderRadius.circular(12),
    child: SizedBox(
      width: side,
      height: height ?? side,
      child: url is String && url.startsWith('https://')
          ? networkPhoto(
              url,
              fit: BoxFit.cover,
              cacheWidth: px,
              placeholder: const PhotoLoading(),
              errorBuilder: (_, _, _) => fallback,
            )
          : fallback,
    ),
  );
}

Widget _tile(
  BuildContext c,
  String title, {
  String? subtitle,
  Widget? leading,
  Widget? trailing,
  VoidCallback? tap,
  bool? selected,
}) {
  final row = Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    child: Row(
      children: [
        if (leading != null) ...[leading, const SizedBox(width: 11)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RefugeText(
                title,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: _text(c),
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty) _muted(c, subtitle),
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          trailing,
        ] else if (selected == true)
          Icon(CupertinoIcons.check_mark, color: _accent(c), size: 19)
        else if (tap != null && selected == null)
          Icon(CupertinoIcons.chevron_right, color: _sub(c), size: 14),
      ],
    ),
  );
  return Semantics(
    selected: selected,
    child: tap == null
        ? row
        : CupertinoButton(
            padding: EdgeInsets.zero,
            alignment: Alignment.centerLeft,
            onPressed: tap,
            child: row,
          ),
  );
}

Widget _pill(
  BuildContext c,
  String title,
  VoidCallback? tap, {
  IconData? icon,
}) => CupertinoButton(
  color: CupertinoColors.tertiarySystemFill.resolveFrom(c),
  borderRadius: BorderRadius.circular(24),
  padding: const EdgeInsets.symmetric(horizontal: 13),
  onPressed: tap,
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (icon != null) ...[
        Icon(icon, size: 18, color: _accent(c)),
        const SizedBox(width: 5),
      ],
      RefugeText(
        title,
        style: TextStyle(
          color: _accent(c),
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  ),
);
// The scroll edge must fade into the same surface that paints the sheet.
Color _hangarSheetColor(BuildContext c, Widget page) {
  final theme = prism.Theme.of(c);
  if (page is _Detail && theme.brightness == Brightness.dark) {
    return const Color(0xff2c2c2e);
  }
  return prism.SurfaceLevel.page.colorOf(theme.colorScheme);
}

Future<T?> _showHangarSheet<T>(BuildContext c, Widget page) =>
    prism.showSheet<T>(
      context: c,
      props: prism.SheetProps(
        detents: const [.86, 1],
        backgroundColor: _hangarSheetColor(c, page),
      ),
      builder: (context) =>
          SizedBox(height: MediaQuery.sizeOf(context).height, child: page),
    );

Widget _panel(BuildContext c, String title, Widget body, {Widget? trailing}) =>
    RefugeSheetPanel(
      title: title,
      body: body,
      trailing: trailing,
      edgeColor: prism.SurfaceLevel.page.colorOf(prism.Theme.of(c).colorScheme),
    );

Future<T?> _push<T>(BuildContext c, Widget page) =>
    Navigator.of(c).push<T>(prism.CardPageRoute<T>(builder: (_) => page));
Widget _screen(
  BuildContext c,
  String title,
  Widget body, {
  Widget? trailing,
  Color? background,
}) => CupertinoPageScaffold(
  backgroundColor: background,
  child: SafeArea(
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: RefugePageHeader(
                title: title,
                leading: CupertinoButton(
                  padding: EdgeInsets.zero,
                  child: const Icon(
                    CupertinoIcons.chevron_back,
                    semanticLabel: '返回',
                  ),
                  onPressed: () => Navigator.maybePop(c),
                ),
              ),
            ),
            if (trailing != null) trailing,
          ],
        ),
        Expanded(child: body),
      ],
    ),
  ),
);
Future<void> _notice(BuildContext c, String text) =>
    refugeNotice(c, '机库', text);
const _confirm = refugeConfirm;
Future<T?> _choose<T>(
  BuildContext c,
  String title,
  Map<T, String> options,
  T? selected,
) => refugeChoice(c, title, options, selected);

class HangarPage extends StatefulWidget {
  const HangarPage({super.key, this.refreshOnOpen = false});
  final bool refreshOnOpen;
  @override
  State<HangarPage> createState() => _HangarPageState();
}

class _HangarPageState extends State<HangarPage>
    with prism.ArrivalCacheExtentMixin<HangarPage> {
  int tab = 0, sort = 0;
  bool? language;
  bool get translated => language ?? true;
  int languageRevision = 0;
  int dictionaryVersion = 0;
  final cacheRequests = <int, int>{};
  String query = '';
  _Row inventory = {};
  List<_Row> buybacks = [];
  final Set<String> filters = {};
  final Set<Key> expanded = {};
  _Row? lastInventory;
  List<_Row> visible = [];
  Set<String> lastFilters = {};
  String lastQuery = '';
  int lastSort = -1;
  final Map<int, Future<void>> loads = {};
  final Map<int, Future<void>> refreshes = {};
  final Set<int> visited = {0};
  final Set<int> ready = {};
  final Set<int> knownCounts = {};
  final Map<int, ({String message, bool requiresLogin})> failures = {};
  final planner = GlobalKey<_PlannerState>();
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final preferences = context
        .dependOnInheritedWidgetOfExactType<RefugePreferences>();
    final next = preferences?.values['translation'] ?? true;
    final version = preferences?.dictionaryVersion ?? 0;
    if (language == next && dictionaryVersion == version) return;
    dictionaryVersion = version;
    final first = language == null;
    language = next;
    languageRevision++;
    if (first) {
      unawaited(_load(0, force: widget.refreshOnOpen));
    } else {
      for (final section in visited.where((s) => s != 2)) {
        unawaited(_displayCached(section));
      }
    }
  }

  Future<void> _load(int section, {bool force = false}) {
    final refresh = refreshes[section];
    if (refresh != null) return refresh;
    if (force) {
      return refreshes[section] = _refreshAfterLoad(section).whenComplete(() {
        refreshes.remove(section);
      });
    }
    return loads[section] ??= _read(section, false).whenComplete(() {
      loads.remove(section);
    });
  }

  Future<void> _refreshAfterLoad(int section) async {
    final pending = loads[section];
    if (pending != null) await pending;
    if (mounted) await _read(section, true);
  }

  String _listMethod(int section) =>
      section == 1 ? 'hangar.buyback' : 'hangar.list';

  void _apply(int section, _Row value) {
    knownCounts.add(section);
    if (section == 1) {
      buybacks = _rows(value['items']);
    } else {
      inventory = value;
    }
  }

  Future<void> _displayCached(int section, {bool allowEmpty = false}) async {
    final request = (cacheRequests[section] ?? 0) + 1;
    cacheRequests[section] = request;
    try {
      final value = await appMap(_listMethod(section), {
        'cacheOnly': true,
        'translate': translated,
      });
      if (!mounted || cacheRequests[section] != request) return;
      if (!allowEmpty &&
          _rows(value[section == 1 ? 'items' : 'groups']).isEmpty)
        return;
      if (allowEmpty &&
          (value['account'] != inventory['account'] ||
              value['groups'] is! List))
        return;
      setState(() {
        _apply(section, value);
        ready.add(section);
      });
      if (section == 0) markFirstContentReady();
    } catch (_) {
      // Retain the visible snapshot while the repository refresh runs.
    }
  }

  Future<void> _read(int section, bool force) async {
    if (!ready.contains(section)) await _displayCached(section);
    if (!mounted) return;
    final revision = languageRevision;
    try {
      final value = await appMap(_listMethod(section), {
        'cacheOnly': false,
        'refresh': force,
        'translate': translated,
      });
      if (!mounted) return;
      if (section == 0)
        const SessionReadStatus(expired: false).dispatch(context);
      final empty = _rows(value[section == 1 ? 'items' : 'groups']).isEmpty;
      if (revision == languageRevision || empty) {
        cacheRequests[section] = (cacheRequests[section] ?? 0) + 1;
        setState(() => _apply(section, value));
      } else {
        // The request already updated the native snapshot. Map that snapshot
        // into the language now on screen without a second network request.
        await _displayCached(section);
      }
      if (mounted)
        setState(() {
          ready.add(section);
          failures.remove(section);
        });
    } catch (e) {
      if (mounted &&
          e is PlatformException &&
          e.code == 'rsi_session_expired') {
        const SessionReadStatus(expired: true).dispatch(context);
      }
      if (mounted)
        setState(() {
          ready.add(section);
          failures[section] = (
            message: _error(e),
            requiresLogin:
                e is PlatformException && e.code == 'rsi_session_expired',
          );
        });
    }
    if (mounted && section == 0) markFirstContentReady();
  }

  Future<void> _afterPledge() async {
    // Apply the confirmed snapshot even when the last item left the hangar.
    // A slow inventory refresh should not leave a stale exchange button.
    await _displayCached(0, allowEmpty: true);
    if (mounted) await _refresh();
  }

  Future<void> _refresh() async {
    final section = tab;
    await _load(section == 1 ? 1 : 0, force: true);
    if (mounted && section == 2) await planner.currentState?._catalog();
  }

  List<_Row> _visibleGroups(List<_Row> groups) {
    if (identical(inventory, lastInventory) &&
        query == lastQuery &&
        sort == lastSort &&
        setEquals(filters, lastFilters))
      return visible;
    final shown = <_Row>[];
    for (final g in groups) {
      final all = _rows(g['members']);
      final members = all.where(_matches).toList();
      if (members.isEmpty) continue;
      members.sort(_compare);
      final ids = all
          .map((r) => r['id'])
          .whereType<int>()
          .where((id) => id > 0);
      shown.add({
        ...g,
        'listKey': ids.isEmpty
            ? ObjectKey(g)
            : ValueKey('pledge/${ids.reduce((a, b) => a < b ? a : b)}'),
        'members': members,
        'quantity': members.length == all.length
            ? g['quantity']
            : members.length,
      });
    }
    shown.sort(
      (a, b) => _compare(
        (a['members'] as List<_Row>).first,
        (b['members'] as List<_Row>).first,
      ),
    );
    lastInventory = inventory;
    lastQuery = query;
    lastSort = sort;
    lastFilters = Set.of(filters);
    return visible = shown;
  }

  @override
  Widget build(BuildContext c) {
    final groups = _rows(inventory['groups']);
    final initial = !ready.contains(tab);
    final failure = failures[tab];
    final heroes = _rows(inventory['heroes']);
    final shown = _visibleGroups(groups);
    final results = tab == 1
        ? buybacks.where(_query).toList(growable: false)
        : const <_Row>[];
    final listName = tab == 1 ? '回购清单' : '机库清单';
    final listTitle = knownCounts.contains(tab)
        ? '$listName  ${(tab == 1 ? results : shown).fold<int>(0, (sum, row) => sum + (row['quantity'] as int))} 件'
        : listName;
    final keys = tab == 0
        ? shown.map((r) => r['listKey'] as Key).toList()
        : results
              .map(
                (r) => r['id'] == null
                    ? ObjectKey(r)
                    : ValueKey('buyback/${r['id']}'),
              )
              .toList();
    final positions = {for (final (i, key) in keys.indexed) key: i};
    return RootTabActions(
      onRefresh: _refresh,
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          // The pinned header already fades the content behind its controls.
          scrollBehavior: ScrollConfiguration.of(c).copyWith(overscroll: false),
          scrollCacheExtent: arrivalCacheExtent,
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            RefugePinnedHeader(
              color: prism.Theme.of(c).scaffoldBackgroundColor,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RefugePageHeader(
                    title: '我的机库',
                    rootPage: true,
                    searchLabel: '搜索机库',
                    onQuery: (v) => setState(() => query = v),
                    leading: const RefugeAccountAvatar(),
                    actions: [
                      PageAction(
                        label: '机库日志',
                        icon: 'log',
                        onPressed: () =>
                            _showHangarSheet(c, const _PledgeLogPage()),
                      ),
                    ],
                    moreLabel: '机库更多操作',
                    menu: [
                      PageMenuItem(
                        label: '排序',
                        icon: 'sort',
                        children: [
                          for (final (i, s) in _sortLabels.indexed)
                            PageMenuItem(
                              label: s,
                              checked: sort == i,
                              onPressed: () => setState(() => sort = i),
                            ),
                        ],
                      ),
                      PageMenuItem(
                        label: '筛选',
                        icon: 'filter',
                        onPressed: () => _filters(c, groups),
                      ),
                      PageMenuItem(
                        label: '导出机库',
                        icon: 'save',
                        children: [
                          for (final e in {
                            'FULL': '完整机库',
                            'UPGRADES': 'CCU 清单',
                            'SHIPS': '舰船清单',
                          }.entries)
                            PageMenuItem(
                              label: e.value,
                              onPressed: () => _export(e.key, e.value),
                            ),
                        ],
                      ),
                      PageMenuItem(
                        label: '游戏日志',
                        icon: 'log',
                        onPressed: () => _push(c, const _GameLogs()),
                      ),
                      if (failure?.requiresLogin == true)
                        PageMenuItem(
                          label: '重新验证',
                          icon: 'account',
                          onPressed: RefugePreferences.of(c).reauthenticate,
                        ),
                      PageMenuItem(
                        label: '刷新',
                        icon: 'refresh',
                        onPressed: _refresh,
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                    child: FractionallySizedBox(
                      widthFactor: .9,
                      child: HangarSections(
                        value: tab,
                        onChanged: (v) {
                          if (v == tab) return;
                          final firstVisit = visited.add(v);
                          setState(() => tab = v);
                          if (v == 1) unawaited(_load(1, force: true));
                          if (v == 0 && loads[0] == null)
                            unawaited(_load(0, force: true));
                          if (v == 2 && !firstVisit)
                            unawaited(planner.currentState?._catalog());
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            CupertinoSliverRefreshControl(onRefresh: _refresh),
            if (failure != null &&
                (tab == 1 ? buybacks.isEmpty : groups.isEmpty))
              SliverToBoxAdapter(
                child: _tile(
                  c,
                  failure.message,
                  subtitle: tab == 1 && buybacks.isNotEmpty
                      ? '显示上次的回购清单'
                      : groups.isNotEmpty && tab == 0
                      ? '显示上次的机库数据'
                      : null,
                  trailing: failure.requiresLogin
                      ? _pill(c, '重新验证', RefugePreferences.of(c).reauthenticate)
                      : _pill(c, '重试', _refresh),
                ),
              ),
            if (visited.contains(2))
              SliverVisibility(
                visible: tab == 2,
                maintainState: true,
                sliver: SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverToBoxAdapter(
                    child: _Planner(
                      key: planner,
                      groups: groups,
                      account: inventory['account'],
                      translate: translated,
                      after: _refresh,
                    ),
                  ),
                ),
              ),
            if (tab != 2) ...[
              if (tab == 0 && heroes.isNotEmpty && query.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 2),
                  sliver: SliverToBoxAdapter(
                    child: prism.LiquidGlassSource(
                      child: _FleetStack(
                        ships: heroes,
                        open: (h) {
                          for (final group in groups) {
                            for (final row in _rows(group['members'])) {
                              if (row['id'] == h['id']) {
                                _detail(row, group);
                                return;
                              }
                            }
                          }
                        },
                      ),
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                sliver: SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: OverflowBar(
                      alignment: MainAxisAlignment.spaceBetween,
                      overflowAlignment: OverflowBarAlignment.end,
                      children: [
                        Semantics(
                          label: listTitle,
                          child: ExcludeSemantics(
                            child: Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                RefugeText(
                                  listName,
                                  style: TextStyle(
                                    fontSize: 15,
                                    height: 20 / 15,
                                    fontWeight: FontWeight.w700,
                                    color: _text(c),
                                  ),
                                ),
                                if (knownCounts.contains(tab))
                                  RefugeText(
                                    listTitle.split('  ').last,
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 17 / 12,
                                      fontWeight: FontWeight.w600,
                                      color: _sub(c),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),

                        if (tab == 0)
                          Wrap(
                            spacing: 8,
                            children: [
                              refugeCatalogTool(
                                c,
                                filters.isEmpty ? '筛选' : '筛选 ${filters.length}',
                                RefugeGlyphs.filter,
                                () => _filters(c, groups),
                              ),
                              refugeCatalogTool(
                                c,
                                '排序：${['最新', '最早', '高到低', '低到高'][sort]}',
                                sort.isEven
                                    ? RefugeGlyphs.down
                                    : RefugeGlyphs.up,
                                () async {
                                  final v = await _choose(c, '机库排序', {
                                    for (final entry in _sortLabels.indexed)
                                      entry.$1.toString(): entry.$2,
                                  }, sort.toString());
                                  if (mounted && v != null)
                                    setState(() => sort = int.parse(v));
                                },
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (tab == 0 && filters.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                    child: RefugeActiveFilters(
                      values: {
                        for (final text in filters)
                          text:
                              text.startsWith('起始舰船/') ||
                                  text.startsWith('目标舰船/')
                              ? "${interfaceLabel(c, text.startsWith('起始舰船/') ? '从' : '到')}  ${text.substring(text.indexOf('/') + 1)}"
                              : text.substring(text.indexOf('/') + 1),
                      },
                      onRemove: (key) => setState(() {
                        if (key == null) {
                          filters.clear();
                        } else {
                          filters.remove(key);
                        }
                      }),
                    ),
                  ),
                ),
              if (initial)
                const SliverToBoxAdapter(
                  child: Center(child: CupertinoActivityIndicator()),
                ),
              if (!initial &&
                  failure == null &&
                  (tab == 0 ? shown : results).isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: RefugeText(
                      query.isNotEmpty || filters.isNotEmpty
                          ? '没有符合条件的物品'
                          : tab == 0
                          ? '机库中没有物品'
                          : '暂无回购项目',
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                sliver: DecoratedSliver(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    color: _surface(c),
                  ),
                  sliver: SliverList.builder(
                    addRepaintBoundaries: false,
                    findChildIndexCallback: (key) => positions[key],
                    itemCount: tab == 0 ? shown.length : results.length,
                    itemBuilder: (c, i) {
                      if (tab == 1) {
                        final r = results[i];
                        return prism.LiquidGlassSource(
                          key: keys[i],
                          child: Column(
                            children: [
                              _PledgeRow(
                                item: r,
                                count: r['quantity'] as int? ?? 1,
                                expanded: false,
                                buyback: true,
                                open: () => _push(c, _BuybackDetail(r)),
                              ),
                              if (i < results.length - 1) _line(c, inset: 112),
                            ],
                          ),
                        );
                      }
                      final g = shown[i],
                          members = _rows(g['members']),
                          r = members.first;
                      final key = keys[i];
                      final count = g['quantity'] as int;
                      return prism.LiquidGlassSource(
                        key: key,
                        child: Column(
                          children: [
                            _PledgeRow(
                              item: r,
                              count: count,
                              expanded: expanded.contains(key),
                              gift: members.any((m) => _canAct(m, 'gift'))
                                  ? () => _quickAction(g, 'gift')
                                  : null,
                              reclaim: members.any((m) => _canAct(m, 'reclaim'))
                                  ? () => _quickAction(g, 'reclaim')
                                  : null,
                              open: () {
                                if (count == 1) {
                                  _detail(r, g);
                                } else {
                                  setState(() {
                                    if (!expanded.remove(key))
                                      expanded.add(key);
                                  });
                                }
                              },
                            ),
                            if (expanded.contains(key))
                              _group(c, [
                                for (final m in members)
                                  _tile(
                                    c,
                                    '#${m['id']}',
                                    subtitle: _s(m['date']),
                                    tap: () => _detail(m, g),
                                  ),
                              ]),
                            if (i < shown.length - 1) _line(c, inset: 112),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
            SliverToBoxAdapter(
              child: SizedBox(height: prism.NavigationDock.insetOf(c) + 20),
            ),
          ],
        ),
      ),
    );
  }

  bool _canAct(_Row row, String action) =>
      (row['id'] as int? ?? 0) > 0 &&
      (action == 'reclaim'
          ? row['reclaim'] == true
          : row['gift'] == true || row['status'] == 'Gifted');
  Future<void> _quickAction(_Row group, String action) async {
    final eligible = _rows(
      group['members'],
    ).where((r) => _canAct(r, action)).toList();
    if (eligible.isEmpty) return;
    var selected = eligible.first;
    if (_rows(group['members']).length > 1) {
      final id = await _choose(context, '选择物品', {
        for (final r in eligible)
          r['id'].toString(): '#${r['id']}  ${_listDate(r['date'])}',
      }, null);
      if (!mounted || id == null) return;
      selected = eligible.firstWhere((r) => r['id'].toString() == id);
    }
    final changed = await _push<bool>(
      context,
      _PledgeForm(
        r: selected,
        members: action == 'reclaim' ? eligible : [selected],
        account: inventory['account'],
        action: action == 'gift' && selected['status'] == 'Gifted'
            ? 'recall'
            : action,
      ),
    );
    if (mounted && changed == true) unawaited(_afterPledge());
  }

  Future<void> _detail(_Row r, _Row g) async {
    await _showHangarSheet(
      context,
      _Detail(
        r: r,
        members: _rows(
          (_rows(inventory['groups'])
                  .where(
                    (group) => _rows(
                      group['members'],
                    ).any((member) => member['id'] == r['id']),
                  )
                  .firstOrNull ??
              g)['members'],
        ),
        account: inventory['account'],
        after: _afterPledge,
      ),
    );
  }

  static const _sortLabels = ['最新入库', '最早入库', '可融价从高到低', '可融价从低到高'];
  int _compare(_Row a, _Row b) {
    if (sort >= 2) {
      final d = _price(a['price']).compareTo(_price(b['price']));
      return sort == 2 ? -d : d;
    }
    final d = _s(a['date']).compareTo(_s(b['date']));
    return sort == 0 ? -d : d;
  }

  late String _compiledText = query;
  late CatalogQuery _compiled = CatalogQuery(query);
  bool _query(_Row r) {
    if (_compiledText != query) {
      _compiledText = query;
      _compiled = CatalogQuery(query);
    }
    return _compiled.matches([
      for (final key in const [
        'name',
        'alias',
        'original',
        'from',
        'to',
        'rawFrom',
        'rawTo',
        'aliasFrom',
        'aliasTo',
        'shipNames',
        'id',
      ])
        r[key],
    ]);
  }

  bool _matches(_Row r) {
    if (!_query(r)) return false;
    if (filters.isEmpty) return true;
    final tags = _tags(r);
    for (final p in _facetNames) {
      final chosen = filters.where((k) => k.startsWith('$p/'));
      if (chosen.isNotEmpty && !chosen.any(tags.contains)) return false;
    }
    return true;
  }

  static const _facetNames = [
    '类型',
    '状态',
    '保险',
    '价格',
    '赠送',
    '融船',
    '起始舰船',
    '目标舰船',
  ];
  Set<String> _tags(_Row r) {
    final p = _price(r['price']), name = _s(r['original'], '').toLowerCase();
    return {
      '类型/${r['upgrade'] == true
          ? '升级'
          : r['hasShip'] == true || r['type'].toString().contains('舰船')
          ? '舰船'
          : name.contains('paint') || r['type'] == '涂装'
          ? '涂装'
          : name.contains('subscriber')
          ? '订阅'
          : '其他'}',
      if (r['status'] == 'Gifted') '状态/已赠送',
      "保险/${r['insuranceGroup'] ?? '其他'}",
      if (p > 0) '价格/非零价格',
      if (p < 100) '价格/0–100',
      if (p >= 100 && p < 500) '价格/100–500',
      if (p >= 500) '价格/500+',
      '赠送/${r['gift'] == true ? '可赠送' : '不可赠送'}',
      '融船/${r['reclaim'] == true ? '可融' : '不可融'}',
      if (r['from'] != null) "起始舰船/${r['from']}",
      if (r['to'] != null) "目标舰船/${r['to']}",
    };
  }

  Future<void> _filters(BuildContext c, List<_Row> groups) async {
    final choices = {
      for (final g in groups)
        for (final r in _rows(g['members'])) ..._tags(r),
    };
    final aliases = <String, String>{
      for (final g in groups)
        for (final r in _rows(g['members'])) ...{
          if (r['from'] != null)
            "起始舰船/${r['from']}": "${r['rawFrom']} ${r['aliasFrom']}",
          if (r['to'] != null)
            "目标舰船/${r['to']}": "${r['rawTo']} ${r['aliasTo']}",
        },
    };
    final chosen = await prism.showSheet<Set<String>>(
      context: c,
      props: const prism.SheetProps(detents: [.86, 1]),
      builder: (_) => prism.NestedPagedSheet(
        builder: (_) => _FilterPage(choices, filters, aliases),
      ),
    );
    if (chosen != null && mounted)
      setState(() {
        filters.clear();
        filters.addAll(chosen);
      });
  }

  Future<void> _export(String report, String name) async {
    try {
      final ok = await appCall<bool>('hangar.export', {
        'report': report,
        'translate': translated,
      });
      if (mounted && ok) await _notice(context, '已导出$name');
    } catch (e) {
      if (mounted) await _notice(context, _error(e));
    }
  }
}

class _FilterPage extends StatefulWidget {
  const _FilterPage(this.options, this.initial, this.aliases);
  final Map<String, String> aliases;
  final Set<String> options, initial;
  @override
  State<_FilterPage> createState() => _FilterPageState();
}

class _FilterPageState extends State<_FilterPage> {
  late final Set<String> chosen = Set.of(widget.initial);
  late final groups = {
    for (final group in _HangarPageState._facetNames)
      group: (widget.options.where((k) => k.startsWith('$group/')).toList()
        ..sort()),
  };

  void toggle(String key) => setState(() {
    if (!chosen.remove(key)) chosen.add(key);
  });

  Future<void> chooseShips(String group) async {
    final items = groups[group]!;
    final next = await Navigator.of(context).push(
      prism.PagedSheetRoute<Set<String>>(
        builder: (_) => _ShipFacet(
          group,
          items,
          chosen.intersection(items.toSet()),
          widget.aliases,
        ),
      ),
    );
    if (next != null && mounted)
      setState(() {
        chosen.removeAll(items);
        chosen.addAll(next);
      });
  }

  @override
  Widget build(BuildContext c) => _panel(
    c,
    '筛选机库',
    ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            RefugeText(
              '已选 ${chosen.length} 项',
              style: TextStyle(color: _sub(c), fontSize: 14),
            ),
            Semantics(
              container: true,
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: chosen.isEmpty ? null : () => setState(chosen.clear),
                child: const RefugeText('重置'),
              ),
            ),
          ],
        ),
        for (final group in groups.entries.where(
          (e) => e.value.isNotEmpty && !e.key.endsWith('舰船'),
        )) ...[
          _title(group.key),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final key in group.value)
                Semantics(
                  selected: chosen.contains(key),
                  child: CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => toggle(key),
                    child: RefugeControlCapsule(
                      active: chosen.contains(key),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: RefugeText(
                          group.key == '融船' &&
                                  Localizations.localeOf(c).languageCode == 'en'
                              ? (key.endsWith('/可融')
                                    ? 'Meltable'
                                    : 'Not meltable')
                              : key.substring(group.key.length + 1),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: chosen.contains(key)
                                ? (_accent(c).computeLuminance() > .179
                                      ? CupertinoColors.black
                                      : CupertinoColors.white)
                                : _text(c),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
        if (groups.entries.any(
          (e) => e.key.endsWith('舰船') && e.value.isNotEmpty,
        )) ...[
          _title('升级舰船'),
          _group(c, [
            for (final group in groups.entries.where(
              (e) => e.key.endsWith('舰船') && e.value.isNotEmpty,
            ))
              _tile(
                c,
                group.key,
                subtitle: chosen
                    .intersection(group.value.toSet())
                    .map((k) => k.substring(group.key.length + 1))
                    .join('、'),
                tap: () => chooseShips(group.key),
              ),
          ]),
        ],
      ],
    ),
    trailing: CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: () => Navigator.pop(c, chosen),
      child: const RefugeText('完成'),
    ),
  );
}

class _ShipFacet extends StatefulWidget {
  const _ShipFacet(this.group, this.options, this.initial, this.aliases);
  final Map<String, String> aliases;
  final String group;
  final List<String> options;
  final Set<String> initial;
  @override
  State<_ShipFacet> createState() => _ShipFacetState();
}

class _ShipFacetState extends State<_ShipFacet> {
  late final selected = Set.of(widget.initial);
  String query = '';
  @override
  Widget build(BuildContext c) {
    final filter = CatalogQuery(query);
    final matches = widget.options
        .where(
          (k) => filter.matches([
            k.substring(widget.group.length + 1),
            widget.aliases[k],
          ]),
        )
        .toList();
    return _panel(
      c,
      widget.group,
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: CupertinoSearchTextField(
              placeholder: interfaceLabel(c, '搜索舰船'),
              onChanged: (v) => setState(() => query = v),
            ),
          ),
          Expanded(
            child: matches.isEmpty
                ? const Center(child: RefugeText('没有匹配的舰船'))
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: matches.length,
                    itemBuilder: (c, i) {
                      final key = matches[i];
                      return _tile(
                        c,
                        key.substring(widget.group.length + 1),
                        selected: selected.contains(key),
                        tap: () => setState(() {
                          if (!selected.remove(key)) selected.add(key);
                        }),
                      );
                    },
                  ),
          ),
        ],
      ),
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: () => Navigator.pop(c, selected),
        child: const RefugeText('完成'),
      ),
    );
  }
}
