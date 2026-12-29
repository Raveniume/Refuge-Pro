part of 'secondary_pages.dart';

/// Intact armor. A collapsed face bypasses both resistance and absorption.
class ArmorImpact {
  ArmorImpact(this.defense, this.hit);
  final RecordMap defense;
  final double hit;
  double get threshold => (defense['threshold'] as num).toDouble();
  double at(double shield) {
    if (shield <= 0 || defense['minR'] == null) return hit;
    double lerp(String lo, String hi) {
      final start = (defense[lo] as num).toDouble();
      return start + ((defense[hi] as num) - start) * shield;
    }

    return hit * (1 - lerp('minR', 'maxR')) * (1 - lerp('minA', 'maxA'));
  }

  bool through(double shield) =>
      at(shield) > 0 && at(shield) + 1e-9 >= threshold;

  // Maximum passing shield level, in tenths of one percent. Searching the
  // slider ticks keeps the displayed boundary identical to its actual result.
  int? get critical {
    if (!through(0)) return null;
    var lo = 0, hi = 1000;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (through(mid / 1000)) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }
}

class ArmorPanel extends StatefulWidget {
  const ArmorPanel(this.profile, {super.key});
  final RecordMap profile;
  @override
  State<ArmorPanel> createState() => _ArmorPanelState();
}

class _ArmorPanelState extends State<ArmorPanel> {
  late Map<String, RecordMap> guns;
  final selection = <String>[];
  double level = 500;
  bool get shielded => widget.profile['shielded'] == true;
  RecordMap defense(String channel) =>
      widget.profile['defense'][channel] as RecordMap;
  String fmt(num value) =>
      value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  String tr(String cn, String en) =>
      Localizations.maybeLocaleOf(context)?.languageCode == 'en' ? en : cn;

  void updateGuns() {
    guns = {
      for (final gun in [
        ...records(widget.profile['guns']),
        ...records(widget.profile['turrets']),
      ])
        field(gun, 'id'): gun,
    };
    selection.removeWhere((key) => !guns.containsKey(key));
    if (selection.isEmpty) {
      for (final (kind, id) in [
        ('physical', 'behr_ballisticrepeater_s3'),
        ('energy', 'klwe_laserrepeater_s3'),
      ]) {
        final gun =
            guns[id] ??
            guns.values.where((g) => g['channel'] == kind).firstOrNull;
        if (gun != null) selection.add(field(gun, 'id'));
      }
    }
  }

  @override
  void initState() {
    super.initState();
    updateGuns();
  }

