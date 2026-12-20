part of 'hangar_page.dart';

const _eventNames = {
  'CREATED': '购买物品',
  'RECLAIMED': '回收物品',
  'CONSUMED': '消耗',
  'APPLIED_UPGRADE': '应用升级',
  'BUYBACK': '回购',
  'GIFT': '赠送',
  'GIFT_CLAIMED': '礼物已领取',
  'GIFT_CANCELLED': '礼物已召回',
  'NAME_CHANGE': '舰船改名',
  'NAME_CHANGE_RECLAIMED': '撤销改名',
  'GIVEAWAY': '获赠物品',
  'UNKNOWN': '其他',
};

class _PledgeLogPage extends StatefulWidget {
  const _PledgeLogPage({this.id});
  final int? id;
  @override
  State<_PledgeLogPage> createState() => _PledgeLogPageState();
}

class _LogList extends StatelessWidget {
  const _LogList({
    required this.listKey,
    required this.count,
    required this.more,
    required this.loadMore,
    required this.itemBuilder,
  });
  final Key listKey;
  final int count;
  final bool more;
  final Future<void> Function() loadMore;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => ListView.builder(
    key: listKey,
    padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
    itemCount: count + (more ? 1 : 0),
    itemBuilder: (c, i) {
      if (i < count) return itemBuilder(c, i);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (c.mounted) unawaited(loadMore());
      });
      return const Padding(
        padding: EdgeInsets.all(12),
        child: CupertinoActivityIndicator(),
      );
    },
  );
}

class _PledgeLogPageState extends State<_PledgeLogPage> {
  List<_Row> rows = [];
  List<dynamic> types = [];
  String query = '', error = '';
  String? kind, expanded;
  int epoch = 0, total = 0, revision = 0;
  bool loading = true, paging = false, pageFailed = false;
  bool stale = false;

  @override
  void initState() {
    super.initState();
    _load(refresh: true);
  }

  Future<_Row> chunk(int offset, {bool cached = true}) =>
      appMap('hangar.logs', {
        'id': widget.id,
        'cacheOnly': cached,
        'query': query,
        'kind': kind,
        'offset': offset,
      });

  Future<void> _load({bool refresh = false, bool manual = false}) async {
    final generation = ++epoch;
    bool current() => mounted && generation == epoch;
    setState(() {
      loading = true;
      error = '';
      if (!refresh) {
        rows = [];
        total = 0;
        expanded = null;
      }
      paging = false;
      pageFailed = false;
    });
    try {
      if (rows.isEmpty) {
        final saved = await chunk(0);
        if (!current()) return;
        setState(() {
          rows = _rows(saved['items']);
          total = saved['total'] as int? ?? 0;
          types = saved['types'] as List? ?? [];
        });
      }
      if (!refresh) return;
      final fresh = await chunk(0, cached: false);
      if (!current()) return;
      final next = [..._rows(fresh['items'])];
      final size = fresh['total'] as int? ?? next.length;
      // Keep the visible extent when a foreground refresh updates a long feed.
      while (next.length < rows.length && next.length < size) {
        final page = await chunk(next.length);
        if (!current()) return;
        final items = _rows(page['items']);
        if (items.isEmpty) break;
        next.addAll(items);
      }
      setState(() {
        revision++;
        stale = false;
        paging = false;
        rows = next;
        total = size;
        types = fresh['types'] as List? ?? [];
      });
    } catch (e) {
      if (!current()) return;
      if (e is PlatformException && e.code == 'rsi_session_expired') {
        const SessionReadStatus(expired: true).dispatch(context);
      }
      setState(() {
        stale = true;
        // Keep the timeline and any open entry anchored after background failure.
        if (rows.isEmpty) {
          error = '暂时无法更新机库日志';
        } else if (manual) {
          error = '显示上次的机库日志';
        }
      });
    } finally {
      if (current()) setState(() => loading = false);
    }
  }

