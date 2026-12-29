part of 'hangar_page.dart';

/// The review is the confirmation screen. Android handles the system prompt
/// and reads a saved credential only after that prompt succeeds.
class _ReclaimReview extends StatefulWidget {
  const _ReclaimReview({
    required this.item,
    required this.members,
    required this.account,
  });
  final _Row item;
  final List<_Row> members;
  final String? account;
  @override
  State<_ReclaimReview> createState() => _ReclaimReviewState();
}

class _ReclaimReviewState extends State<_ReclaimReview> {
  final password = TextEditingController();
  late final ids = <int>{
    widget.item['id'] as int,
    for (final m in widget.members)
      if (m['reclaim'] == true) m['id'] as int,
  }.where((id) => id > 0).toList(growable: false);
  int quantity = 1;
  int? generation;
  bool saved = false, manual = false, loading = true, busy = false;
  String error = '';
  String? receipt;
  bool get useSaved => saved && !manual;

  @override
  void initState() {
    super.initState();
    readAccess();
  }

  Future<void> readAccess() async {
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final access = await appMap('hangar.reclaimAccess', {
        'account': widget.account,
      }).timeout(const Duration(seconds: 6));
      if (!mounted) return;
      generation = access['generation'] as int;
      saved = access['saved'] == true;
    } on Exception catch (e) {
      if (mounted) error = _error(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (loading || busy || receipt != null || generation == null) return;
    if (!useSaved && password.text.trim().isEmpty) {
      setState(() => error = '请输入当前 RSI 密码');
      return;
    }
    FocusScope.of(context).unfocus();
    final item = widget.item;
    reclaimProgress.value = null;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final response = appMap('hangar.submit', {
        'action': 'reclaim',
        'account': widget.account,
        'generation': generation,
        'id': item['id'],
        'original': item['original'],
        'price': item['price'],
        'quantity': quantity,
        'ids': ids.take(quantity).toList(),
        'useSaved': useSaved,
        if (!useSaved) 'password': password.text,
      });
      password.clear();
      // Cover the device prompt, the bounded preflight and each one-shot POST.
      final result = await response.timeout(
        Duration(seconds: 105 + 25 * quantity),
      );
      if (!mounted) return;
      switch (result['status']) {
        case 'CANCELLED':
          return;
        case 'PASSWORD_REQUIRED':
          manual = true;
          error = '请输入当前 RSI 密码';
        case 'REJECTED':
          error = _s(result['message'], '回收失败');
        case 'PARTIAL' || 'CONFIRMED' || 'UNCERTAIN':
          receipt = _s(result['message'], '请在机库日志查看回收结果');
        default:
          receipt = '请在机库日志查看回收结果';
      }
    } on TimeoutException {
      receipt = '连接超时，请在机库日志查看回收结果';
    } on PlatformException catch (e) {
      if (e.code == 'request_cancelled' &&
          (reclaimProgress.value?.step ?? 0) > 0) {
        receipt = '请在机库日志查看回收结果';
      } else {
        error = _error(e);
      }
    } on Exception catch (e) {
      error = _error(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final item = widget.item;
    final price = _s(item['price']);
    final credited = price == '—'
        ? price
        : _usd((_price(price) * 100).round() * quantity);
    final en = Localizations.localeOf(c).languageCode == 'en';
    final locked = busy || receipt != null;
    final colors = prism.Theme.of(c).colorScheme;
    Widget step(int change) => CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size.square(44),
      onPressed:
          locked || quantity + change < 1 || quantity + change > ids.length
          ? null
          : () => setState(() {
              quantity += change;
              error = '';
            }),
      child: Icon(
        change < 0 ? CupertinoIcons.minus : CupertinoIcons.plus,
        size: 18,
        semanticLabel: interfaceLabel(c, change < 0 ? '减少数量' : '增加数量'),
      ),
    );
    Widget body = ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
      children: [
        _group(c, [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                if (_s(item['image'], '').isNotEmpty) ...[
                  _image(c, item['image'], side: 74),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      RefugeText(
                        _s(item['name']),
                        style: const TextStyle(
                          fontSize: 17,
                          height: 1.28,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      _muted(c, '#${item['id']}'),
                      if (_listDate(item['date']) != '—')
                        _muted(c, _listDate(item['date'])),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (ids.length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                children: [
                  Expanded(child: RefugeText('可回收 ${ids.length} 件')),
                  step(-1),
                  SizedBox(
                    width: 38,
                    child: RefugeText('$quantity', textAlign: TextAlign.center),
                  ),
                  step(1),
                ],
              ),
            ),
          if (quantity > 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: _muted(
                c,
                ids.skip(1).take(quantity - 1).map((id) => '#$id').join('  '),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                Expanded(child: _muted(c, '回收金额')),
                Expanded(
                  child: RefugeText(
                    credited,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 22,
                      color: colors.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ]),
        if (receipt != null) ...[
          const SizedBox(height: 20),
          Semantics(
            liveRegion: true,
            child: RefugeText(
              receipt!,
              style: const TextStyle(fontSize: 17, height: 1.42),
            ),
          ),
          const SizedBox(height: 18),
          CupertinoButton.filled(
            onPressed: () => Navigator.pop(c, true),
            child: const RefugeText('返回机库'),
          ),
        ] else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 18),
            child: _muted(c, '物品将从机库移除，回收金额转入商店信用点。此操作无法撤销。'),
          ),
          if (!loading && generation != null && !useSaved) ...[
            CupertinoTextField(
              controller: password,
              enabled: !busy,
              placeholder: interfaceLabel(c, '当前 RSI 密码'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => FocusScope.of(c).unfocus(),
              decoration: BoxDecoration(
                color: _surface(c),
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
              child: Semantics(
                liveRegion: true,
                child: RefugeText(error, style: TextStyle(color: colors.error)),
              ),
            ),
          if (loading)
            const CupertinoActivityIndicator()
          else if (generation == null)
            CupertinoButton.filled(
              onPressed: readAccess,
              child: const RefugeText('重试'),
            )
          else
            CupertinoButton.filled(
              onPressed: busy ? null : submit,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (busy)
                    const CupertinoActivityIndicator()
                  else
                    const Icon(CupertinoIcons.lock_shield_fill, size: 19),
                  const SizedBox(width: 8),
                  Flexible(
                    child: !busy
                        ? const RefugeText('确认回收')
                        : ValueListenableBuilder(
                            valueListenable: reclaimProgress,
                            builder: (c, value, _) {
                              final step = value?.id == item['id']
                                  ? value?.step
                                  : null;
                              return RefugeText(switch (step) {
                                null => '正在验证…',
                                0 => '正在核对物品…',
                                _ when quantity > 1 =>
                                  en
                                      ? 'Exchanging $step/$quantity'
                                      : '正在回收 $step/$quantity',
                                _ => '正在提交…',
                              });
                            },
                          ),
                  ),
                ],
              ),
            ),
          if (saved && !busy)
            CupertinoButton(
              onPressed: () => setState(() {
                manual = !manual;
                password.clear();
                error = '';
              }),
              child: RefugeText(
                manual ? '使用已保存的密码' : '手动输入密码',
                style: const TextStyle(fontSize: 14),
              ),
            ),
        ],
      ],
    );
    return PopScope<bool>(
      canPop: !busy && receipt == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy && receipt != null) Navigator.pop(c, true);
      },
      child: _screen(c, '回收', body),
    );
  }
}