  @override
  void didUpdateWidget(ArmorPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile != widget.profile) updateGuns();
  }

  Future<String?> chooseTurret(List<RecordMap> options, String? current) =>
      refugeOptionsSheet<String>(context, (sheet) {
        final cs = prism.Theme.of(sheet).colorScheme;
        final hint = TextStyle(fontSize: 13, color: cs.onSurfaceVariant);
        Widget option(RecordMap item) {
          final id = field(item, 'id');
          final count = item['barrels'] as int;
          final site = switch (field(item, 'site')) {
            'station' => tr('空间站防御', 'Station defense'),
            'outpost' => tr('地面前哨', 'Outpost'),
            'nyx1' => tr('Nyx I 地面炮台', 'Nyx I surface'),
            'ground' => tr('地面防空', 'Ground AA'),
            _ => '',
          };
          final selected = id == current;
          return Semantics(
            selected: selected,
            child: CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              alignment: Alignment.centerLeft,
              onPressed: () => Navigator.pop(sheet, id),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 7,
                          runSpacing: 3,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              field(item, 'model'),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: selected ? cs.primary : cs.onSurface,
                              ),
                            ),
                            EquipmentMark(field(item, 'rating')),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Wrap(
                          spacing: 7,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              field(item, 'weapon') +
                                  (count > 1 ? ' × $count' : ''),
                              style: hint,
                            ),
                            if (site.isNotEmpty)
                              EquipmentMark(site, color: cs.onSurfaceVariant),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (selected)
                    Icon(
                      CupertinoIcons.check_mark,
                      size: 16,
                      color: cs.primary,
                    ),
                  const SizedBox(width: 6),
                  Text(
                    fmt(item['hit'] as num),
                    style: TextStyle(
                      fontFeatures: const [FontFeature.tabularFigures()],
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                      color: selected ? cs.primary : cs.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final groups = <bool, List<RecordMap>>{
          for (final g in [true, false])
            g: options.where((t) => t['ground'] == g).toList(),
        };
        return RefugeSheetPanel(
          title: tr('防御炮塔', 'Defense turrets'),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            children: [
              for (final group in groups.entries)
                if (group.value.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 14, 7),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            group.key
                                ? tr('设施防御', 'Facility defenses')
                                : tr('安防网络', 'Security network'),
                            style: hint,
                          ),
                        ),
                        Text(tr('单颗伤害', 'Per shot'), style: hint),
                      ],
                    ),
                  ),
                  DataGroup(
                    dividerInset: 14,
                    children: group.value.map(option).toList(),
                  ),
                ],
            ],
          ),
        );
      }, height: .78);

  Future<void> pick(String? old, {bool turret = false}) async {
    final options = guns.entries
        .where((e) => e.value.containsKey('model') == turret)
        .where((e) => e.key == old || !selection.contains(e.key))
        .map((e) => e.value)
        .toList();
    final next = turret
        ? await chooseTurret(options, old)
        : await chooseItem(
            context,
            old == null
                ? tr('添加武器', 'Add weapon')
                : tr('更换武器', 'Change weapon'),
            options,
            old,
          );
    if (!mounted ||
        next == null ||
        !guns.containsKey(next) ||
        selection.contains(next))
      return;
    setState(() {
      if (old == null) {
        selection.add(next);
      } else if (selection.contains(old)) {
        selection[selection.indexOf(old)] = next;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = prism.Theme.of(context);
    final cs = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final hint = TextStyle(fontSize: 13, color: cs.onSurfaceVariant);
    const number = TextStyle(
      fontWeight: FontWeight.w600,
      fontFeatures: [ui.FontFeature.tabularFigures()],
    );
    final ballistic = dark ? const Color(0xffffba6d) : const Color(0xff995100);
    final green = dark ? const Color(0xff5cdeaa) : const Color(0xff08724d);
    Color tint(String kind) => kind == 'physical' ? ballistic : cs.primary;
    Widget badge(String kind) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: tint(kind).withValues(alpha: dark ? .115 : .085),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Expanded(
              child: RefugeText(
                kind == 'physical' ? tr('实弹', 'Ballistic') : tr('能量', 'Energy'),
                style: TextStyle(
                  fontSize: 14,
                  color: tint(kind),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            RefugeText(
              fmt(defense(kind)['threshold'] as num),
              style: number.copyWith(fontSize: 21),
            ),
          ],
        ),
      ),
    );
    Widget result(String id) {
      final gun = guns[id]!;
      final kind = field(gun, 'channel');
      final impact = ArmorImpact(defense(kind), (gun['hit'] as num).toDouble());
      final fraction = shielded ? level / 1000 : 0.0;
      final damage = impact.at(fraction);
      final pass = impact.through(fraction);
      final cut = impact.critical;
      final critical = switch (cut) {
        null => tr('低于阈值', 'Below threshold'),
        0 => tr('破盾后可穿', 'Shield down only'),
        1000 => tr('满盾可穿', 'Through full shield'),
        _ => tr('盾 ≤ ${fmt(cut / 10)}% 可穿', 'Pass at ≤ ${fmt(cut / 10)}%'),
      };
      final status = pass
          ? tr('可击穿', 'Pass')
          : damage == 0
          ? tr('护盾吸收', 'Absorbed')
          : tr('未击穿', 'Deflected');
      final span = math.max(impact.threshold, impact.hit) * 1.06;
      final tone = pass ? green : cs.onSurfaceVariant;
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: CupertinoButton(
                    padding: EdgeInsets.zero,
                    alignment: Alignment.centerLeft,
                    onPressed: () => pick(id, turret: gun.containsKey('model')),
                    child: Row(
                      children: [
                        EquipmentMark(field(gun, 'rating')),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            field(gun, 'name'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Icon(
                          CupertinoIcons.chevron_down,
                          size: 13,
                          color: cs.primary,
                        ),
                      ],
                    ),
                  ),
                ),
                if (selection.length > 1)
                  Semantics(
                    label: tr('移除', 'Remove') + ' ' + field(gun, 'name'),
                    child: CupertinoButton(
                      padding: EdgeInsets.zero,
                      alignment: Alignment.centerRight,
                      onPressed: () => setState(() => selection.remove(id)),
                      child: Icon(
                        CupertinoIcons.minus_circle,
                        size: 19,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                Text(
                  tr('单颗', 'Shot') +
                      '  ' +
                      fmt(impact.hit) +
                      '   →   ' +
                      tr('抵甲', 'At armor') +
                      '  ' +
                      fmt(damage),
                  style: hint.copyWith(fontFeatures: number.fontFeatures),
                ),
                Text(status, style: number.copyWith(fontSize: 14, color: tone)),
              ],
            ),
            SizedBox(
              height: 22,
              child: LayoutBuilder(
                builder: (context, box) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: 6,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        color: cs.onSurface.withValues(alpha: .1),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: damage / span,
                      child: Container(
                        height: 6,
                        decoration: BoxDecoration(
                          color: tint(kind),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    Positioned(
                      left: math.max(
                        0,
                        box.maxWidth * impact.threshold / span - 1,
                      ),
                      child: Container(
                        width: 2,
                        height: 13,
                        color: cs.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 6,
              children: [
                Text(
                  tr('阈值', 'Threshold') + '  ' + fmt(impact.threshold),
                  style: hint,
                ),
                if (shielded)
                  Text(
                    critical,
                    style: hint.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    void move(double v) =>
        setState(() => level = v.roundToDouble().clamp(0, 1000));
    final remaining = guns.entries.where((g) => !selection.contains(g.key));
    final canAddGun = remaining.any((g) => !g.value.containsKey('model'));
    final canAddTurret = remaining.any((g) => g.value.containsKey('model'));
    Widget addButton(String title, bool turret) => Expanded(
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        onPressed: () => pick(null, turret: turret),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(CupertinoIcons.plus_circle_fill, size: 18),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return DataGroup(
      dividerInset: 14,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(14, 14, 14, shielded ? 4 : 14),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(
                    CupertinoIcons.shield_lefthalf_fill,
                    color: cs.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      tr('装甲阈值', 'Armor threshold'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 17,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  badge('physical'),
                  const SizedBox(width: 9),
                  badge('energy'),
                ],
              ),
              const SizedBox(height: 13),
              if (shielded) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('受击面剩余护盾', 'Shield face remaining'),
                        style: hint,
                      ),
                    ),
                    Text(
                      '${fmt(level / 10)}%',
                      style: number.copyWith(color: cs.primary, fontSize: 17),
                    ),
                  ],
                ),
                Semantics(
                  label: tr('剩余护盾', 'Shield remaining'),
                  value: '${fmt(level / 10)}%',
                  slider: true,
                  onIncrease: level < 1000 ? () => move(level + 10) : null,
                  onDecrease: level > 0 ? () => move(level - 10) : null,
                  increasedValue: level < 1000
                      ? '${fmt(math.min(1000, level + 10) / 10)}%'
                      : null,
                  decreasedValue: level > 0
                      ? '${fmt(math.max(0, level - 10) / 10)}%'
                      : null,
                  child: ExcludeSemantics(
                    child: prism.Slider(
                      key: const ValueKey('shield-test'),
                      liquid: true,
                      min: 0,
                      max: 1000,
                      divisions: 1000,
                      value: level,
                      onChanged: move,
                    ),
                  ),
                ),
              ] else
                Text(tr('原厂无护盾', 'No stock shield'), style: hint),
            ],
          ),
        ),
        for (final id in selection) result(id),
        if (canAddGun || canAddTurret)
          Row(
            children: [
              if (canAddGun) addButton(tr('添加武器', 'Add weapon'), false),
              if (canAddGun && canAddTurret)
                Container(height: 19, width: .5, color: cs.outlineVariant),
              if (canAddTurret) addButton(tr('防御炮塔', 'Turrets'), true),
            ],
          ),
      ],
    );
  }
}