  Future<void> _more() async {
    if (paging || rows.length >= total) return;
    final generation = epoch, version = revision;
    bool current() => mounted && generation == epoch && version == revision;
    paging = true;
    try {
      final page = await chunk(rows.length);
      if (!current()) return;
      final items = _rows(page['items']);
      setState(() {
        rows = [...rows, ...items];
        total = items.isEmpty ? rows.length : page['total'] as int;
      });
    } catch (e) {
      if (current())
        setState(() {
          error = '暂时无法更新机库日志';
          pageFailed = true;
        });
    } finally {
      if (current()) paging = false;
    }
  }

  DateTime? date(_Row row) {
    final time = row['time'] as int?;
    return time == null || time <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(time);
  }

  String day(_Row row) {
    final d = date(row);
    return d == null ? '日期未知' : '${d.year}年${d.month}月${d.day}日';
  }

  @override
  Widget build(BuildContext c) => VisiblePageRefresh(
    onRefresh: () => _load(refresh: true),
    child: _panel(
      c,
      '机库日志',
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
            child: CupertinoSearchTextField(
              placeholder: interfaceLabel(c, '搜索机库日志'),
              onChanged: (value) {
                query = value;
                _load();
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Expanded(child: _muted(c, '共 $total 条')),
                refugeCatalogTool(
                  c,
                  _eventNames[kind] ?? kind ?? '事件类型',
                  RefugeGlyphs.filter,
                  () async {
                    final choice = await _choose<String>(c, '事件类型', {
                      '': '全部',
                      for (final t in types)
                        t.toString(): _eventNames[t] ?? t.toString(),
                    }, kind ?? '');
                    if (mounted && choice != null) {
                      kind = choice.isEmpty ? null : choice;
                      _load();
                    }
                  },
                ),
                const SizedBox(width: 6),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(44, 44),
                  onPressed: loading
                      ? null
                      : () => _load(refresh: true, manual: true),
                  child: Icon(
                    stale
                        ? CupertinoIcons.refresh_circled
                        : CupertinoIcons.refresh,
                    size: 20,
                    semanticLabel: interfaceLabel(c, '刷新'),
                  ),
                ),
              ],
            ),
          ),
          if (error.isNotEmpty && rows.isNotEmpty) _muted(c, error),
          Expanded(
            child: rows.isEmpty
                ? Center(
                    child: loading
                        ? const CupertinoActivityIndicator()
                        : RefugeText(error.isNotEmpty ? error : '没有符合条件的记录'),
                  )
                : _LogList(
                    listKey: ValueKey((kind, query)),
                    count: rows.length,
                    more: rows.length < total && !pageFailed,
                    loadMore: _more,
                    itemBuilder: (c, i) {
                      final row = rows[i], key = _s(row['id'], '$i');
                      final d = date(row);
                      final time = d == null
                          ? ''
                          : '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (i == 0 || day(rows[i - 1]) != day(row))
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 12,
                                bottom: 9,
                              ),
                              child: RefugeText(
                                day(row),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: _sub(c),
                                ),
                              ),
                            ),
                          _TimelineEvent(
                            row: row,
                            time: time,
                            global: widget.id == null,
                            connected:
                                i + 1 < rows.length &&
                                day(row) == day(rows[i + 1]),
                            expanded: key == expanded,
                            toggle: () => setState(
                              () => expanded = expanded == key ? null : key,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
  );
}

class _TimelineEvent extends StatelessWidget {
  const _TimelineEvent({
    required this.row,
    required this.time,
    required this.global,
    required this.connected,
    required this.expanded,
    required this.toggle,
  });
  final _Row row;
  final String time;
  final bool global, connected, expanded;
  final VoidCallback toggle;

