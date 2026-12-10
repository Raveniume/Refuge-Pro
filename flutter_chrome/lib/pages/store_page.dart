import '../interface_language.dart';
import '../refuge_dialogs.dart';
import 'dart:async';
// Cupertino components are bundled with the Flutter SDK targeted by this module.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import '../refuge_glyphs.dart';
import '../app_api.dart';
import '../refuge_preferences.dart';
import '../account_avatar.dart';
import '../catalog_controls.dart';
import '../category_strip.dart';
import '../network_photo.dart';
import '../page_header.dart';
import '../root_tab_actions.dart';
import 'store_controller.dart';

part 'store_cart.dart';

part 'store_upgrade.dart';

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
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color: primary && onTap != null ? CupertinoColors.white : null,
          ),
          child: child,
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
  final fallback = Image.asset(
    'assets/hangar/ship_placeholder.png',
    fit: BoxFit.cover,
    cacheWidth: pixels,
    excludeFromSemantics: true,
  );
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
              placeholder: fallback,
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
  final vm = StoreController();
  bool? lastTranslation;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final translated =
        context
            .dependOnInheritedWidgetOfExactType<RefugePreferences>()
            ?.values['translation'] ??
        true;
    if (lastTranslation != null && lastTranslation != translated) {
      vm.useItemNames(translated);
      unawaited(vm.load());
    }
    lastTranslation = translated;
  }

  @override
  void initState() {
    super.initState();
    unawaited(vm.load());
    unawaited(vm.loadDiscounts());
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
        builder: (sc, setSheet) => RefugeSheetPanel(
          title: '筛选商品',
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            children: [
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
                    padding: const EdgeInsets.symmetric(vertical: 6),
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
          footer: SizedBox(
            width: double.infinity,
            child: _action(
              '完成',
              () => Navigator.pop(sc, true),
              primary: true,
              stretch: true,
            ),
          ),
        ),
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
      child: CupertinoPageScaffold(
        backgroundColor: _paper(c),
        child: SafeArea(
          bottom: false,
          child: CustomScrollView(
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
                          onPressed: () =>
                              _open<void>(c, const _UpgradeStorePage()),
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
                          if (vm.products.isNotEmpty ||
                              (!vm.loading && vm.error == null))
                            _tag('${vm.visible.length} 项', c)
                          else
                            const SizedBox.shrink(),
                          Wrap(
                            spacing: 8,
                            children: [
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
              if (vm.category == '舰船' && vm.search.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: _insets,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: refugeCatalogTool(
                        c,
                        '限量舰船',
                        RefugeGlyphs.featured,
                        () => _open<void>(c, _LimitedShipPage(store: vm)),
                      ),
                    ),
                  ),
                ),
              if (vm.error != null && vm.products.isEmpty && !vm.throttled)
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
                        onOpen: () => _open<void>(c, _ProductPage(product: p)),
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
    return MergeSemantics(
      child: Semantics(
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
                _photo(c, product['image'], 92, 92),
                const SizedBox(width: 16),
                Expanded(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: discounted ? 116 : 92,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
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
                            if (metadata.isNotEmpty &&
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
                            if (discounted)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: DecoratedBox(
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
                                      'Warbond',
                                      style: TextStyle(
                                        color: offerColor,
                                        fontSize: 12,
                                        height: 17 / 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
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
      ),
    );
  }
}

class _ProductPage extends StatefulWidget {
  const _ProductPage({required this.product});
  final StoreRow product;
  @override
  State<_ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<_ProductPage> {
  late StoreRow product = widget.product;
  late Future<StoreRow> detail = details();
  Future<StoreRow> details() => appMap('store.details', {'id': product['id']});
  @override
  void initState() {
    super.initState();
    unawaited(refreshPrice());
  }

  Future<void> refreshPrice() async {
    try {
      final updated = await appMap('store.productPrice', {'id': product['id']});
      if (mounted && updated['id'] == product['id'])
        setState(() {
          product = updated;
        });
    } on Exception {
      /* Keep the last catalogue price. Checkout requests a current quote. */
    }
  }

  int count = 0;
  bool busy = false;
  Future<void> save() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await appMap('store.cart', {'action': 'add', 'id': widget.product['id']});
      if (mounted) setState(() => count++);
    } catch (e) {
      if (mounted) await _notice(context, '本地购物清单', storeError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = product;
    return VisiblePageRefresh(
      onRefresh: refreshPrice,
      child: _page(
        c,
        '商品详情',
        SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    ClipRSuperellipse(
                      borderRadius: BorderRadius.circular(22),
                      child: ColoredBox(
                        color: _surface(c),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AspectRatio(
                              aspectRatio: 16 / 9,
                              child: _photo(
                                c,
                                p['image'],
                                double.infinity,
                                double.infinity,
                                hero: true,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                14,
                                16,
                                16,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(child: _tag(p['category'], c)),
                                      if (p['warbond'] == true) _tag('战争债券', c),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: RefugeText(
                                          p['title'],
                                          style: const TextStyle(
                                            fontSize: 20,
                                            height: 1.24,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      RefugeText(
                                        storeMoney(p['price']),
                                        style: TextStyle(
                                          fontSize: 19,
                                          fontWeight: FontWeight.w600,
                                          color: prism.Theme.of(
                                            c,
                                          ).colorScheme.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (p['name'] != p['title'] &&
                                      (p['name'] ?? '').toString().isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 5),
                                      child: _tag(p['name'], c),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (p['category'] == '舰船')
                      _action(
                        '选择升级',
                        () => _open<void>(c, const _UpgradeStorePage()),
                        icon: CupertinoIcons.arrow_up_right,
                      ),
                    const SizedBox(height: 10),
                    FutureBuilder<StoreRow>(
                      future: detail,
                      builder: (c, s) {
                        final d = s.data ?? const {},
                            description =
                                d['description'] ?? p['description'] ?? '';
                        final specs = Map<String, dynamic>.from(
                          d['details'] ?? const {},
                        );
                        if (s.hasError) return _info(storeError(s.error!), c);
                        if ((d['manufacturer'] ?? '').toString().isEmpty &&
                            description.toString().isEmpty &&
                            specs.isEmpty)
                          return const SizedBox.shrink();
                        return _group(
                          c,
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if ((d['manufacturer'] ?? '')
                                  .toString()
                                  .isNotEmpty)
                                RefugeText(
                                  d['manufacturer'],
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              if (description.toString().isNotEmpty)
                                RefugeText(
                                  description,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    height: 1.45,
                                  ),
                                ),
                              for (final entry in specs.entries)
                                CupertinoListTile(
                                  title: RefugeText(entry.key),
                                  additionalInfo: RefugeText(
                                    entry.value.toString(),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: _action(
                        count == 0 ? '存入本地清单' : '已存入 $count 件',
                        busy ? null : save,
                        icon: CupertinoIcons.bookmark,
                      ),
                    ),
                    Expanded(
                      child: _action(
                        '官网加购',
                        () => _open<void>(
                          c,
                          _CatalogOfferPage(product: p, quantity: 1),
                        ),
                        primary: true,
                      ),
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
