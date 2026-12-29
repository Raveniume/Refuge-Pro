import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart'
    show OneSequenceGestureRecognizer, EagerGestureRecognizer;
import 'secondary_pages.dart' show RecordDetailPage;
import '../catalog_query.dart';
import '../interface_language.dart';
import '../refuge_dialogs.dart';
import 'dart:async';
// Cupertino components are bundled with the Flutter SDK targeted by this module.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
// Use the pinned SDK's extendBody layout to reserve the actual floating bar height.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' show Scaffold;
import 'package:prism_ui/prism_ui.dart' as prism;
import '../refuge_glyphs.dart';
import '../app_api.dart';
import '../session_notice.dart';
import '../refuge_preferences.dart';
import '../account_avatar.dart';
import '../catalog_controls.dart';
import '../category_strip.dart';
import '../network_photo.dart';
import '../page_header.dart';
import '../root_tab_actions.dart';
import 'store_controller.dart';

part 'store_cart.dart';
part 'store_sale_calendar.dart';
part 'store_product.dart';

part 'store_upgrade.dart';

Future<void> openCatalogProduct(BuildContext c, String id) async {
  final vm = StoreController();
  try {
    final cache = await appMap('store.products', {'mode': 'cache'});
    if (!c.mounted) return;
    vm.audience = cache['audience'] as String?;
    vm.products = storeRows(cache['products']);
    final offer = vm.products.where((row) => row['id'] == id).firstOrNull;
    if (offer == null) {
      await _notice(c, '商品详情', '该商品已下架');
      return;
    }
    await refugeOptionsSheet<void>(
      c,
      (_) => _ProductPage(product: offer, catalog: vm),
      height: .86,
    );
  } catch (e) {
    if (c.mounted) await _notice(c, '商品详情', storeError(e));
  } finally {
    vm.dispose();
  }
}

Color _paper(BuildContext c) =>
    prism.Theme.of(c).colorScheme.surfaceContainerLowest;
Color _surface(BuildContext c) =>
    prism.Theme.of(c).colorScheme.surfaceContainer;
Color _muted(BuildContext c) => prism.Theme.of(c).colorScheme.onSurfaceVariant;
const _insets = EdgeInsets.symmetric(horizontal: 24);

Future<T?> _open<T>(BuildContext c, Widget page) =>
    Navigator.of(c).push(prism.CardPageRoute<T>(builder: (_) => page));
const _confirm = refugeConfirm;
const _notice = refugeNotice;

Widget _back(BuildContext c, [VoidCallback? onPressed]) => CupertinoButton(
  padding: EdgeInsets.zero,
  minimumSize: const Size.square(44),
  onPressed: onPressed ?? () => Navigator.maybePop(c),
  child: Icon(
    CupertinoIcons.back,
    size: 23,
    semanticLabel: CupertinoLocalizations.of(c).backButtonLabel,
  ),
);
Widget _tag(String label, BuildContext c) =>
    RefugeText(label, style: TextStyle(fontSize: 13, color: _muted(c)));
Widget _action(
  String label,
  VoidCallback? onTap, {
  IconData? icon,
  bool primary = false,
  bool stretch = false,
}) {
  final child = Row(
    mainAxisSize: stretch ? MainAxisSize.max : MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      if (icon != null) ...[Icon(icon, size: 17), const SizedBox(width: 6)],
      Flexible(
        child: RefugeText(label, textAlign: TextAlign.center, maxLines: 2),
      ),
    ],
  );
  return CupertinoButton(
    padding: EdgeInsets.zero,
    minimumSize: const Size(48, 48),
    onPressed: onTap,
    child: RefugeControlCapsule(
      active: primary && onTap != null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Builder(
          builder: (c) {
            if (!primary || onTap == null) return child;
            final tint = prism.Theme.of(c).colorScheme.primary;
            final foreground = tint.computeLuminance() > .179
                ? CupertinoColors.black
                : CupertinoColors.white;
            return IconTheme.merge(
              data: IconThemeData(color: foreground),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: foreground),
                child: child,
              ),
            );
          },
        ),
      ),
    ),
  );
}