  @override
  Widget build(BuildContext c) {
    final type = row['type'];
    final color = type == 'RECLAIMED'
        ? prism.Theme.of(c).colorScheme.tertiary
        : _accent(c);
    final icon = switch (type) {
      'CREATED' => CupertinoIcons.bag,
      'RECLAIMED' => CupertinoIcons.arrow_2_circlepath,
      'CONSUMED' => CupertinoIcons.check_mark_circled,
      'APPLIED_UPGRADE' => CupertinoIcons.chevron_up,
      'GIFT' || 'GIFT_CLAIMED' || 'GIVEAWAY' => CupertinoIcons.gift,
      'BUYBACK' => CupertinoIcons.cart,
      'GIFT_CANCELLED' => CupertinoIcons.arrow_uturn_left,
      'NAME_CHANGE' || 'NAME_CHANGE_RECLAIMED' => CupertinoIcons.pencil,
      _ => CupertinoIcons.clock,
    };
    final reason = _s(row['reason'], ''),
        source = _s(row['source'], ''),
        who = _s(row['operator'], '');
    final summary = switch (type) {
      'GIFT' when who.isNotEmpty => '赠送给 $who',
      'GIFT_CLAIMED' when who.isNotEmpty => '$who 领取了礼物',
      'CONSUMED' when source.isNotEmpty => '用于物品 #$source',
      'APPLIED_UPGRADE' when reason.isNotEmpty => '使用 $reason',
      'NAME_CHANGE' when source.isNotEmpty => '命名为「$source」',
      'NAME_CHANGE_RECLAIMED' when source.isNotEmpty => '释放名称「$source」',
      _ => reason,
    };
    final detail = <String, dynamic>{
      '物品名称': row['name'],
      '物品编号': row['target'],
      (type == 'APPLIED_UPGRADE' ? 'CCU 编号' : '来源'): source,
      (type == 'APPLIED_UPGRADE' ? '使用的 CCU' : '原因'): reason,
      '订单号': row['order'],
      '操作人': who,
      if (type == 'UNKNOWN') '原始记录': row['raw'],
    }..removeWhere((k, v) => _s(v, '').isEmpty);
    final amountLabel = switch (type) {
      'CREATED' => '购买价值',
      'RECLAIMED' => '回收金额',
      'APPLIED_UPGRADE' => '升级后价值',
      _ => '物品价值',
    };
    return Stack(
      children: [
        if (connected)
          Positioned(
            top: 36,
            bottom: 2,
            left: 15,
            width: 1,
            child: ColoredBox(
              color: prism.Theme.of(c).colorScheme.outlineVariant,
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            children: [
              Semantics(
                button: true,
                expanded: expanded,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: toggle,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          color: color.withValues(alpha: .10),
                        ),
                        child: Icon(icon, color: color, size: 18),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: RefugeText(
                                    _eventNames[type] ?? _s(type),
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                RefugeText(
                                  time,
                                  style: TextStyle(
                                    color: _sub(c),
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  expanded
                                      ? CupertinoIcons.chevron_up
                                      : CupertinoIcons.chevron_down,
                                  size: 12,
                                  color: _sub(c),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            RefugeText(
                              _s(row['name']),
                              style: const TextStyle(fontSize: 14),
                            ),
                            if (summary.isNotEmpty)
                              RefugeText(
                                summary,
                                style: TextStyle(fontSize: 13, color: _sub(c)),
                              ),
                            if (row['price'] != null ||
                                global && row['target'] != null)
                              Wrap(
                                spacing: 10,
                                children: [
                                  if (row['price'] != null)
                                    RefugeText(
                                      '$amountLabel ${_usd(row['price']).replaceFirst(RegExp(r'\.00$'), '')}',
                                      style: TextStyle(
                                        color: color,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  if (global && row['target'] != null)
                                    RefugeText(
                                      '#${row['target']}',
                                      style: TextStyle(
                                        color: _sub(c),
                                        fontSize: 12,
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
              ),
              if (expanded)
                Container(
                  margin: const EdgeInsets.only(left: 44, top: 8),
                  padding: const EdgeInsets.all(10),
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: CupertinoColors.tertiarySystemFill.resolveFrom(c),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final field in detail.entries)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              RefugeText(
                                field.key,
                                style: TextStyle(fontSize: 11, color: _sub(c)),
                              ),
                              const SizedBox(height: 2),
                              prism.SelectableText(
                                field.value.toString(),
                                style: TextStyle(fontSize: 13, color: _text(c)),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GameLogs extends StatefulWidget {
  const _GameLogs();
  @override
  State<_GameLogs> createState() => _GameLogsState();
}

class _GameLogsState extends State<_GameLogs> {
  List<dynamic> types = [];
  _Row data = {};
  String query = '', error = '';
  String? kind, level;
  bool fetching = false;
  int days = 0, expanded = -1, sequence = 0;
  bool opened = false, loading = false;
  @override
  void dispose() {
    unawaited(
      appCall<dynamic>('hangar.gameClose').catchError((_) {
        return null;
      }),
    );
    super.dispose();
  }

  Future<void> _openFile(bool reload) async {
    if (loading) return;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final m = await appMap('hangar.gameOpen', {'reload': reload});
      if (!mounted || m['cancelled'] == true) return;
      setState(() {
        types = m['types'] as List? ?? [];
        opened = true;
        kind = null;
      });
      await _page();
    } catch (e) {
      if (mounted) setState(() => error = _error(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _page({bool append = false}) async {
    final old = _rows(data['events']);
    if (append && (fetching || old.length >= (data['total'] as int? ?? 0)))
      return;
    setState(() {
      fetching = true;
      error = '';
      if (!append) {
        data = {};
        expanded = -1;
      }
    });
    final seq = ++sequence, now = DateTime.now();
    final since = days == 0
        ? null
        : (days == 1
                  ? DateTime(now.year, now.month, now.day)
                  : now.subtract(Duration(days: days)))
              .toUtc()
              .toIso8601String();
    try {
      final m = await appMap('hangar.gamePage', {
        'query': query,
        'type': kind,
        'level': level,
        'since': since,
        'offset': append ? old.length : 0,
      });
      if (mounted && seq == sequence)
        setState(() {
          data = {
            ...m,
            'events': [if (append) ...old, ..._rows(m['events'])],
          };
          error = '';
        });
    } catch (e) {
      if (mounted && seq == sequence) setState(() => error = _error(e));
    } finally {
      if (mounted && seq == sequence) setState(() => fetching = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final events = _rows(data['events']), total = data['total'] as int? ?? 0;
    return _screen(
      c,
      '游戏日志',
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 8,
              children: [
                _pill(c, '选择日志文件', loading ? null : () => _openFile(false)),
                if (opened)
                  _pill(c, '重新读取', loading ? null : () => _openFile(true)),
              ],
            ),
          ),
          if (!opened) _muted(c, '选择 LIVE/Game.log 或 LogBackups 中的日志。'),
          if (loading) const CupertinoActivityIndicator(),
          if (error.isNotEmpty) _muted(c, error),
          if (opened) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: CupertinoSearchTextField(
                placeholder: interfaceLabel(c, '搜索日志'),
                onChanged: (s) {
                  query = s;
                  _page();
                },
              ),
            ),
            Wrap(
              spacing: 5,
              children: [
                _pill(c, kind ?? '事件类型', () async {
                  final s = await _choose(c, '事件类型', {
                    '': '全部类型',
                    for (final v in types) v.toString(): v.toString(),
                  }, kind ?? '');
                  if (s != null && mounted) {
                    kind = s.isEmpty ? null : s;
                    _page();
                  }
                }),
                _pill(c, level ?? '级别', () async {
                  final s = await _choose(c, '级别', {
                    '': '全部级别',
                    for (final v in [
                      'Notice',
                      'Warning',
                      'Error',
                      'Info',
                      'Debug',
                    ])
                      v: v,
                  }, level ?? '');
                  if (s != null && mounted) {
                    level = s.isEmpty ? null : s;
                    _page();
                  }
                }),
                _pill(
                  c,
                  {0: '全部时间', 1: '今天', 7: '近 7 天', 30: '近 30 天'}[days]!,
                  () async {
                    final d = await _choose(c, '时间', {
                      0: '全部时间',
                      1: '今天',
                      7: '近 7 天',
                      30: '近 30 天',
                    }, days);
                    if (d != null && mounted) {
                      days = d;
                      _page();
                    }
                  },
                ),
              ],
            ),
            _muted(c, '共 $total 条'),
            Expanded(
              child: _LogList(
                listKey: ValueKey((query, kind, level, days)),
                loadMore: () => _page(append: true),
                count: events.length,
                more: events.length < total && error.isEmpty,
                itemBuilder: (c, i) {
                  final r = events[i];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _tile(
                        c,
                        _s(r['type']),
                        subtitle: '${r['time']}  ${r['level']}',
                        tap: () =>
                            setState(() => expanded = expanded == i ? -1 : i),
                      ),
                      if (expanded == i)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: RefugeText(_s(r['text'])),
                        ),
                      _line(c),
                    ],
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}
