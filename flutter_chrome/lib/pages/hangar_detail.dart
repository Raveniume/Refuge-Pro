part of 'hangar_page.dart';

Widget _value(BuildContext c, String label, dynamic value) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
  child: OverflowBar(
    alignment: MainAxisAlignment.spaceBetween,
    overflowAlignment: OverflowBarAlignment.end,
    spacing: 10,
    overflowSpacing: 4,
    children: [
      RefugeText(label, style: TextStyle(color: _sub(c))),
      RefugeText(
        _s(value),
        textAlign: TextAlign.end,
        style: TextStyle(color: _text(c)),
      ),
    ],
  ),
);

class _Detail extends StatefulWidget {
  const _Detail({
    required this.r,
    required this.members,
    required this.account,
    required this.after,
  });
  final _Row r;
  final List<_Row> members;
  final String? account;
  final Future<void> Function() after;
  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  late _Row r = widget.r;
  late List<_Row> members = widget.members;
  String? get account => widget.account;
  Future<void> Function() get after => widget.after;
  bool fetching = false;
  _Row vehicleIds = {};
  int linksRevision = 0;

  Future<void> resolveVehicles() async {
    final ticket = ++linksRevision;
    final names = {
      if (r['upgrade'] == true) ...[r['rawFrom'], r['rawTo']],
      for (final entry in _rows(r['entries'])) entry['vehicle'],
      ...(r['shipNames'] as List? ?? const []),
    }.whereType<String>().where((e) => e.isNotEmpty).toList();
    if (names.isEmpty) return;
    try {
      final result = await appMap('terminal.vehicleLinks', {'names': names});
      if (mounted && ticket == linksRevision)
        setState(() => vehicleIds = result);
    } on Exception {
      // The pledge stays available while the ship catalogue is unavailable.
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(resolveVehicles());
    unawaited(revalidate());
  }

  Future<void> revalidate() async {
    if (fetching || account == null || (r['id'] as int? ?? 0) <= 0) return;
    fetching = true;
    try {
      final raw = await appMap('hangar.detail', {
        'id': r['id'],
        'account': account,
        'translate':
            context
                .getInheritedWidgetOfExactType<RefugePreferences>()
                ?.values['translation'] ??
            true,
      });
      if (mounted && raw['item'] is _Row) {
        setState(() {
          r = raw['item'] as _Row;
          members = _rows(raw['members']);
        });
        unawaited(resolveVehicles());
      }
    } on Exception {
      /* Retain this pledge's last verified information. */
    } finally {
      fetching = false;
    }
  }

  @override
  Widget build(BuildContext c) {
    final gifted = r['status'] == 'Gifted', id = r['id'] as int? ?? 0;
    final upgrade = r['upgrade'] == true;
    final entries = _rows(r['entries']);
    final fallbackVehicle =
        entries.every((e) => e['vehicle'] == null) && !upgrade
        ? vehicleIds.values.toSet().singleOrNull
        : null;
    final module = upgrade
        ? entries
              .where((e) => e['upgradeModule'] == true && e['image'] != null)
              .firstOrNull
        : null;
    final extras = entries.where((e) => !upgrade || e['upgradeModule'] != true);
    Widget button(String label, Glyph icon, VoidCallback? tap) => Expanded(
      child: Semantics(
        button: true,
        label: interfaceLabel(c, label),
        enabled: tap != null,
        onTap: tap,
        child: ExcludeSemantics(
          child: CupertinoButton(
            padding: const EdgeInsets.symmetric(vertical: 6),
            onPressed: tap,
            child: GlyphIcon(
              icon,
              size: 22,
              color: tap == null ? _sub(c).withValues(alpha: .45) : _text(c),
            ),
          ),
        ),
      ),
    );
    Widget capsule(List<Widget> children) {
      final child = SizedBox(
        height: 48,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
      if (prism.LiquidGlassScope.of(c)) {
        return prism.LiquidGlass(
          style: prism.LiquidGlassStyle.toolbarButton(
            prism.Theme.of(c).colorScheme,
            overSheet: true,
          ),
          borderRadius: BorderRadius.circular(27),
          child: child,
        );
      }
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(27),
          color: prism.Theme.of(c).brightness == Brightness.dark
              ? const Color(0xff414144)
              : prism.Theme.of(c).colorScheme.surfaceContainerHigh,
        ),
        child: child,
      );
    }

    Future<void> change(String action) async {
      final changed = await _push<bool>(
        c,
        _PledgeForm(r: r, members: members, account: account, action: action),
      );
      if (changed == true) {
        if (c.mounted) Navigator.pop(c);
        unawaited(after());
      }
    }

    return VisiblePageRefresh(
      onRefresh: revalidate,
      child: RefugeSheetPanel(
        title: '物品详情',
        edgeColor: _hangarSheetColor(c, widget),
        body: SizedBox.expand(
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Positioned.fill(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 90),
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _image(
                          c,
                          r['image'],
                          side: 120,
                          m80: _s(r['original']).toUpperCase() == 'M80',
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              RefugeText(
                                _s(r['name']),
                                style: TextStyle(
                                  color: _text(c),
                                  fontSize: 17,
                                  height: 22 / 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (r['original'] != null &&
                                  r['original'] != '—' &&
                                  r['original'] != r['name'])
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: _muted(c, _s(r['original'])),
                                ),
                              if (id > 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: _muted(c, '#$id'),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 22,
                        horizontal: 8,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final m in [
                            (
                              members.length > 1 ? '单件可融' : '可融',
                              r['price'],
                              _text(c),
                            ),
                            ('当前', r['current'], _text(c)),
                            (
                              '节约',
                              r['savings'],
                              CupertinoColors.systemGreen.resolveFrom(c),
                            ),
                          ])
                            Expanded(
                              child: Column(
                                children: [
                                  RefugeText(
                                    _s(m.$2),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 17,
                                      height: 22 / 17,
                                      fontWeight: FontWeight.w700,
                                      color: m.$3,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  RefugeText(
                                    m.$1,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 17 / 12,
                                      color: _sub(c),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (fallbackVehicle is String)
                      _ShipShortcut(fallbackVehicle, '载具资料'),
                    if (upgrade ||
                        entries.isNotEmpty ||
                        (r['contains'] as List? ?? []).isNotEmpty) ...[
                      _title(upgrade ? '升级包含' : '包含物品'),
                      if (upgrade) ...[
                        _UpgradeIllustration(
                          item: r,
                          image: module?['image'],
                          vehicleIds: vehicleIds,
                        ),
                        _line(c, inset: 0),
                      ],
                      for (final (index, entry) in extras.indexed) ...[
                        if (index > 0) _line(c, inset: 15),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 9,
                          ),
                          child: Row(
                            children: [
                              if (entry['image'] != null) ...[
                                _image(
                                  c,
                                  entry['image'],
                                  side: 120,
                                  height: 80,
                                ),
                                const SizedBox(width: 12),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (vehicleIds[entry['vehicle']]
                                        case final String id)
                                      _ShipShortcut(id, _s(entry['title']))
                                    else
                                      RefugeText(
                                        _s(entry['title']),
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    if ([
                                      entry['kind'],
                                      entry['subtitle'],
                                      entry['value'],
                                    ].any(
                                      (v) => _s(v, '').isNotEmpty && v != '—',
                                    ))
                                      _muted(
                                        c,
                                        [
                                              entry['kind'],
                                              entry['subtitle'],
                                              entry['value'],
                                            ]
                                            .where(
                                              (v) =>
                                                  _s(v, '').isNotEmpty &&
                                                  v != '—',
                                            )
                                            .join('  '),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      for (final name in r['contains'] as List? ?? [])
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: RefugeText(_s(name)),
                        ),
                    ],
                    const SizedBox(height: 18),
                    Column(
                      children: [
                        _value(c, '保险', r['insurance']),
                        _line(c),
                        _value(c, '类型', r['type']),
                        _line(c),
                        _value(c, '状态', switch (r['status']) {
                          'Attributed' => '在库',
                          'Gifted' => '已赠送',
                          final status => status,
                        }),
                        _line(c),
                        _value(c, '入库日期', r['date']),
                        if (id > 0) ...[_line(c), _value(c, '机库编号', '#$id')],
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  MediaQuery.sizeOf(c).width * .09,
                  6,
                  MediaQuery.sizeOf(c).width * .09,
                  12,
                ),
                child: LayoutBuilder(
                  builder: (c, b) {
                    // 1 + 3 + 1. Every action is at least 48 logical pixels on supported phone widths.
                    final unit = ((b.maxWidth - 16) / 5)
                        .clamp(44.0, 48.0)
                        .toDouble();
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        SizedBox(
                          width: unit,
                          child: capsule([
                            button(
                              '日志',
                              RefugeGlyphs.log,
                              id > 0
                                  ? () => _showHangarSheet(
                                      c,
                                      _PledgeLogPage(id: id),
                                    )
                                  : null,
                            ),
                          ]),
                        ),
                        SizedBox(
                          width: unit * 3,
                          child: capsule([
                            button(
                              gifted ? '召回' : '赠送',
                              gifted ? RefugeGlyphs.reset : RefugeGlyphs.gift,
                              id > 0 && (gifted || r['gift'] == true)
                                  ? () => change(gifted ? 'recall' : 'gift')
                                  : null,
                            ),
                            button(
                              '官网',
                              RefugeGlyphs.external,
                              () => _open(
                                c,
                                'https://robertsspaceindustries.com/account/pledges' +
                                    ((r['page'] as int? ?? 0) > 0
                                        ? '?page=${r['page']}'
                                        : ''),
                              ),
                            ),
                            button(
                              '升级',
                              RefugeGlyphs.upgrade,
                              id > 0 && r['upgrade'] == true
                                  ? () => change('apply')
                                  : null,
                            ),
                          ]),
                        ),
                        SizedBox(
                          width: unit,
                          child: capsule([
                            button(
                              '回收',
                              RefugeGlyphs.reclaim,
                              id > 0 && r['reclaim'] == true
                                  ? () => change('reclaim')
                                  : null,
                            ),
                          ]),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShipShortcut extends StatelessWidget {
  const _ShipShortcut(this.id, this.title);
  final String id, title;
  @override
  Widget build(BuildContext c) {
    final primary = prism.Theme.of(c).colorScheme.primary;
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 44),
      alignment: Alignment.centerLeft,
      onPressed: () => _push<void>(
        c,
        RecordDetailPage(
          kind: 'terminal',
          id: id,
          title: title,
          seed: {'id': id, 'category': 'VEHICLES', 'name': title},
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: RefugeText(
              title,
              style: TextStyle(
                color: primary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Icon(
            CupertinoIcons.chevron_forward,
            semanticLabel: interfaceLabel(c, '载具资料'),
            color: primary,
            size: 14,
          ),
        ],
      ),
    );
  }
}

class _UpgradeIllustration extends StatelessWidget {
  const _UpgradeIllustration({
    required this.item,
    this.image,
    this.vehicleIds = const {},
  });
  final _Row vehicleIds;
  final dynamic image;
  final _Row item;

  @override
  Widget build(BuildContext c) {
    Widget endpoint(String label, dynamic name, dynamic price) => Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _muted(c, label),
        const SizedBox(width: 8),
        Expanded(
          child: vehicleIds[item[label == '从' ? 'rawFrom' : 'rawTo']] is String
              ? _ShipShortcut(
                  vehicleIds[item[label == '从' ? 'rawFrom' : 'rawTo']],
                  _s(name),
                )
              : RefugeText(_s(name)),
        ),
        const SizedBox(width: 6),
        RefugeText(_s(price), style: TextStyle(color: _sub(c))),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          _image(c, image ?? item['image'], side: 120, height: 80),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              children: [
                endpoint('从', item['from'], item['fromPrice']),
                const SizedBox(height: 12),
                endpoint('到', item['to'], item['toPrice']),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _open(BuildContext c, String url) async {
  try {
    await appCall<dynamic>('app.openUrl', {'url': url});
  } catch (e) {
    if (c.mounted) await _notice(c, _error(e));
  }
}

class _BuybackDetail extends StatelessWidget {
  const _BuybackDetail(this.row);
  final _Row row;
  @override
  Widget build(BuildContext c) => _screen(
    c,
    '回购详情',
    ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (row['image'] != null)
          Center(child: _image(c, row['image'], side: 120)),
        _title(_s(row['name'])),
        _group(c, [
          _value(c, '原名', row['original']),
          _value(c, '回购日期', row['date']),
          if (_s(row['price']) != '—')
            _value(c, row['upgrade'] == true ? '升级价' : '回购价', row['price']),
          _value(c, '数量', row['quantity']),
          _value(c, '物品编号', (row['ids'] as List? ?? []).join('、')),
        ]),
        if ((row['contains'] as List? ?? []).isNotEmpty) ...[
          _title('包含物品'),
          _group(c, [for (final n in row['contains']) _tile(c, _s(n))]),
        ],
        CupertinoButton(
          onPressed: () => _open(
            c,
            'https://robertsspaceindustries.com/account/buy-back-pledges',
          ),
          child: const RefugeText('前往 RSI 回购'),
        ),
      ],
    ),
  );
}

class _PledgeForm extends StatefulWidget {
  const _PledgeForm({
    required this.r,
    required this.members,
    required this.account,
    required this.action,
  });
  final _Row r;
  final List<_Row> members;
  final String? account;
  final String action;
  @override
  State<_PledgeForm> createState() => _PledgeFormState();
}

class _PledgeFormState extends State<_PledgeForm> {
  final email = TextEditingController(),
      name = TextEditingController(),
      password = TextEditingController();
  List<_Row> targets = [];
  _Row? target;
  String error = '';
  bool loading = false, busy = false, completed = false;
  String get title =>
      {'gift': '赠送', 'recall': '召回', 'apply': '应用升级'}[widget.action]!;
  @override
  void initState() {
    super.initState();
    if (widget.action == 'apply') _targets();
  }

  @override
  void dispose() {
    for (final field in [email, name, password]) field.dispose();
    super.dispose();
  }

  Future<void> _targets() async {
    setState(() {
      loading = true;
      error = '';
      target = null;
    });
    try {
      final data = await appMap('hangar.targets', {'id': widget.r['id']});
      if (mounted) setState(() => targets = _rows(data['items']));
    } catch (e) {
      if (mounted) setState(() => error = _error(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _submit() async {
    if (busy || completed) return;
    final action = widget.action, id = widget.r['id'];
    String? problem;
    if (widget.account == null) {
      problem = '请先登录 RSI';
    } else if (action == 'gift' &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email.text.trim())) {
      problem = '请输入有效的收件人邮箱';
    } else if (action == 'gift' && name.text.trim().isEmpty) {
      problem = '请输入收件人姓名';
    } else if (action == 'apply' && target == null) {
      problem = '请选择要升级的物品';
    } else if (action != 'recall' && password.text.trim().isEmpty) {
      problem = '请输入当前 RSI 密码';
    }
    if (problem != null) {
      setState(() => error = problem!);
      return;
    }
    final message = switch (action) {
      'gift' =>
        '${widget.r['name']}  #$id\n${name.text.trim()}  ${email.text.trim()}',
      'apply' =>
        '将 #$id 用于 ${target!['name']} (#${target!['id']})。这件 CCU 会被消耗。',
      _ => '取消赠送 ${widget.r['name']} (#$id)，收件人将不能领取。',
    };
    if (!await _confirm(
          context,
          '确认$title',
          message,
          '确认$title',
          destructive: action != 'recall',
        ) ||
        !mounted)
      return;
    setState(() {
      busy = true;
      error = '';
    });
    final payload = <String, dynamic>{
      'account': widget.account,
      'id': id,
      'action': action,
      'name': name.text.trim(),
      'email': email.text.trim(),
      'password': password.text,
      'target': target?['id'],
    };
    password.clear();
    try {
      final outcome = await appMap('hangar.submit', payload);
      if (!mounted) return;
      if (outcome['status'] == 'REJECTED') {
        setState(() => error = _s(outcome['message']));
      } else {
        setState(() => completed = true);
        await _notice(context, _s(outcome['message']));
        if (mounted) Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => error = _error(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _field(
    String label,
    TextEditingController ctrl, {
    bool secret = false,
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: CupertinoTextField(
      controller: ctrl,
      enabled: !busy,
      placeholder: label,
      obscureText: secret,
      autocorrect: false,
      enableSuggestions: !secret,
      keyboardType: keyboard,
      padding: const EdgeInsets.all(13),
    ),
  );
  @override
  Widget build(BuildContext c) => widget.action == 'reclaim'
      ? _ReclaimReview(
          item: widget.r,
          members: widget.members,
          account: widget.account,
        )
      : _screen(
          c,
          title,
          PopScope(
            canPop: !busy,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _title(_s(widget.r['name'])),
                _muted(c, '#${widget.r['id']}'),
                if (widget.action == 'gift') ...[
                  _field('收件人邮箱', email, keyboard: TextInputType.emailAddress),
                  _field('收件人姓名', name),
                ],
                if (widget.action == 'apply') ...[
                  _title('可升级物品'),
                  if (loading)
                    const CupertinoActivityIndicator()
                  else if (targets.isEmpty)
                    _tile(c, '没有可升级的物品', trailing: _pill(c, '刷新', _targets))
                  else
                    _group(c, [
                      for (final t in targets)
                        _tile(
                          c,
                          _s(t['name']),
                          subtitle: '#${t['id']}',
                          selected: t['id'] == target?['id'],
                          tap: () => setState(() => target = t),
                        ),
                    ]),
                ],
                if (widget.action != 'recall')
                  _field('当前 RSI 密码', password, secret: true),
                if (error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: RefugeText(
                      error,
                      style: TextStyle(
                        color: prism.Theme.of(c).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                CupertinoButton.filled(
                  onPressed: busy || completed || loading ? null : _submit,
                  child: RefugeText(busy ? '正在提交…' : '核对$title信息'),
                ),
              ],
            ),
          ),
        );
}
