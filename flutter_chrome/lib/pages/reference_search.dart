part of 'secondary_pages.dart';

const _referenceLabels = <String, String>{
  ..._categories,
  'missions': '任务',
  'blueprints': '蓝图',
  'commodities': '货物行情',
  'minerals': '矿物',
  'retail': '购租',
};
String _referenceName(RecordMap row) =>
    _referenceLabels[field(row, 'category')] ??
    _referenceLabels[field(row, 'kind')] ??
    '';

Future<void> _openReference(BuildContext c, RecordMap row) async {
  FocusScope.of(c).unfocus();
  if (row['kind'] == 'retail') {
    await openPage(c, _RetailArticle(row));
    return;
  }
  if (row['kind'] == 'minerals') {
    await openPage(c, _OrePage(row));
    return;
  }
  if (row['kind'] == 'commodities') {
    await openPage(c, _CargoPage(row));
    return;
  }
  await openPage(
    c,
    RecordDetailPage(
      kind: field(row, 'kind', 'terminal'),
      id: field(row, 'id'),
      title: field(row, 'name'),
      seed: row,
    ),
  );
}

class _ReferenceTile extends StatelessWidget {
  const _ReferenceTile(this.row, {required this.onTap});
  final RecordMap row;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final name = field(row, 'name');
    final image = field(row, 'imageUrl');
    final label = _referenceName(row);
    final kind = field(row, 'kind');
    final en = field(row, 'originalName');
    final subtitle = field(row, 'subtitle');
    final info = subtitle == '—' || subtitle == name ? '' : subtitle;
    final icon = switch (kind) {
      'missions' => CupertinoIcons.doc_text,
      'blueprints' => CupertinoIcons.hammer,
      'commodities' => CupertinoIcons.chart_bar,
      'minerals' => CupertinoIcons.hexagon,
      _ => CupertinoIcons.cube,
    };
    final caption = [
      if (label.isNotEmpty) interfaceLabel(context, label),
      if (info.isNotEmpty) info else if (en != name) en,
    ].join('  ');
    final fallback = Icon(icon, size: 22, color: cs.primary);
    return CupertinoButton(
      onPressed: onTap,
      padding: const EdgeInsets.fromLTRB(12, 9, 13, 9),
      child: Row(
        children: [
          ClipRSuperellipse(
            borderRadius: BorderRadius.circular(10),
            child: ColoredBox(
              color: cs.surfaceContainerHigh,
              child: SizedBox.square(
                dimension: 46,
                child: field(row, 'photo').isNotEmpty
                    ? _InventoryPhoto(row, pixels: 150)
                    : image.startsWith('https://')
                    ? networkPhoto(
                        image,
                        fit: field(row, 'category') == 'VEHICLES'
                            ? BoxFit.cover
                            : BoxFit.contain,
                        cacheWidth: 160,
                        errorBuilder: (_, _, _) => fallback,
                      )
                    : fallback,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                    fontSize: 15,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (caption.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    caption,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 7),
          Icon(
            CupertinoIcons.chevron_forward,
            size: 14,
            color: cs.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

Widget _referenceList(
  List<RecordMap> rows, {
  VoidCallback? after,
  VoidCallback? next,
}) => SliverPadding(
  padding: const EdgeInsets.symmetric(horizontal: 16),
  sliver: SliverList.builder(
    itemCount: rows.length,
    itemBuilder: (c, i) {
      if (next != null && i == math.max(0, rows.length - 6)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (c.mounted) next();
        });
      }
      final row = rows[i];
      return prism.LiquidGlassSource(
        child: _ReferenceListRow(
          first: i == 0,
          last: i == rows.length - 1,
          dividerInset: 70,
          child: _ReferenceTile(
            row,
            onTap: () async {
              await _openReference(c, row);
              if (c.mounted) after?.call();
            },
          ),
        ),
      );
    },
  ),
);

class _LibraryPage extends StatefulWidget {
  const _LibraryPage();
  @override
  State<_LibraryPage> createState() => _LibraryState();
}

class _LibraryState extends State<_LibraryPage> {
  int tab = 0;
  bool? chinese;
  RecordMap? data;
  String? error;
  int request = 0;
  String query = '';
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = RefugePreferences.of(context).values['translation'] ?? true;
    if (chinese == next) return;
    chinese = next;
    load();
  }

  Future<void> load() async {
    final serial = ++request;
    try {
      final result = await appMap('terminal.library', {'chinese': chinese});
      if (!mounted || serial != request) return;
      setState(() {
        if (data == null &&
            records(result['saved']).isEmpty &&
            records(result['recent']).isNotEmpty)
          tab = 1;
        data = result;
        error = null;
      });
    } catch (e) {
      if (mounted && serial == request) setState(() => error = errorText(e));
    }
  }

  Future<void> clear() async {
    if (!await confirmAction(context, '清空最近浏览', '保留所有收藏。', '清空') || !mounted)
      return;
    try {
      await appMap('terminal.clearRecent');
      if (mounted) await load();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext c) {
    final items = records(data?[tab == 0 ? 'saved' : 'recent']);
    String fold(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), '');
    final q = fold(query);
    final rows = items
        .where(
          (e) =>
              q.isEmpty ||
              [
                field(e, 'name'),
                field(e, 'originalName'),
                field(e, 'subtitle'),
                _referenceName(e),
              ].any((v) => fold(v).contains(q)),
        )
        .toList();
    return SecondaryPage(
      title: '资料夹',
      back: true,
      searchLabel: '搜索资料夹',
      onQuery: (v) => setState(() => query = v),
      slivers: [
        inset(
          RefugeSegments(
            labels: const ['收藏', '最近浏览'],
            value: tab,
            onChanged: (v) => setState(() => tab = v),
          ),
          top: 0,
          bottom: 8,
        ),
        if (error != null)
          inset(RequestStatus(error: error, onRetry: load))
        else if (data == null)
          inset(const Center(child: CupertinoActivityIndicator()))
        else if (rows.isEmpty)
          inset(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Column(
                children: [
                  Icon(
                    tab == 0 ? CupertinoIcons.bookmark : CupertinoIcons.clock,
                    size: 36,
                    color: prism.Theme.of(c).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  RefugeText(
                    q.isNotEmpty
                        ? '没有符合条件的结果'
                        : tab == 0
                        ? '轻点详情页的书签即可收藏'
                        : '还没有浏览记录',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      color: prism.Theme.of(c).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          )
        else ...[
          _referenceList(rows, after: load),
          if (tab == 1 && q.isEmpty)
            inset(
              CupertinoButton(
                onPressed: clear,
                child: const RefugeText('清空最近浏览'),
              ),
            ),
        ],
      ],
    );
  }
}

class _DiscoveryResults extends StatelessWidget {
  const _DiscoveryResults({
    required this.state,
    required this.scope,
    required this.onScope,
  });
  final CatalogPageState state;
  final String scope;
  final ValueChanged<String> onScope;
  @override
  Widget build(BuildContext c) {
    final counts = state.metadata['counts'] as RecordMap? ?? {};
    final rows = state.rows;
    final caption = _referenceLabels[scope] ?? '全部';
    return SliverMainAxisGroup(
      slivers: [
        inset(
          Row(
            children: [
              Expanded(
                child: RefugeText(
                  '搜索结果',
                  style: TextStyle(
                    color: prism.Theme.of(c).colorScheme.onSurface,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (counts.length > 1 || scope.isNotEmpty)
                refugeCatalogTool(c, caption, RefugeGlyphs.filter, () async {
                  final choice = await chooseItem(c, '搜索范围', [
                    for (final key in [
                      '',
                      ..._referenceLabels.keys.where(counts.containsKey),
                    ])
                      {
                        'id': key,
                        'name':
                            interfaceLabel(c, _referenceLabels[key] ?? '全部') +
                            '  ' +
                            (counts[key] ??
                                    counts.values.whereType<int>().fold<int>(
                                      0,
                                      (a, b) => a + b,
                                    ))
                                .toString(),
                      },
                  ], scope);
                  if (c.mounted && choice != null) onScope(choice);
                }),
            ],
          ),
          top: 0,
          bottom: 6,
          horizontal: 24,
        ),
        if (state.error != null)
          inset(RequestStatus(error: state.error, onRetry: state.relabel)),
        if (state.busy && rows.isEmpty)
          inset(const Center(child: CupertinoActivityIndicator())),
        if (rows.isEmpty && !state.busy && state.error == null)
          inset(
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: RefugeText('没有符合条件的结果'),
              ),
            ),
          ),
        _referenceList(
          rows,
          next: state.hasMore && !state.busy && state.error == null
              ? () {
                  if (identical(rows, state.rows)) unawaited(state.next());
                }
              : null,
        ),
        if (state.busy && rows.isNotEmpty)
          inset(const Center(child: CupertinoActivityIndicator())),
      ],
    );
  }
}

mixin _SavedReference<T extends StatefulWidget> on State<T> {
  int _saveGeneration = 0;
  String get libraryKind;
  String? libraryId;
  bool saved = false, saving = false;
  Future<void> register(String id) async {
    if (id.isEmpty || libraryId != null) return;
    libraryId = id;
    final current = ++_saveGeneration;
    try {
      final value = await appMap('terminal.visit', {
        'kind': libraryKind,
        'id': id,
      });
      if (mounted && libraryId == id && !saving && current == _saveGeneration)
        setState(() => saved = value['saved'] == true);
    } catch (_) {
      /* Reading the article must not depend on the shelf. */
    }
  }

  Future<void> bookmark() async {
    if (saving || libraryId == null) return;
    ++_saveGeneration;
    setState(() => saving = true);
    try {
      final result = await appMap('terminal.bookmark', {
        'kind': libraryKind,
        'id': libraryId,
        'saved': !saved,
      });
      if (mounted) setState(() => saved = result['saved'] == true);
    } catch (e) {
      if (mounted) await notice(context, '保存失败', errorText(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  List<PageAction> get saveActions => [
    if (libraryId != null)
      PageAction(
        label: saved ? '取消收藏' : '收藏',
        icon: saved ? 'bookmarked' : 'bookmark',
        onPressed: saving ? null : bookmark,
      ),
  ];
}
