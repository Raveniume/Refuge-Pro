part of 'secondary_pages.dart';

String _label(BuildContext c, String text) => interfaceLabel(c, text);
String _count(num n, [int places = 2]) {
  final parts = n.toStringAsFixed(places).split('.');
  final whole = parts.first.replaceAllMapped(
    RegExp(r'\d(?=(\d{3})+(?!\d))'),
    (m) => '${m[0]},',
  );
  final fraction = parts.length > 1
      ? parts[1].replaceAll(RegExp(r'0+$'), '')
      : '';
  return fraction.isEmpty ? whole : '$whole.$fraction';
}

String _auec(dynamic value, {bool withUnit = false}) =>
    value is num ? '${_count(value)}${withUnit ? " aUEC" : ""}' : '—';
String _timeOf(dynamic seconds) {
  if (seconds is! num || seconds <= 0) return '—';
  final date = DateTime.fromMillisecondsSinceEpoch(seconds.toInt() * 1000);
  String two(int value) => value.toString().padLeft(2, '0');
  final year = date.year == DateTime.now().year ? '' : '${date.year}/';
  return '$year${two(date.month)}/${two(date.day)} ${two(date.hour)}:${two(date.minute)}';
}

Color _gain(BuildContext c) => prism.Theme.of(c).brightness == Brightness.dark
    ? const Color(0xff58d99a)
    : const Color(0xff087546);
Color _risk(BuildContext c) => prism.Theme.of(c).brightness == Brightness.dark
    ? const Color(0xffffab75)
    : const Color(0xffab4702);

TextStyle _small(BuildContext c) => TextStyle(
  fontSize: 13,
  height: 1.25,
  color: prism.Theme.of(c).colorScheme.onSurfaceVariant,
);
TextStyle _value(BuildContext c, {double size = 16, Color? color}) => TextStyle(
  fontSize: size,
  height: 1.2,
  fontWeight: FontWeight.w600,
  fontFeatures: const [ui.FontFeature.tabularFigures()],
  color: color ?? prism.Theme.of(c).colorScheme.onSurface,
);

/// Search, item pickers and filters share a 44-point hit area. Limit labels
/// without shrinking numbers on narrow displays.
class _FilterButton extends StatelessWidget {
  const _FilterButton(
    this.title,
    this.onPressed, {
    this.active = false,
    this.icon,
    this.maxWidth = 194,
  });
  final String title;
  final VoidCallback onPressed;
  final bool active;
  final IconData? icon;
  final double maxWidth;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final color = active ? cs.primary : cs.onSurface;
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 44),
      onPressed: onPressed,
      child: prism.ElasticPress(
        enabled: !MediaQuery.disableAnimationsOf(context),
        maxGrowth: 4,
        child: RefugeControlCapsule(
          child: Container(
            constraints: BoxConstraints(maxWidth: maxWidth),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, color: color, size: 15),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: RefugeText(
                    title,
                    style: _value(context, size: 13, color: color),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (icon == null) ...[
                  const SizedBox(width: 6),
                  Icon(CupertinoIcons.chevron_down, color: color, size: 12),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final shade = color ?? cs.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: shade.withValues(alpha: .11),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: RefugeText(text, style: _value(context, size: 12, color: shade)),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(
    this.label,
    this.value, {
    this.color,
    this.align = CrossAxisAlignment.start,
    this.size = 17,
  });
  final String label, value;
  final Color? color;
  final CrossAxisAlignment align;
  final double size;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: align,
    children: [
      RefugeText(label, style: _small(context)),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: RefugeText(
          value,
          maxLines: 1,
          style: _value(context, size: size, color: color),
        ),
      ),
    ],
  );
}

Widget _stats(List<Widget> stats) => LayoutBuilder(
  builder: (context, c) {
    final narrow =
        c.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 295 &&
        stats.length >= 3;
    final columns = narrow ? 2 : stats.length;
    return Wrap(
      runSpacing: 14,
      spacing: 10,
      children: [
        for (final item in stats)
          SizedBox(
            width: (c.maxWidth - 10 * (columns - 1)) / columns - .05,
            child: item,
          ),
      ],
    );
  },
);

Widget _block(
  Widget child, {
  VoidCallback? tap,
  EdgeInsets padding = const EdgeInsets.all(16),
}) => prism.Card(
  padding: padding,
  onPressed: tap,
  inert: tap == null,
  child: tap == null
      ? Semantics(explicitChildNodes: true, container: true, child: child)
      : child,
);

Widget _groupSliver(
  List<RecordMap> rows,
  Widget Function(BuildContext, RecordMap) builder, {
  double insetBy = 16,
  bool cards = false,
  VoidCallback? more,
}) => SliverPadding(
  padding: const EdgeInsets.symmetric(horizontal: 16),
  sliver: SliverList.builder(
    itemCount: rows.length,
    itemBuilder: (context, i) {
      if (more != null && i == math.max(0, rows.length - 7)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) more();
        });
      }
      final child = builder(context, rows[i]);
      return prism.LiquidGlassSource(
        child: cards
            ? Padding(padding: const EdgeInsets.only(bottom: 10), child: child)
            : _ReferenceListRow(
                first: i == 0,
                last: i == rows.length - 1,
                dividerInset: insetBy,
                child: child,
              ),
      );
    },
  ),
);

