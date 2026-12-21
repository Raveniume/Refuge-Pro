part of 'secondary_account.dart';

class _GiftPage extends StatefulWidget {
  const _GiftPage();
  @override
  State<_GiftPage> createState() => _GiftPageState();
}

class _GiftPageState extends State<_GiftPage> {
  List<RecordMap> offers = const [];
  final results = <String, ({bool claimed, String message})>{};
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
      if (mounted) {
        final claimed = response['claimed'] == true;
        results[id] = (
          claimed: claimed,
          message: claimed && item['calendar'] == true
              ? '已领取'
              : field(response, 'message'),
        );
      }
    } catch (e) {
      if (mounted) {
        final expired =
            e is PlatformException && e.code == 'rsi_session_expired';
        results[id] = (
          claimed: false,
          message: expired ? '请重新登录 RSI' : '请刷新礼物列表',
        );
        if (expired) {
          needsLogin = true;
          const SessionReadStatus(expired: true).dispatch(context);
        }
      }
    } finally {
      if (mounted) setState(() => pending = null);
    }
  }

  Widget row(RecordMap gift) {
    final id = field(gift, 'id');
    final result = results[id];
    final claimed = gift['claimed'] == true || result?.claimed == true;
    final enabled = pending == null && !loading;
    return DataRowItem(
      field(gift, 'title'),
      leading: Icon(
        gift['calendar'] == true
            ? CupertinoIcons.calendar
            : CupertinoIcons.gift,
      ),
      subtitle: gift['claimed'] == true ? '已领取' : result?.message,
      trailing: claimed || needsLogin
          ? null
          : pending == id
          ? const CupertinoActivityIndicator()
          : CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              onPressed: !enabled
                  ? null
                  : result == null
                  ? () => claim(gift)
                  : load,
              child: RefugeText(result == null ? '领取' : '刷新状态'),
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