const _radius = Radius.circular(16);
Widget _groupRow(
  BuildContext c, {
  required int index,
  required int count,
  required Widget child,
  double separatorInset = 16,
}) => DecoratedBox(
  decoration: BoxDecoration(
    color: _surface(c),
    borderRadius: BorderRadius.vertical(
      top: index == 0 ? _radius : Radius.zero,
      bottom: index == count - 1 ? _radius : Radius.zero,
    ),
  ),
  child: Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: child,
      ),
      if (index < count - 1)
        Padding(
          padding: EdgeInsets.only(left: separatorInset),
          child: SizedBox(
            height: 1 / MediaQuery.devicePixelRatioOf(c),
            child: ColoredBox(
              color: CupertinoColors.separator.resolveFrom(c),
              child: const SizedBox.expand(),
            ),
          ),
        ),
    ],
  ),
);

Widget _group(BuildContext c, Widget child) => DecoratedBox(
  decoration: BoxDecoration(
    color: _surface(c),
    borderRadius: BorderRadius.circular(18),
  ),
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    child: child,
  ),
);
Widget _info(String text, BuildContext c, {VoidCallback? retry}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 12),
  child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      RefugeText(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: _muted(c), fontSize: 15),
      ),
      if (retry != null) _action('重试', retry, icon: CupertinoIcons.refresh),
    ],
  ),
);
Widget _photo(
  BuildContext c,
  String? url,
  double width,
  double height, {
  bool hero = false,
}) {
  final pixels =
      ((hero ? MediaQuery.sizeOf(c).width : width) *
              MediaQuery.devicePixelRatioOf(c))
          .ceil()
          .clamp(1, hero ? 1600 : 480);
  const fallback = PhotoLoading(pending: false);
  return ClipRSuperellipse(
    borderRadius: BorderRadius.circular(hero ? 0 : 12),
    child: SizedBox(
      width: width,
      height: height,
      child: url != null && url.startsWith('https://')
          ? networkPhoto(
              url,
              fit: BoxFit.cover,
              cacheWidth: pixels,
              placeholder: const PhotoLoading(),
              errorBuilder: (_, _, _) => fallback,
            )
          : fallback,
    ),
  );
}

Widget _page(
  BuildContext c,
  String title,
  Widget body, {
  List<PageMenuItem> menu = const [],
  String moreLabel = '更多操作',
  List<PageAction> actions = const [],
  String? searchLabel,
  ValueChanged<String>? query,
}) => CupertinoPageScaffold(
  backgroundColor: _paper(c),
  child: SafeArea(
    bottom: false,
    child: Column(
      children: [
        RefugePageHeader(
          title: title,
          leading: _back(c),
          menu: menu,
          moreLabel: moreLabel,
          actions: actions,
          searchLabel: searchLabel,
          onQuery: query,
        ),
        Expanded(child: body),
      ],
    ),
  ),
);

class StorePage extends StatefulWidget {
  const StorePage({super.key});
  @override
  State<StorePage> createState() => _StorePageState();
}