Future<String?> _pick(
  BuildContext c,
  String title,
  Map<String, String> choices,
  String selected,
) => chooseItem(c, title, [
  for (final opt in choices.entries)
    {'id': opt.key, 'name': _label(c, opt.value)},
], selected);

/// Requests use native projections. An older query can finish after a new
/// query, but only the current feed is allowed to present the result.
// Report explicit online checks only. Silent relabels and offline restores
// must not acknowledge a refresh on top of another page.
void _pricesChecked(BuildContext context) {
  if (ModalRoute.of(context)?.isCurrent != false) {
    prism.BannerHost.maybeOf(context)?.show(_label(context, '报价已核对'));
  }
}

abstract class _FieldState<T extends StatefulWidget> extends State<T> {
  String get endpoint;
  RecordMap get parameters => {};
  bool get quotes => false;
  bool get purchases => false;
  final scroll = ScrollController();
  late CatalogPageState feed;
  Timer? _queryTimer;
  bool? chinese;
  String query = '';
  bool checking = false;
  String? refreshError;
  RecordMap get info => feed.metadata;
  List<RecordMap> get rows => feed.rows;

  @override
  void initState() {
    super.initState();
    feed = CatalogPageState(endpoint)..addListener(changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = RefugePreferences.of(context).values['translation'] ?? true;
    if (chinese == next) return;
    final first = chinese == null;
    chinese = next;
    unawaited(
      select(reset: false).then((_) {
        if (first && quotes && mounted) unawaited(recheck(force: false));
      }),
    );
  }

  void changed() {
    if (mounted) setState(() {});
  }

  void search(String value) {
    _queryTimer?.cancel();
    _queryTimer = Timer(Duration(milliseconds: value.isEmpty ? 0 : 155), () {
      if (!mounted || query == value.trim()) return;
      query = value.trim();
      select();
    });
  }

  Future<void> select({bool reset = true}) async {
    if (reset && scroll.hasClients && scroll.offset > 0) scroll.jumpTo(0);
    if (feed.method != endpoint) {
      checking = false;
      refreshError = null;
      feed.dispose();
      feed = CatalogPageState(endpoint)..addListener(changed);
    }
    await feed.select({'query': query, 'chinese': chinese, ...parameters});
  }

  Future<void> recheck({bool force = true}) async {
    if (checking) return;
    setState(() {
      checking = true;
      refreshError = null;
    });
    final current = feed;
    bool active() => mounted && identical(current, feed);
    try {
      await appMap(purchases ? 'market.offers' : 'market.refresh', {
        if (purchases && parameters['id'] != null) 'id': parameters['id'],
        'refresh': true,
        'force': force,
      });
      if (active()) await current.relabel();
      if (mounted &&
          force &&
          active() &&
          current.error == null &&
          !current.busy)
        _pricesChecked(context);
    } catch (e) {
      if (active() && (force || rows.isEmpty && info.isEmpty))
        refreshError = errorText(e);
    } finally {
      if (active()) setState(() => checking = false);
    }
  }

  List<Widget> result(
    Widget Function(BuildContext, RecordMap) buildRow, {
    bool cards = false,
    double insetBy = 16,
  }) {
    final state = feed;
    final current = rows;
    return [
      if (refreshError != null)
        inset(RequestStatus(error: refreshError, onRetry: recheck)),
      if (state.error != null || current.isEmpty)
        inset(
          RequestStatus(
            error: state.error,
            empty: current.isEmpty,
            busy: state.busy,
            onRetry: state.relabel,
          ),
        ),
      _groupSliver(
        current,
        buildRow,
        cards: cards,
        insetBy: insetBy,
        more: !state.hasMore || state.busy || state.error != null
            ? null
            : () {
                if (mounted && identical(current, rows))
                  unawaited(state.next());
              },
      ),
      if (state.busy && state.hasMore)
        inset(const Center(child: CupertinoActivityIndicator())),
    ];
  }

  @override
  void dispose() {
    _queryTimer?.cancel();
    scroll.dispose();
    feed.dispose();
    super.dispose();
  }
}

class _TerminalTools extends StatelessWidget {
  const _TerminalTools();
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final entries = <(String, Widget, Widget)>[
      (
        '改船',
        GlyphIcon(RefugeGlyphs.loadout, color: cs.primary, size: 23),
        const LoadoutPage(),
      ),
      (
        '贸易行情',
        Icon(CupertinoIcons.chart_bar_alt_fill, color: cs.primary, size: 22),
        const _TradePage(),
      ),
      (
        '矿物精炼',
        Icon(CupertinoIcons.hexagon, color: cs.primary, size: 23),
        const _MiningPage(),
      ),
      (
        '制造蓝图',
        GlyphIcon(RefugeGlyphs.tools, color: cs.primary, size: 22),
        const TerminalPage(kind: 'blueprints', root: false),
      ),
      (
        '任务数据库',
        Icon(CupertinoIcons.doc_text, color: cs.primary, size: 22),
        const TerminalPage(kind: 'missions', root: false),
      ),
      (
        '手机互联',
        Icon(
          CupertinoIcons.antenna_radiowaves_left_right,
          color: cs.primary,
          size: 23,
        ),
        const GameDashboard(),
      ),
    ];
    return LayoutBuilder(
      builder: (c, b) {
        final scale = MediaQuery.textScalerOf(c).scale(1);
        final wide = b.maxWidth > 720 * scale;
        final columns = wide
            ? 6
            : b.maxWidth / scale < 340
            ? 2
            : 3;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (name, icon, target) in entries)
              SizedBox(
                width: (b.maxWidth - 8 * (columns - 1)) / columns - .05,
                child: prism.Card(
                  onPressed: () => openPage(context, target),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 11,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      icon,
                      const SizedBox(height: 6),
                      RefugeText(
                        name,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                          color: cs.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ActiveFilters extends StatelessWidget {
  const _ActiveFilters({
    required this.filters,
    required this.facets,
    required this.remove,
  });
  final RecordMap filters;
  final List<RecordMap> facets;
  final ValueChanged<String?> remove;
  String name(String key) {
    const labels = {
      'share': '可共享',
      'schematics': '有蓝图奖励',
      'cargo': '有交货要求',
      'rewardSort': '报酬优先',
      'rewardOnly': '任务奖励蓝图',
    };
    if (labels[key] != null) return labels[key]!;
    final facet = facets.where((r) => r['id'] == key).firstOrNull;
    final entry = records(
      facet?['values'],
    ).where((r) => r['id'] == filters[key]).firstOrNull;
    final value = entry == null ? field(filters, key) : field(entry, 'name');
    return key == 'category' ? _blueprintCategory(value) : value;
  }

  @override
  Widget build(BuildContext context) => RefugeActiveFilters(
    values: {for (final key in filters.keys) key: name(key)},
    onRemove: remove,
  );
}

class _FieldMessage extends StatelessWidget {
  const _FieldMessage(this.text, {this.action, this.retry});
  final String text;
  final String? action;
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    child: Row(
      children: [
        Expanded(child: RefugeText(text, style: _small(context))),
        if (action != null && retry != null)
          CupertinoButton(
            padding: const EdgeInsets.only(left: 8),
            onPressed: retry,
            child: RefugeText(
              action!,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
      ],
    ),
  );
}
