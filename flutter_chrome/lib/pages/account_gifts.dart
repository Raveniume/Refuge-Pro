part of 'secondary_account.dart';

class _GiftPage extends StatefulWidget {
  const _GiftPage();
  @override
  State<_GiftPage> createState() => _GiftPageState();
}

class _GiftPageState extends State<_GiftPage> {
  List<RecordMap> offers = const [];
  final results = <String, String>{};
  String? pending, message;
  bool loading = false, needsLogin = false;
  String calendarUrl = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (loading || pending != null) return;
    setState(() {
      loading = true;
      message = null;
    });
    try {
      final response = await appMap('tools.gifts');
      if (!mounted) return;
      offers = records(response['items']);
      calendarUrl = field(response, 'calendarUrl');
      needsLogin = response['needsLogin'] == true;
      results.clear();
      if (response['incomplete'] == true) {
        message = '部分礼物暂时无法加载';
      }
    } catch (e) {
      if (mounted) {
        message = errorText(e);
        if (e is PlatformException && e.code == 'rsi_session_expired') {
          const SessionReadStatus(expired: true).dispatch(context);
        }
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> claim(RecordMap item) async {
    if (loading || pending != null) return;
    final id = field(item, 'id');
    setState(() => pending = 'confirm');
    try {
      if (!await refugeConfirm(context, '领取礼物', field(item, 'title'), '领取') ||
          !mounted)
        return;
      setState(() => pending = id);
      final response = await appMap('tools.claimGift', {'id': id});
      if (mounted) results[id] = field(response, 'message');
    } catch (e) {
      if (mounted) {
        results[id] = e is PlatformException && e.code == 'rsi_session_expired'
            ? '请重新登录 RSI'
            : 'RSI 未确认领取结果';
        if (e is PlatformException && e.code == 'rsi_session_expired') {
          const SessionReadStatus(expired: true).dispatch(context);
        }
      }
    } finally {
      if (mounted) setState(() => pending = null);
    }
  }

  Widget row(RecordMap gift) {
    final id = field(gift, 'id');
    final result = gift['claimed'] == true ? '已领取' : results[id];
    return DataRowItem(
      field(gift, 'title'),
      leading: Icon(
        gift['calendar'] == true
            ? CupertinoIcons.calendar
            : CupertinoIcons.gift,
      ),
      subtitle: result,
      trailing: result != null || needsLogin
          ? null
          : pending == id
          ? const CupertinoActivityIndicator()
          : CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              onPressed: pending == null && !loading ? () => claim(gift) : null,
              child: const RefugeText('领取'),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final calendar = offers.where((g) => g['calendar'] == true);
    final codes = offers.where((g) => g['calendar'] != true);
    return SecondaryPage(
      title: '礼物兑换',
      back: true,
      refresh: load,
      actions: [
        PageAction(
          label: '刷新',
          icon: 'refresh',
          onPressed: loading || pending != null ? null : load,
        ),
      ],
      slivers: [
        if (loading && offers.isEmpty)
          inset(const Center(child: CupertinoActivityIndicator()), top: 52),
        if (needsLogin)
          inset(
            DataGroup(
              children: [
                DataRowItem(
                  '重新验证账户',
                  leading: const Icon(CupertinoIcons.person_crop_circle),
                  onTap: RefugePreferences.of(context).reauthenticate,
                ),
              ],
            ),
          ),
        if (calendar.isNotEmpty) ...[
          inset(const SectionLabel('光灯节')),
          inset(DataGroup(children: calendar.map(row).toList())),
        ],
        if (codes.isNotEmpty) ...[
          inset(const SectionLabel('活动兑换码')),
          inset(DataGroup(children: codes.map(row).toList())),
        ],
        if (calendarUrl.isNotEmpty)
          inset(
            CupertinoButton(
              onPressed: () async {
                try {
                  await appCall('app.openUrl', {'url': calendarUrl});
                } catch (e) {
                  if (context.mounted)
                    await notice(context, '无法打开链接', errorText(e));
                }
              },
              child: const RefugeText('在浏览器中打开'),
            ),
          ),
        if (message != null || offers.isEmpty && !loading)
          inset(Center(child: RefugeText(message ?? '当前无可领取奖励')), top: 36),
      ],
    );
  }
}
