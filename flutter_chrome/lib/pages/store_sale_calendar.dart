part of 'store_page.dart';

/// A manual sale schedule. Never poll the store or submit purchases on a timer.
class _SaleCalendarPage extends StatefulWidget {
  const _SaleCalendarPage();

  @override
  State<_SaleCalendarPage> createState() => _SaleCalendarPageState();
}

class _SaleCalendarPageState extends State<_SaleCalendarPage> {
  final title = TextEditingController();
  late final DateTime earliest = DateTime.fromMillisecondsSinceEpoch(
    (DateTime.now().millisecondsSinceEpoch ~/ 60000 + 1) * 60000,
  );
  late final DateTime initial = earliest.add(const Duration(minutes: 59));
  late DateTime first = initial;
  int rounds = 1, interval = 8;
  bool saving = false;

  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    FocusScope.of(context).unfocus();
    if (!first.isAfter(DateTime.now())) {
      await _notice(context, '开售提醒', '请检查开售时间');
      return;
    }
    setState(() => saving = true);
    try {
      final name = title.text.trim();
      final saved = await appCall<bool>('store.saleCalendar', {
        'title': name.isEmpty ? interfaceLabel(context, '限量舰船开售') : name,
        'start': first.millisecondsSinceEpoch,
        'count': rounds,
        'interval': interval,
      });
      if (saved && mounted) {
        await _notice(context, '日历文件已保存', '将文件导入日历，并检查通知设置。');
      }
    } on PlatformException catch (e) {
      if (mounted) await _notice(context, '导出失败', e.message ?? '请重试');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget counter(
    String label,
    int value,
    int max,
    ValueChanged<int> change,
  ) => Row(
    children: [
      Expanded(child: RefugeText(label)),
      for (final delta in [-1, 1]) ...[
        if (delta == 1)
          SizedBox(
            width: 38,
            child: RefugeText(
              '$value',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        CupertinoButton(
          minimumSize: const Size.square(44),
          padding: EdgeInsets.zero,
          onPressed: value + delta < 1 || value + delta > max
              ? null
              : () => setState(() => change(value + delta)),
          child: Icon(
            delta == 1
                ? CupertinoIcons.plus_circle
                : CupertinoIcons.minus_circle,
            semanticLabel:
                '${interfaceLabel(context, label)} ${delta == 1 ? "+1" : "-1"}',
          ),
        ),
      ],
    ],
  );

  String time(DateTime at) =>
      at.toIso8601String().substring(0, 16).replaceFirst('T', ' ');

  @override
  Widget build(BuildContext c) => _page(
    c,
    '开售提醒',
    SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          _group(
            c,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CupertinoTextField(
                  controller: title,
                  placeholder: interfaceLabel(c, '舰船名称（可选）'),
                  decoration: null,
                  maxLength: 60,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  clearButtonMode: OverlayVisibilityMode.editing,
                ),
                const SizedBox(height: 6),
                _tag('首轮开售时间（本地）', c),
                SizedBox(
                  height: 176,
                  child: CupertinoDatePicker(
                    initialDateTime: initial,
                    minimumDate: earliest,
                    use24hFormat: true,
                    onDateTimeChanged: (value) => setState(() => first = value),
                  ),
                ),
                Center(
                  child: RefugeText(
                    '${time(first.toUtc())} UTC',
                    style: TextStyle(
                      color: prism.Theme.of(c).colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _group(
            c,
            Column(
              children: [
                counter('开售轮数', rounds, 8, (v) => rounds = v),
                if (rounds > 1) ...[
                  counter('间隔小时', interval, 24, (v) => interval = v),
                  for (int i = 0; i < rounds; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          _tag('${i + 1} / $rounds', c),
                          const Spacer(),
                          RefugeText(
                            time(first.add(Duration(hours: i * interval))),
                            style: const TextStyle(fontSize: 15),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
            child: _tag('按官网公告填写时间。导入日历后，每轮提前 5 分钟提醒。', c),
          ),
          _action(
            '导出日历',
            saving ? null : save,
            icon: CupertinoIcons.calendar_badge_plus,
            primary: true,
            stretch: true,
          ),
        ],
      ),
    ),
  );
}
