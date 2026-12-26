part of 'secondary_pages.dart';

List<Widget> _missionTerms(RecordMap data, {required bool overview}) {
  final groups = records(data['sections']);
  if (overview) {
    return _wikiFacts(
      groups.where((g) => field(g, 'title') == '委托概况').toList(),
    );
  }
  final terms = <String, String>{
    for (final g in groups.where((g) => field(g, 'title') == '接取与执行'))
      for (final row in records(g['rows']))
        if (field(row, 'value').isNotEmpty)
          field(row, 'label'): field(row, 'value'),
  };
  final places = records(data['missionPlaces']);
  return [
    if (terms.isNotEmpty || places.isNotEmpty) ...[
      inset(const SectionLabel('接取与执行')),
      inset(_MissionRules(terms, places), top: 2),
    ],
    ..._wikiFacts(
      groups
          .where((g) => !const {'委托概况', '接取与执行'}.contains(field(g, 'title')))
          .toList(),
    ),
  ];
}

class _MissionRules extends StatelessWidget {
  const _MissionRules(this.values, this.places);
  final Map<String, String> values;
  final List<RecordMap> places;

  @override
  Widget build(BuildContext context) {
    final colors = prism.Theme.of(context).colorScheme;
    final labelStyle = TextStyle(
      color: colors.onSurfaceVariant,
      fontSize: 12,
      height: 1.32,
    );
    final valueStyle = TextStyle(
      color: colors.onSurface,
      fontSize: 15,
      height: 1.28,
      fontWeight: FontWeight.w600,
    );
    String tr(String text) => interfaceLabel(context, text);
    final v = {...values};
    final once = v.remove('仅限一次');
    final legality = v.remove('合法性');
    final share = v.remove('共享');
    final single =
        MediaQuery.textScalerOf(context).scale(15) > 19 ||
        MediaQuery.sizeOf(context).width < 320;
    Widget tag(IconData icon, String name, Color color) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            tr(name),
            style: TextStyle(
              fontSize: 13,
              color: color,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
    Widget pad(Widget body) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      child: body,
    );
    Widget pair(List<Widget> items) {
      if (single || items.length == 1)
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, item) in items.indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              item,
            ],
          ],
        );
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, item) in items.indexed) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: item),
          ],
        ],
      );
    }

    Widget attr(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr(label), style: labelStyle),
        const SizedBox(height: 3),
        Text(value, style: valueStyle),
      ],
    );
    final ranks = <Widget>[];
    for (final key in ['最低声望', '最高声望']) {
      final rank = v.remove(key);
      if (rank == null) continue;
      final split = rank.split(RegExp(r'\s{2,}'));
      final xp = split.last.endsWith('XP') ? split.removeLast() : null;
      final level = split.isNotEmpty && split.first.startsWith('Lv.')
          ? split.removeAt(0)
          : null;
      ranks.add(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr(key), style: labelStyle),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (level != null)
                  Text(
                    level,
                    style: valueStyle.copyWith(color: colors.primary),
                  ),
                if (split.isNotEmpty) Text(split.join(' '), style: valueStyle),
              ],
            ),
            if (xp != null) ...[
              const SizedBox(height: 3),
              Text(xp, style: labelStyle.copyWith(fontSize: 13)),
            ],
          ],
        ),
      );
    }
    final abandoned = v.remove('放弃后可重接');
    final failed = v.remove('失败后可重接');
    final cooldown = v.remove('冷却时间'), abandonTime = v.remove('放弃后冷却');
    final timers = <Widget>[];
    String time(String raw) =>
        raw.replaceFirst(RegExp(r' min$'), ' ${tr('分钟')}');
    if (cooldown != null) timers.add(attr('冷却时间', time(cooldown)));
    if (abandonTime != null) timers.add(attr('放弃后冷却', time(abandonTime)));
    final repeat = <String>[
      if (abandoned != null && abandoned == failed)
        tr(abandoned == '是' ? '放弃或失败后可重接' : '放弃或失败后不可重接')
      else ...[
        if (abandoned != null) tr(abandoned == '是' ? '放弃后可重接' : '放弃后不可重接'),
        if (failed != null) tr(failed == '是' ? '失败后可重接' : '失败后不可重接'),
      ],
    ];
    return DataGroup(
      children: [
        if (legality != null || share != null || once != null)
          pad(
            Wrap(
              spacing: 17,
              runSpacing: 9,
              children: [
                if (legality != null)
                  tag(
                    legality == '非法任务'
                        ? CupertinoIcons.exclamationmark_triangle
                        : CupertinoIcons.shield,
                    legality,
                    legality == '非法任务'
                        ? CupertinoDynamicColor.resolve(
                            CupertinoColors.systemOrange,
                            context,
                          )
                        : colors.onSurface,
                  ),
                if (share != null)
                  tag(CupertinoIcons.person_2, share, colors.onSurface),
                if (once != null)
                  tag(
                    once == '是' ? CupertinoIcons.number : CupertinoIcons.repeat,
                    once == '是' ? '仅限一次' : '可重复',
                    colors.onSurface,
                  ),
              ],
            ),
          ),
        if (ranks.isNotEmpty) pad(pair(ranks)),
        if (timers.isNotEmpty || repeat.isNotEmpty)
          pad(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (timers.isNotEmpty) pair(timers),
                if (repeat.isNotEmpty) ...[
                  if (timers.isNotEmpty) const SizedBox(height: 8),
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      for (final name in repeat)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              CupertinoIcons.arrow_counterclockwise,
                              size: 13,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                name,
                                style: labelStyle.copyWith(fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        if (v.isNotEmpty)
          pad(pair([for (final e in v.entries) attr(e.key, e.value)])),
        if (places.isNotEmpty)
          pad(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, group) in places.indexed) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _MissionPlace(group),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _MissionPlace extends StatelessWidget {
  const _MissionPlace(this.group);
  final RecordMap group;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final roles = (group['roles'] as List).cast<String>();
    final names = (group['names'] as List).cast<String>();
    final label =
        roles.length == 2 && roles.contains('接取地点') && roles.contains('任务地点')
        ? interfaceLabel(context, '接取与任务地点')
        : roles.map((s) => interfaceLabel(context, s)).join(' / ');
    final destination = roles.contains('目的地');
    final en = Localizations.maybeLocaleOf(context)?.languageCode == 'en';
    const local = {
      'Outpost Warehouse': '前哨站仓库',
      'Outpost Storage Shed': '前哨站储物棚',
      'Outpost Landing Area': '前哨站降落区',
      'Outpost Depot': '前哨站货运站',
    };
    final translated = [for (final n in names) en ? n : local[n] ?? n];
    return CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: () => openPage(
        context,
        _LocationsPage(label, [
          for (final (index, place) in translated.indexed)
            {
              'label': place == names[index]
                  ? place
                  : '$place\n${names[index]}',
              'value': '',
            },
        ]),
      ),
      child: Row(
        children: [
          Icon(
            destination ? CupertinoIcons.flag : CupertinoIcons.location,
            size: 17,
            color: cs.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 3),
                Text(
                  translated.take(4).join(en ? ', ' : '、') +
                      (names.length > 4 ? '…' : ''),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    color: cs.onSurface,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '${names.length}',
            style: TextStyle(fontSize: 14, color: cs.primary),
          ),
          const SizedBox(width: 3),
          Icon(CupertinoIcons.chevron_forward, size: 14, color: cs.primary),
        ],
      ),
    );
  }
}