class _StorePageState extends State<StorePage> {
  late final vm = StoreController(
    onSessionExpired: () {
      if (mounted) const SessionReadStatus(expired: true).dispatch(context);
    },
  );
  bool? lastTranslation;
  int dictionaryVersion = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final preferences = context
        .dependOnInheritedWidgetOfExactType<RefugePreferences>();
    final translated = preferences?.values['translation'] ?? true;
    final version = preferences?.dictionaryVersion ?? 0;
    if (lastTranslation != null &&
        (lastTranslation != translated || dictionaryVersion != version)) {
      unawaited(vm.relabel(translated));
    }
    dictionaryVersion = version;
    lastTranslation = translated;
  }

  @override
  void initState() {
    super.initState();
    unawaited(vm.load());
  }

  @override
  void dispose() {
    vm.dispose();
    super.dispose();
  }

  Future<void> _choice(
    String title,
    List<String> choices,
    String selected,
    ValueChanged<String> change,
  ) async {
    final chosen = await refugeChoice(
      context,
      title,
      {for (final s in choices) s: s},
      selected,
      height: ((choices.length * 48 + 110) / MediaQuery.sizeOf(context).height)
          .clamp(.32, .8),
    );
    if (chosen != null && mounted) change(chosen);
  }

  Future<void> _filter() async {
    var band = vm.band;
    var warbond = vm.warbondOnly;
    final applied = await refugeOptionsSheet<bool>(
      context,
      (sc) => StatefulBuilder(
        builder: (sc, setSheet) {
          final selected = (band == '全部' ? 0 : 1) + (warbond ? 1 : 0);
          return RefugeSheetPanel(
            title: '筛选商品',
            trailing: CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              onPressed: () => Navigator.pop(sc, true),
              child: const RefugeText('完成'),
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Row(
                  children: [
                    Expanded(child: _tag('已选 $selected 项', sc)),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      onPressed: selected == 0
                          ? null
                          : () => setSheet(() {
                              band = '全部';
                              warbond = false;
                            }),
                      child: const RefugeText('重置'),
                    ),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 6, 4, 8),
                  child: RefugeText(
                    '价格',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                ),
                RefugeChoiceGroup(
                  children: [
                    for (final s in ['全部', '0–100', '100–500', '500+'])
                      RefugeChoiceRow(
                        label: s == '全部' ? s : '\$$s',
                        selected: band == s,
                        onTap: () => setSheet(() => band = s),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                RefugeChoiceGroup(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          const Expanded(child: RefugeText('仅显示战争债券')),
                          prism.Switch(
                            value: warbond,
                            semanticLabel: interfaceLabel(sc, '仅显示战争债券'),
                            onChanged: (v) => setSheet(() => warbond = v),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
      height:
          ((MediaQuery.textScalerOf(context).scale(16) * 5 + 340) /
                  MediaQuery.sizeOf(context).height)
              .clamp(.48, .85),
    );
    if (applied == true && mounted) vm.filter(band: band, warbond: warbond);
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
    listenable: vm,
    builder: (c, _) => RootTabActions(
      onRefresh: () => vm.load(refresh: true),
      onReturn: () async {
        if (!vm.loading) await vm.load(refresh: vm.manualFailed);
      },
      child: CupertinoPageScaffold(
        backgroundColor: _paper(c),
        child: SafeArea(
          bottom: false,
          child: CustomScrollView(
            // The pinned header already fades the content behind its controls.
            scrollBehavior: ScrollConfiguration.of(
              c,
            ).copyWith(overscroll: false),
            key: const PageStorageKey('store-products'),
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              RefugePinnedHeader(
                color: _paper(c),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RefugePageHeader(
                      title: '商店',
                      rootPage: true,
                      leading: const RefugeAccountAvatar(),
                      searchLabel: '搜索商品',
                      onQuery: (q) => vm.filter(query: q),
                      actions: [
                        PageAction(
                          label: '升级',
                          icon: 'upgrade',
                          badge: vm.discounts,
                          onPressed: () async {
                            await _open<void>(c, const _UpgradeStorePage());
                            if (mounted) await vm.loadDiscounts(refresh: false);
                          },
                        ),
                        PageAction(
                          label: '购物车',
                          icon: 'cart',
                          onPressed: () => _open<void>(c, const _CartPage()),
                        ),
                      ],
                    ),
                    if (vm.categories.isNotEmpty)
                      RefugeCategoryStrip(
                        key: ValueKey(Object.hashAll(vm.categories)),
                        items: vm.categories,
                        selected: vm.category,
                        onSelect: (value) => vm.filter(category: value),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                      child: OverflowBar(
                        alignment: MainAxisAlignment.spaceBetween,
                        overflowAlignment: OverflowBarAlignment.end,
                        spacing: 4,
                        children: [
                          if (vm.manualFailed && vm.products.isNotEmpty)
                            Semantics(
                              liveRegion: true,
                              label: interfaceLabel(
                                c,
                                vm.throttled ? '商店请求过于频繁，稍后再试' : '商品未更新，轻点刷新',
                              ),
                              child: CupertinoButton(
                                padding: EdgeInsets.zero,
                                minimumSize: const Size.square(44),
                                onPressed: vm.throttled
                                    ? () => _notice(c, '商品未更新', '商店请求过于频繁，稍后再试')
                                    : () => vm.load(refresh: true),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      vm.throttled
                                          ? CupertinoIcons.clock
                                          : CupertinoIcons.refresh,
                                      size: 14,
                                      color: vm.throttled
                                          ? _muted(c)
                                          : prism.Theme.of(
                                              c,
                                            ).colorScheme.primary,
                                    ),
                                    const SizedBox(width: 4),
                                    _tag('未更新', c),
                                  ],
                                ),
                              ),
                            )
                          else if (vm.products.isNotEmpty ||
                              (!vm.loading && vm.error == null))
                            _tag('${vm.visible.length} 项', c)
                          else
                            const SizedBox.shrink(),
                          Wrap(
                            spacing: 8,
                            children: [
                              if (vm.category == '舰船')
                                refugeCatalogTool(
                                  c,
                                  '限量舰船',
                                  RefugeGlyphs.featured,
                                  () => _open<void>(
                                    c,
                                    _LimitedShipPage(store: vm),
                                  ),
                                ),
                              refugeCatalogTool(
                                c,
                                vm.warbondOnly || vm.band != '全部'
                                    ? '已筛选'
                                    : '筛选',
                                RefugeGlyphs.filter,
                                _filter,
                              ),
                              refugeCatalogTool(
                                c,
                                '排序：${vm.order == "默认"
                                    ? "默认"
                                    : vm.order == "价格从高到低"
                                    ? "高到低"
                                    : "低到高"}',
                                switch (vm.order) {
                                  '价格从高到低' => RefugeGlyphs.down,
                                  '价格从低到高' => RefugeGlyphs.up,
                                  _ => RefugeGlyphs.sort,
                                },
                                () => _choice(
                                  '排序商品',
                                  ['默认', '价格从高到低', '价格从低到高'],
                                  vm.order,
                                  (v) => vm.filter(order: v),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              CupertinoSliverRefreshControl(
                onRefresh: () => vm.load(refresh: true),
              ),
              if (vm.warbondOnly || vm.band != '全部')
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                    child: RefugeActiveFilters(
                      values: {
                        if (vm.warbondOnly) 'wb': '战争债券',
                        if (vm.band != '全部') 'price': 'USD ${vm.band}',
                      },
                      onRemove: (key) => vm.filter(
                        band: key == null || key == 'price' ? '全部' : vm.band,
                        warbond: key == null || key == 'wb'
                            ? false
                            : vm.warbondOnly,
                      ),
                    ),
                  ),
                ),
              if (vm.error != null && vm.products.isEmpty)
                SliverToBoxAdapter(
                  child: _info(
                    vm.error!,
                    c,
                    retry: () => vm.load(refresh: true),
                  ),
                ),
              if (vm.visible.isEmpty &&
                  (vm.error == null || vm.products.isNotEmpty))
                SliverToBoxAdapter(
                  child: vm.loading
                      ? const Center(child: CupertinoActivityIndicator())
                      : _info(
                          vm.search.trim().isNotEmpty
                              ? '没有匹配“${vm.search.trim()}”的商品'
                              : '没有符合条件的商品',
                          c,
                        ),
                ),
              SliverPadding(
                padding: _insets,
                sliver: SliverList.builder(
                  itemCount: vm.visible.length,
                  addAutomaticKeepAlives: false,
                  findChildIndexCallback: (key) =>
                      key is ValueKey ? vm.visibleIndex[key.value] : null,
                  addRepaintBoundaries: false,
                  itemBuilder: (c, i) {
                    final p = vm.visible[i];
                    return prism.LiquidGlassSource(
                      key: ValueKey<String>(p['id']),
                      child: _ProductRow(
                        index: i,
                        count: vm.visible.length,
                        product: p,
                        onOpen: () => refugeOptionsSheet<void>(
                          c,
                          (_) => _ProductPage(product: p, catalog: vm),
                          height: .86,
                        ),
                      ),
                    );
                  },
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(height: prism.NavigationDock.insetOf(c) + 16),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

List<String> _storeTags(StoreRow p) => [
  for (final tag in (p['tags'] as List? ?? const []).whereType<String>())
    switch (tag.toLowerCase()) {
      'limited time' => '限时',
      'new' => '新品',
      'full collection' => '完整系列',
      'best value' => '超值',
      'bonus gear' => '附赠装备',
      'bonus paint' => '附赠涂装',
      'bonus items' => '附赠物品',
      'concept' => '概念设计',
      _ => tag,
    },
];

String? _featuredStoreTag(List<String> tags) =>
    tags.contains('限时') ? '限时' : tags.firstOrNull;

class _StoreArtwork extends StatelessWidget {
  const _StoreArtwork({
    required this.product,
    required this.child,
    this.compact = false,
  });
  final StoreRow product;
  final Widget child;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tags = _storeTags(product);
    final label = _featuredStoreTag(tags);
    return Stack(
      children: [
        child,
        if (product['vip'] == true)
          Positioned(
            left: 5,
            top: 5,
            child: Semantics(
              label: interfaceLabel(context, '礼宾'),
              child: SizedBox.square(
                dimension: compact ? 25 : 32,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    FractionallySizedBox(
                      widthFactor: .70,
                      heightFactor: .70,
                      child: Transform.rotate(
                        angle: .7853981634,
                        child: const ColoredBox(color: Color(0xffedc751)),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: .66,
                      heightFactor: .66,
                      child: Image.asset(
                        'assets/hangar/concierge.png',
                        excludeFromSemantics: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (label != null)
          Positioned(
            right: 4,
            bottom: 4,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: compact ? 84 : 200),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xffffb064),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  child: RefugeText(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                      color: Color(0xff211409),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({
    required this.product,
    required this.onOpen,
    required this.index,
    required this.count,
  });
  final StoreRow product;
  final VoidCallback onOpen;
  final int index, count;

  @override
  Widget build(BuildContext c) {
    final manufacturer = (product['manufacturer'] as String? ?? '').trim();
    final metadata = manufacturer.isEmpty
        ? (product['metadata'] as String? ?? '').trim()
        : manufacturer;
    final discounted = product['warbond'] == true;
    final cs = prism.Theme.of(c).colorScheme;
    final offerColor = prism.Theme.of(c).brightness == Brightness.dark
        ? const Color(0xffffb563)
        : const Color(0xffa34c0e);
    final vehicleId = product['vehicleId'];
    final row = Semantics(
      container: true,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        child: _groupRow(
          c,
          index: index,
          count: count,
          separatorInset: 118,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _StoreArtwork(
                product: product,
                compact: true,
                child: _photo(c, product['image'], 92, 92),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: 92),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              RefugeText(
                                product['title'],
                                style: TextStyle(
                                  fontSize: 15,
                                  height: 20 / 15,
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurface,
                                ),
                              ),
                              if (discounted)
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: offerColor.withValues(alpha: .13),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    child: RefugeText(
                                      '战争债券',
                                      style: TextStyle(
                                        color: offerColor,
                                        fontSize: 12,
                                        height: 17 / 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          if (metadata.isNotEmpty &&
                              product['originalMetadata'] != 'Paints' &&
                              metadata != product['title'])
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: RefugeText(
                                metadata,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 17 / 12,
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (vehicleId is String && vehicleId.isNotEmpty)
                            Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: CupertinoButton(
                                  padding: EdgeInsets.zero,
                                  onPressed: () => _open<void>(
                                    c,
                                    RecordDetailPage(
                                      kind: 'terminal',
                                      id: vehicleId,
                                      title: product['title'],
                                      seed: const {'category': 'VEHICLES'},
                                    ),
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          CupertinoIcons.cube,
                                          size: 15,
                                          color: cs.primary,
                                        ),
                                        const SizedBox(width: 5),
                                        RefugeText(
                                          '载具资料',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: cs.primary,
                                          ),
                                        ),
                                        Icon(
                                          CupertinoIcons.chevron_right,
                                          size: 12,
                                          color: cs.primary,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            )
                          else
                            Expanded(
                              child: RefugeText(
                                product['category'] ?? '',
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 17 / 12,
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          RefugeText(
                            storeMoney(product['price']),
                            style: TextStyle(
                              fontSize: 15,
                              height: 19 / 15,
                              fontWeight: FontWeight.w700,
                              color: discounted ? offerColor : cs.primary,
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
      ),
    );
    // Keep single-action offers one screen reader stop, but do not
    // swallow the separate vehicle button's tap on linked listings.
    return vehicleId is String && vehicleId.isNotEmpty
        ? row
        : MergeSemantics(child: row);
  }
}
