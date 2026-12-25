part of 'secondary_account.dart';

class _FriendPage extends StatefulWidget {
  const _FriendPage();
  @override
  State<_FriendPage> createState() => _FriendPageState();
}

class _FriendPageState extends State<_FriendPage> {
  final query = TextEditingController();
  List<RecordMap> rows = [];
  final sent = <String>{};
  String? pending, error;
  bool expired = false;
  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  void report(Object e, String message) {
    if (!mounted) return;
    expired = e is PlatformException && e.code == 'rsi_session_expired';
    if (expired) const SessionReadStatus(expired: true).dispatch(context);
    error = expired ? '请重新登录 RSI' : message;
  }

  Future<void> search() async {
    if (pending != null) return;
    final value = query.text.trim().replaceFirst(RegExp(r'^@'), '').trim();
    setState(() {
      rows = [];
      expired = false;
      error = value.length < 2 || value.length > 64 ? '请输入 2 至 64 个字符' : null;
      if (error == null) pending = 'search';
    });
    if (error != null) return;
    FocusScope.of(context).unfocus();
    try {
      final result = await appMap('tools.friendSearch', {'query': value});
      if (!mounted) return;
      rows = records(result['members']);
      if (rows.isEmpty) error = '没有找到玩家';
    } catch (e) {
      report(e, '无法搜索，请稍后重试或打开 Spectrum');
    } finally {
      if (mounted) setState(() => pending = null);
    }
  }

  Future<void> send(RecordMap member) async {
    final handle = field(member, 'handle');
    final key = field(member, 'ticket');
    if (pending != null || sent.contains(handle)) return;
    setState(() {
      pending = key;
      error = null;
    });
    try {
      if (!await refugeConfirm(
            context,
            '发送好友申请',
            "${field(member, 'name')}\n@$handle",
            '发送',
          ) ||
          !mounted)
        return;
      final result = await appMap('tools.friendRequest', {'ticket': key});
      if (result['sent'] != true) throw StateError('unconfirmed');
      sent.add(handle);
    } catch (e) {
      rows = [];
      report(e, '先到 Spectrum 查看申请记录，再决定是否重发');
    } finally {
      if (mounted) setState(() => pending = null);
    }
  }

  @override
  Widget build(BuildContext context) => SecondaryPage(
    title: '添加好友',
    back: true,
    slivers: [
      inset(
        Row(
          children: [
            Expanded(
              child: CupertinoSearchTextField(
                controller: query,
                enabled: pending == null,
                placeholder: interfaceLabel(context, '用户名或 @Handle'),
                onSubmitted: (_) => search(),
                onChanged: (_) => setState(() {
                  rows = [];
                  error = null;
                  expired = false;
                }),
              ),
            ),
            CupertinoButton(
              padding: const EdgeInsets.only(left: 12),
              onPressed: pending == null ? search : null,
              child: pending == 'search'
                  ? const CupertinoActivityIndicator()
                  : const RefugeText('搜索'),
            ),
          ],
        ),
      ),
      if (error != null)
        inset(Semantics(liveRegion: true, child: RefugeText(error!))),
      if (rows.isNotEmpty)
        inset(
          DataGroup(
            children: [
              for (final row in rows)
                DataRowItem(
                  field(row, 'name'),
                  subtitle: "@${field(row, 'handle')}",
                  leading: const Icon(
                    CupertinoIcons.person_crop_circle,
                    size: 32,
                  ),
                  trailing: sent.contains(field(row, 'handle'))
                      ? const RefugeText('已发送')
                      : pending == field(row, 'ticket')
                      ? const CupertinoActivityIndicator()
                      : CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          onPressed: pending == null ? () => send(row) : null,
                          child: const RefugeText('添加'),
                        ),
                ),
            ],
          ),
        ),
      inset(
        DataGroup(
          children: [
            if (expired)
              DataRowItem(
                '重新验证账户',
                onTap: RefugePreferences.of(context).reauthenticate,
              ),
            DataRowItem(
              '打开 Spectrum',
              leading: const Icon(CupertinoIcons.arrow_up_right_square),
              onTap: () async {
                try {
                  await appCall('app.openUrl', {
                    'url':
                        'https://robertsspaceindustries.com/spectrum/community/SC',
                  });
                } catch (e) {
                  if (context.mounted)
                    await notice(context, '无法打开链接', errorText(e));
                }
              },
            ),
          ],
        ),
      ),
    ],
  );
}
