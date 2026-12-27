import '../catalog_query.dart';
import '../refuge_preferences.dart';
import '../interface_language.dart';
// The Android module uses the Cupertino widgets shipped by the pinned SDK.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:flutter/services.dart' show PlatformException;
import '../app_api.dart';
import '../network_photo.dart';
import '../catalog_controls.dart';
import '../page_header.dart';
import 'secondary_components.dart';
import 'secondary_data.dart';
import 'erkul_detail.dart';

const _groups = {
  'armament': ('武器', 'weapons'),
  'ordnance': ('弹药', 'missiles'),
  'shields': ('护盾', 'shields'),
  'power': ('供电', 'power_plant_output'),
  'coolers': ('冷却', 'coolers'),
  'flight': ('飞行', 'engines'),
  'radar': ('雷达', 'radars'),
  'life': ('生命支持', 'life_support'),
  'other': ('其他', 'mounts'),
};
const _powerIcons = {
  '武器': 'weapons',
  '引擎': 'engines',
  '护盾': 'shields',
  '量子': 'quantum_drives',
  '雷达': 'radars',
  '维生': 'life_support',
  '散热': 'coolers',
};
Widget? _equipmentIcon(BuildContext context, String? id) => id == null
    ? null
    : Image.asset(
        'assets/erkul_power/erkul_power_$id.png',
        width: 24,
        height: 24,
        color: prism.Theme.of(context).colorScheme.primary,
        excludeFromSemantics: true,
      );

class LoadoutPage extends StatefulWidget {
  const LoadoutPage({super.key, this.initialShip});
  final String? initialShip;
  @override
  State<LoadoutPage> createState() => _LoadoutPageState();
}

class _LoadoutPageState extends State<LoadoutPage> {
  String branch = 'LIVE';
  late String? ship = widget.initialShip;
  int slot = 0, generation = 0;
  String partQuery = '';
  bool performance = false;
  bool busy = false, mutating = false;
  RecordMap data = {};
  String? error;
  String? retrySource;
  final collapsed = <String>{'other'};
  final mountVisibility = <String, bool>{};
  RecordMap get args => {
    'branch': branch,
    if (ship != null) 'ship': ship,
    'slot': slot,
  };
  (bool, int)? _language;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = context.dependOnInheritedWidgetOfExactType<RefugePreferences>();
    final next = (p?.values['translation'] ?? true, p?.dictionaryVersion ?? 0);
    if (next == _language) return;
    final first = _language == null;
    _language = next;
    if (!mutating) load(revalidate: first, quiet: !first);
  }

  Future<void> load({
    bool refresh = false,
    bool revalidate = false,
    bool quiet = false,
    String? nextShip,
    String? source,
    int? nextSlot,
  }) async {
    if (refresh && mutating) return;
    final serial = ++generation;
    final requested = source ?? branch;
    final switching = source != null;
    final firstRead = revalidate && data.isEmpty && !switching;
    final target = nextShip ?? ship;
    setState(() {
      busy = switching || data.isEmpty || nextShip != null || nextSlot != null;
      error = null;
      retrySource = null;
    });
    try {
      final result = await appMap('erkul.get', {
        'branch': requested,
        if (target != null && target.isNotEmpty) 'ship': target,
        if (switching && field(data, 'originalName').isNotEmpty)
          'shipName': field(data, 'originalName'),
        'allowDefaultShip': target == null || target.isEmpty,
        'slot': nextSlot ?? slot,
        if (firstRead && requested == 'LIVE') 'cacheOnly': true,
        'refresh': refresh,
      });
      if (mounted && serial == generation)
        setState(() {
          branch = requested;
          data = result;
          if (nextSlot != null) slot = nextSlot;
          ship = field(data, 'ship').isNotEmpty ? field(data, 'ship') : ship;
        });
    } catch (e) {
      if (mounted && serial == generation) {
        if (firstRead && requested == 'LIVE' && e is PlatformException) {
          await load(nextShip: target);
        } else if (!quiet || data.isEmpty) {
          setState(() {
            error = errorText(e);
            retrySource = source;
          });
        }
      }
    } finally {
      if (mounted && serial == generation) setState(() => busy = false);
    }
    if (mounted && serial == generation && revalidate && data.isNotEmpty)
      await load(refresh: true, quiet: true);
  }

  Future<void> change(String op, [RecordMap fields = const {}]) async {
    if (mutating || busy) return;
    ++generation;
    setState(() {
      mutating = true;
      error = null;
    });
    try {
      final next = await appMap('erkul.change', {...args, 'op': op, ...fields});
      if (mounted) setState(() => data = next);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => mutating = false);
    }
  }

  Future<void> pickShip() async {
    final value = await chooseItem(
      context,
      '选择舰船',
      records(data['ships']),
      ship,
    );
    if (mounted && value != null && value != ship) {
      await load(nextShip: value);
    }
  }

  Future<void> pickComponent(RecordMap row) async {
    if (busy || mutating) return;
    final requestedShip = ship, path = field(row, 'id');
    setState(() => mutating = true);
    try {
      final options = await appMap('erkul.options', {...args, 'path': path});
      if (!mounted || requestedShip != ship) return;
      final choices = records(options['rows']);
      if (choices.isEmpty) {
        await notice(context, field(row, 'label'), '无兼容组件');
        return;
      }
      final local = options['localCount'] as int? ?? 1;
      var all = false;
      final item = await chooseItem(
        context,
        '更换组件',
        choices,
        row['mixed'] == true ? null : field(row, 'item'),
        onScope: choices.any((v) => (v['compatible'] as int? ?? 1) > local)
            ? (v) => all = v
            : null,
        currentLabel: field(row, 'value'),
      );
      if (!mounted ||
          item == null ||
          !all && row['mixed'] != true && item == row['item'])
        return;
      setState(() => mutating = false);
      await change('equip', {
        'path': path,
        'item': item,
        if (all) ...{
          'all': true,
          'count': choices.firstWhere((r) => r['id'] == item)['compatible'],
        },
      });
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => mutating = false);
    }
  }

  Future<void> savePlan() async {
    final name = await prism.showFloatingDialog<String>(
      context: context,
      child: const _PlanName(),
    );
    if (mounted && name != null && name.trim().isNotEmpty)
      await change('save', {'name': name.trim()});
  }

  Future<void> slotActions(RecordMap row) async {
    final quantity = row['quantity'] as int? ?? 1;
    final action = await chooseItem(
      context,
      quantity > 1 ? "${field(row, 'value')} ×$quantity" : field(row, 'label'),
      [
        if (row['item'] != null && row['mixed'] != true)
          {'id': 'component', 'name': '组件详情'},
        if (row['editable'] != false) {'id': 'equip', 'name': '更换组件'},
        if (row['item'] != null &&
            row['parentDisabled'] != true &&
            row['powerable'] != false)
          {'id': 'toggle', 'name': row['enabled'] == false ? '启用供电' : '关闭供电'},
        if (row['item'] != null && row['removable'] != false)
          {'id': 'remove', 'name': '卸下组件'},
        if (row['changed'] != false) {'id': 'restoreSlot', 'name': '恢复原厂组件'},
      ],
      null,
    );
    if (!mounted || action == null) return;
    if (action == 'component') return componentDetails(row);
    if (action == 'equip') {
      await pickComponent(row);
      return;
    }
    await change(action, {'path': row['id']});
  }

  Future<void> componentDetails(RecordMap row) async {
    final replace = await openPage<bool>(
      context,
      ErkulPartPage(args: {...args, 'path': row['id']}),
    );
    if (replace == true && mounted && row['editable'] != false) {
      await pickComponent(row);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ships = records(data['ships']),
        plans = records(data['plans']),
        parts = records(data['slots']);
    final name = field(
      ships.firstWhere((e) => field(e, 'id') == ship, orElse: () => {}),
      'name',
      ship ?? '选择舰船',
    );
    final enabled = !busy && !mutating;
    final query = partQuery.trim();
    final filter = CatalogQuery(query);
    final groups = <String, Map<String, List<RecordMap>>>{};
    // Preserve every ancestor of a match. The exact path, never the display
    // name, distinguishes two same-sized weapons on separate turret arms.
    final matched = {
      for (final part in parts)
        if (query.isNotEmpty &&
            filter.matchesEquipment(field(part, 'ratingTerms'), [
              if (part['size'] != null) 'S${part['size']}',
              field(part, 'alias'),
              field(part, 'originalName'),
              field(part, 'id'),
              field(part, 'label'),
              field(part, 'value'),
              field(part, 'type'),
              _groups[field(part, 'group')]?.$1 ?? '',
            ]))
          field(part, 'id'),
    };
    for (final part in parts) {
      final group = field(part, 'group', 'other'), path = field(part, 'id');
      if (query.isNotEmpty &&
          !matched.any(
            (id) =>
                id == path ||
                id.startsWith('$path/') ||
                path.startsWith('$id/'),
          ))
        continue;
      final mount = path.split('/').first;
      ((groups[group] ??= {})[mount] ??= []).add(part);
    }
    final cs = prism.Theme.of(context).colorScheme;
    Widget summary(String name, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RefugeText(
            name,
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                color: cs.onSurface,
                fontWeight: FontWeight.w600,
                fontSize: 17,
              ),
            ),
          ),
        ],
      ),
    );
    return SecondaryPage(
      title: '改船',
      back: true,
      refresh: () => load(refresh: true),
      menu: [
        PageMenuItem(
          label: '配装设置',
          icon: 'settings',
          children: [
            for (final b in ['LIVE', 'PTU'])
              PageMenuItem(
                label: 'Erkul  $b',
                checked: b == branch,
                onPressed: enabled ? () => load(source: b) : null,
              ),
          ],
        ),
        PageMenuItem(
          label: '保存方案',
          icon: 'save',
          onPressed: enabled && ship != null ? savePlan : null,
        ),
        PageMenuItem(
          label: '打开方案',
          onPressed: enabled
              ? () async {
                  if (plans.isEmpty) {
                    await notice(context, '打开方案', '还没有保存的方案');
                    return;
                  }
                  final id = await chooseItem(context, '打开方案', plans, null);
                  if (mounted && id != null)
                    await change('restore', {'plan': id});
                }
              : null,
        ),
        PageMenuItem(
          label: '恢复原厂配装',
          icon: 'reset',
          onPressed: enabled && ship != null
              ? () async {
                  if (await confirmAction(
                        context,
                        '恢复原厂配装',
                        '组件和电力设置将恢复原厂。已保存的方案会保留。',
                        '恢复',
                      ) &&
                      mounted)
                    await change('reset');
                }
              : null,
        ),
      ],
      slivers: [
        inset(
          _ShipSummary(
            name: name,
            manufacturer: field(data, 'manufacturer'),
            photo: field(data, 'photo'),
            channel: data['offline'] == true ? '离线配装' : branch,
            onTap: enabled && ships.isNotEmpty ? pickShip : null,
          ),
        ),
        if (busy || error != null)
          inset(
            RequestStatus(
              busy: busy,
              error: error,
              onRetry: () => load(refresh: true, source: retrySource),
            ),
          ),
        if (data.isNotEmpty) ...[
          inset(
            RefugeSegments(
              labels: const ['配置', '性能'],
              value: performance ? 1 : 0,
              onChanged: (i) => setState(() => performance = i == 1),
            ),
          ),
          if (performance) ...[
            inset(
              _PowerBank(
                data: data,
                enabled: enabled,
                onMode: (v) => change('flightMode', {'value': v}),
                adjust: (path, value) => change(
                  records(data['controls']).isEmpty ? 'consumer' : 'control',
                  {'path': path, 'value': value},
                ),
                auto: () => change('autoPower'),
              ),
            ),
            ...performanceSections(context, data),
          ] else ...[
            if (data['burstDps'] != null)
              inset(
                DataGroup(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          if (data['flightMode'] == 'NAV') ...[
                            Expanded(
                              flex: 2,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'NAV',
                                    style: TextStyle(
                                      color: cs.onSurface,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  RefugeText(
                                    '武器与护盾已关闭',
                                    style: TextStyle(
                                      color: cs.onSurfaceVariant,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: CupertinoButton(
                                padding: const EdgeInsetsDirectional.only(
                                  end: 8,
                                ),
                                onPressed: enabled
                                    ? () =>
                                          change('flightMode', {'value': 'SCM'})
                                    : null,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: RefugeText(
                                    '切换 SCM',
                                    style: TextStyle(
                                      color: cs.primary,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ] else ...[
                            summary('爆发 DPS', field(data, 'burstDps')),
                            summary('持续 DPS', field(data, 'sustainedDps')),
                            summary('护盾', field(data, 'shieldActive')),
                          ],
                          summary(
                            '供电',
                            '${data['used']} / ${data['capacity']}',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            inset(
              Semantics(
                label: interfaceLabel(context, '搜索组件或挂点'),
                child: CupertinoSearchTextField(
                  placeholder: interfaceLabel(context, '搜索组件或挂点'),
                  onChanged: (text) => setState(() => partQuery = text),
                ),
              ),
            ),
            if (groups.isEmpty && partQuery.isNotEmpty)
              inset(const DataRowItem('没有匹配的组件')),
            for (final group in {
              ..._groups.keys,
              ...groups.keys,
            }.where(groups.containsKey)) ...[
              inset(
                Semantics(
                  expanded: query.isNotEmpty || !collapsed.contains(group),
                  child: CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: query.isNotEmpty
                        ? null
                        : () => setState(() {
                            if (!collapsed.remove(group)) collapsed.add(group);
                          }),
                    child: Row(
                      children: [
                        if (_groups[group] case final g?)
                          _equipmentIcon(context, g.$2)!,
                        const SizedBox(width: 8),
                        Expanded(
                          child: RefugeText(
                            _groups[group]?.$1 ?? group,
                            style: TextStyle(
                              color: prism.Theme.of(
                                context,
                              ).colorScheme.onSurface,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          groups[group]!.values
                              .fold<int>(
                                0,
                                (total, slots) => total + slots.length,
                              )
                              .toString(),
                          style: TextStyle(
                            fontSize: 13,
                            color: prism.Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (query.isEmpty) ...[
                          const SizedBox(width: 8),
                          Icon(
                            collapsed.contains(group)
                                ? CupertinoIcons.chevron_right
                                : CupertinoIcons.chevron_down,
                            size: 15,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (query.isNotEmpty || !collapsed.contains(group))
                inset(
                  DataGroup(
                    children: [
                      ...groupRows(
                        context,
                        group,
                        groups[group]!,
                        enabled,
                        query.isNotEmpty,
                      ),
                    ],
                  ),
                ),
            ],
            if (records(data['flightOptions']).length > 1)
              inset(
                DataGroup(
                  children: [
                    DataRowItem(
                      '飞控组件',
                      value: field(
                        records(data['flightOptions']).firstWhere(
                          (r) => r['id'] == data['flightItem'],
                          orElse: () => {},
                        ),
                        'name',
                      ),
                      onTap: enabled
                          ? () async {
                              final choice = await chooseItem(
                                context,
                                '飞控组件',
                                records(data['flightOptions']),
                                field(data, 'flightItem'),
                              );
                              if (mounted && choice != null)
                                await change('equip', {
                                  'path': data['flightController'],
                                  'item': choice,
                                });
                            }
                          : null,
                    ),
                  ],
                ),
              ),
            if (records(data['weapons']).isNotEmpty) ...[
              inset(const SectionLabel('武器瞄准')),
              inset(
                RefugeSegments(
                  labels: const ['固定', '万向'],
                  value: field(data, 'gimbalMode') == 'GIMBAL' ? 1 : 0,
                  onChanged: (i) {
                    if (enabled)
                      change('gimbalMode', {
                        'value': i == 0 ? 'LOCK' : 'GIMBAL',
                      });
                  },
                ),
              ),
            ],
          ],
        ],
      ],
    );
  }

  // Keep the catalogue's port order within a control role. Only identical
  // assemblies collapse together. Every edit still addresses one full path.
  List<Widget> groupRows(
    BuildContext c,
    String group,
    Map<String, List<RecordMap>> mounts,
    bool enabled,
    bool searching,
  ) {
    final buckets = <String, List<MapEntry<String, List<RecordMap>>>>{};
    const roles = ['pilot', 'mannedTurret', 'remoteOperator', 'pdc'];
    final sorted = group == 'armament'
        ? [
            for (final role in [...roles, 'other'])
              for (final m in mounts.entries)
                if ((roles.contains(m.value.first['control'])
                        ? m.value.first['control']
                        : 'other') ==
                    role)
                  m,
          ]
        : mounts.entries;
    for (final m in sorted) {
      final root = m.value.first;
      final merge =
          group == 'armament' &&
          (root['control'] == 'pdc' ||
              {'Turret', 'TurretBase'}.contains(root['type']) &&
                  root['control'] != 'pilot') &&
          root['item'] != null;
      final signature = merge
          ? m.value
                .map(
                  (p) => [
                    field(p, 'id').substring(m.key.length),
                    p['control'],
                    p['type'],
                    p['item'],
                    p['size'],
                    p['editable'],
                    p['enabled'],
                    p['changed'],
                  ].join(':'),
                )
                .join('|')
          : m.key;
      (buckets[signature] ??= []).add(m);
    }
    final result = <Widget>[];
    for (final list in buckets.values) {
      if (list.length > 1) {
        final root = list.first.value.first;
        final key = '$branch/$ship/group/${list.first.key}';
        final open = mountVisibility[key] ?? false;
        result.add(
          DataRowItem(
            "${field(root, 'value')}  ×${list.length}",
            leading: _equipmentIcon(c, _groups[group]?.$2),
            trailing: Icon(
              open ? CupertinoIcons.chevron_down : CupertinoIcons.chevron_right,
              size: 16,
            ),
            onTap: () => setState(() => mountVisibility[key] = !open),
          ),
        );
        if (!open) continue;
      }
      for (final m in list) {
        result.addAll(
          mountRows(
            c,
            group,
            m.key,
            m.value,
            enabled: enabled,
            searching: searching,
          ),
        );
      }
    }
    return result;
  }

  List<Widget> mountRows(
    BuildContext context,
    String group,
    String mount,
    List<RecordMap> rows, {
    required bool enabled,
    required bool searching,
  }) {
    final colors = prism.Theme.of(context).colorScheme;
    final result = <Widget>[];
    final hidden = <String>[];
    for (final p in rows) {
      final path = field(p, 'id');
      if (hidden.any((prefix) => path.startsWith(prefix))) continue;
      final key = '$branch/$ship/$path';
      final parent = rows.any((row) => field(row, 'id').startsWith('$path/'));
      final expanded = searching || (mountVisibility[key] ?? rows.length <= 4);
      if (parent && !expanded) hidden.add('$path/');
      void toggle() => setState(() => mountVisibility[key] = !expanded);
      final depth =
          (p['depth'] as int?) ?? field(p, 'id').split('/').length - 1;
      final editable = p['editable'] != false;
      final installed = p['item'] != null;
      final count = p['quantity'] as int? ?? 1;
      final mixed = p['mixed'] == true;
      final title = mixed
          ? interfaceLabel(context, '混装导弹')
          : field(p, 'value', '空挂点');
      final label = count > 1 ? '$title ×$count' : field(p, 'label');
      final subtitle = [
        if (count == 1 && label.isNotEmpty) interfaceLabel(context, label),
        if (field(p, 'location').isNotEmpty && field(p, 'location') != label)
          interfaceLabel(context, field(p, 'location')),
        if (p['enabled'] == false) interfaceLabel(context, '已断电'),
      ].join('  ');
      final metrics = mixed ? <RecordMap>[] : records(p['metrics']);
      final rating = field(p, 'rating');
      final size = p['size'];
      final icon = size == null
          ? _equipmentIcon(context, _groups[group]?.$2)
          : Text(
              'S$size',
              style: TextStyle(
                color: p['changed'] == true
                    ? CupertinoColors.systemGreen.resolveFrom(context)
                    : editable
                    ? colors.primary
                    : colors.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            );
      void activate() {
        if (editable) {
          pickComponent(p);
        } else if (parent && !searching) {
          toggle();
        } else if (installed) {
          componentDetails(p);
        }
      }

      final hasMenu = enabled && (editable || installed);
      result.add(
        Semantics(
          expanded: parent && !searching ? expanded : null,
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              start: depth.clamp(0, 3) * 14.0,
            ),
            child: Row(
              children: [
                if (depth > 0)
                  Container(width: 2, height: 34, color: colors.outlineVariant),
                Expanded(
                  child: DataRowItem(
                    count > 1 ? label : title,
                    leading: Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p['changed'] == true
                            ? CupertinoColors.systemGreen
                                  .resolveFrom(context)
                                  .withValues(alpha: .14)
                            : editable
                            ? colors.primary.withValues(alpha: .12)
                            : colors.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          if (icon != null)
                            Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: icon,
                              ),
                            ),
                          if (p['changed'] == true)
                            Positioned(
                              right: -4,
                              bottom: -4,
                              child: Icon(
                                CupertinoIcons.check_mark_circled_solid,
                                size: 14,
                                semanticLabel: interfaceLabel(context, '已更换'),
                                color: CupertinoColors.systemGreen.resolveFrom(
                                  context,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    subtitle: rating.isEmpty ? subtitle : null,
                    caption: rating.isEmpty
                        ? null
                        : Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 3,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                EquipmentMark(rating),
                                if (subtitle.isNotEmpty)
                                  RefugeText(
                                    subtitle,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                    trailing: parent && !searching
                        ? CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(44, 44),
                            onPressed: toggle,
                            child: Icon(
                              expanded
                                  ? CupertinoIcons.chevron_down
                                  : CupertinoIcons.chevron_right,
                              size: 16,
                              semanticLabel: interfaceLabel(
                                context,
                                expanded ? '收起' : '展开',
                              ),
                            ),
                          )
                        : metrics.isNotEmpty
                        ? SizedBox(
                            width: MediaQuery.sizeOf(context).width * .23,
                            child: EquipmentNumbers(metrics),
                          )
                        : editable
                        ? null
                        : Icon(
                            CupertinoIcons.lock_fill,
                            size: 15,
                            color: colors.onSurfaceVariant,
                            semanticLabel: interfaceLabel(context, '固定挂点'),
                          ),
                    onTap: enabled && (parent || editable || installed)
                        ? activate
                        : null,
                  ),
                ),
                Semantics(
                  container: true,
                  button: true,
                  enabled: hasMenu,
                  label: Localizations.localeOf(context).languageCode == 'en'
                      ? '$label actions'
                      : '${label}操作',
                  excludeSemantics: true,
                  onTap: hasMenu ? () => slotActions(p) : null,
                  child: CupertinoButton(
                    minimumSize: const Size(44, 48),
                    padding: EdgeInsets.zero,
                    onPressed: hasMenu ? () => slotActions(p) : null,
                    child: const Icon(CupertinoIcons.ellipsis, size: 20),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return result;
  }
}

class _ShipSummary extends StatelessWidget {
  const _ShipSummary({
    required this.name,
    required this.manufacturer,
    required this.photo,
    required this.channel,
    required this.onTap,
  });
  final String name, manufacturer, photo, channel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = prism.Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: colors.surfaceContainerHigh,
      child: Center(
        child: Icon(
          CupertinoIcons.airplane,
          size: 30,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(16),
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: onTap,
        child: ColoredBox(
          color: colors.surface,
          child: LayoutBuilder(
            builder: (c, box) {
              final width = (box.maxWidth * .38).clamp(76.0, 154.0);
              return Stack(
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: width,
                    child: photo.isEmpty
                        ? placeholder
                        : networkPhoto(
                            photo,
                            fit: BoxFit.cover,
                            cacheWidth:
                                (width * MediaQuery.devicePixelRatioOf(c))
                                    .ceil(),
                            placeholder: placeholder,
                            errorBuilder: (_, _, _) => placeholder,
                          ),
                  ),
                  Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: width + 14,
                      end: 12,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 108),
                      child: Row(
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: colors.surfaceContainerHigh,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 2,
                                      ),
                                      child: RefugeText(
                                        channel,
                                        style: TextStyle(
                                          color: colors.onSurfaceVariant,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  RefugeText(
                                    name,
                                    style: TextStyle(
                                      color: colors.onSurface,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 19,
                                      height: 1.25,
                                    ),
                                  ),
                                  if (manufacturer.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 3),
                                      child: RefugeText(
                                        manufacturer,
                                        style: TextStyle(
                                          color: colors.onSurfaceVariant,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          if (onTap != null) ...[
                            const SizedBox(width: 5),
                            Icon(
                              CupertinoIcons.chevron_forward,
                              size: 14,
                              color: colors.onSurfaceVariant,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PowerBank extends StatelessWidget {
  const _PowerBank({
    required this.data,
    required this.enabled,
    required this.adjust,
    required this.auto,
    required this.onMode,
  });
  final RecordMap data;
  final ValueChanged<String> onMode;
  final bool enabled;
  final Future<void> Function(String, int) adjust;
  final VoidCallback auto;

  void allocate(RecordMap row, int requested) {
    final current = row['value'] as int;
    final limit = ((data['capacity'] as int) - (data['used'] as int) + current)
        .clamp(0, row['max'] as int);
    final threshold = row['threshold'] as int;
    final next = requested.clamp(0, limit);
    final value = current == 0 && next > 0 && limit >= threshold
        ? next.clamp(threshold, limit)
        : next < threshold
        ? 0
        : next;
    if (enabled && current != value) adjust(field(row, 'id'), value);
  }

  @override
  Widget build(BuildContext c) {
    final colors = prism.Theme.of(c).colorScheme;
    final groups = records(data['controls']);
    final rows = (groups.isEmpty ? records(data['consumers']) : groups).indexed
        .toList();
    int rank(RecordMap r) {
      final i = _powerIcons.keys.toList().indexOf(field(r, 'label'));
      return i < 0 ? _powerIcons.length : i;
    }

    rows.sort((a, b) {
      final cmp = rank(a.$2).compareTo(rank(b.$2));
      return cmp == 0 ? a.$1.compareTo(b.$1) : cmp;
    });
    final consumers = rows.map((r) => r.$2);

    final highest = consumers.fold<int>(
      1,
      (n, r) => (r['max'] as int) > n ? r['max'] as int : n,
    );
    final aim = data['aim'];
    Widget meter(String label, String value, double progress) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 76,
            child: RefugeText(
              label,
              style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Container(
              height: 6,
              decoration: BoxDecoration(
                color: colors.outlineVariant,
                borderRadius: BorderRadius.circular(4),
              ),
              clipBehavior: Clip.antiAlias,
              child: Align(
                alignment: Alignment.centerLeft,
                child: MeterEntrance(
                  child: FractionallySizedBox(
                    widthFactor: progress.clamp(0, 1),
                    child: ColoredBox(
                      color: progress > 1
                          ? CupertinoColors.systemOrange
                          : colors.primary,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          RefugeText(
            value,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
    final available =
        (data['capacity'] as int? ?? 0) - (data['used'] as int? ?? 0);
    const height = 142.0;
    return DataGroup(
      children: [
        DataRowItem(
          '能源分配',
          value: "${interfaceLabel(c, '剩余')} $available / ${data['capacity']}",
        ),
        if (data['coolingRatio'] case final num cooling)
          meter('冷却负载', '${(cooling * 100).round()}%', cooling.toDouble()),
        if (aim is Map && (aim['max'] as num) > 0)
          meter(
            '瞄准辅助',
            '${(aim['meters'] as num).round()} m',
            (aim['meters'] as num) / (aim['max'] as num),
          ),
        if (data['shieldActive'] != null && data['shieldActive'] != '0.0')
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                RefugeText(
                  '护盾',
                  style: TextStyle(
                    fontSize: 13,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        children: [
                          Text(
                            "${data['shieldActive']} HP",
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurface,
                            ),
                          ),
                          if (data['regenActive'] != null) ...[
                            const SizedBox(width: 14),
                            Text(
                              "+${data['regenActive']} HP/s",
                              style: TextStyle(
                                fontSize: 13,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 4),
          child: LayoutBuilder(
            builder: (c, box) {
              final width =
                  ((box.maxWidth - 12) / consumers.length.clamp(1, 99)).clamp(
                    43.0,
                    65.0,
                  );
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final row in consumers)
                      SizedBox(
                        width: width,
                        child: Builder(
                          builder: (c) {
                            final assigned = row['value'] as int;
                            final max = row['max'] as int;
                            final label = field(row, 'label');
                            final steps =
                                (row['steps'] as List?)?.cast<int>() ??
                                [row['threshold'] as int];
                            final sizes = [
                              ...steps,
                              for (
                                int i = steps.fold(0, (a, b) => a + b);
                                i < max;
                                i++
                              )
                                1,
                            ];
                            final tint = assigned == 0
                                ? colors.onSurfaceVariant
                                : colors.primary;
                            void hit(double y) {
                              final target = (max - y * highest / height)
                                  .ceil()
                                  .clamp(1, max);
                              allocate(
                                row,
                                target == assigned ? target - 1 : target,
                              );
                            }

                            return Semantics(
                              slider: true,
                              label:
                                  "${interfaceLabel(c, label)} ${field(row, 'name')}",
                              value: '$assigned / $max',
                              increasedValue:
                                  '${(assigned + 1).clamp(0, max)} / $max',
                              decreasedValue:
                                  '${(assigned - 1).clamp(0, max)} / $max',
                              onIncrease: enabled
                                  ? () => allocate(row, assigned + 1)
                                  : null,
                              onDecrease: enabled
                                  ? () => allocate(row, assigned - 1)
                                  : null,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    RefugeText(
                                      '$assigned',
                                      style: TextStyle(
                                        color: tint,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    SizedBox(
                                      height: height * max / highest,
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        key: ValueKey(
                                          'allocation-${row['id']}',
                                        ),
                                        onTapUp: enabled
                                            ? (d) => hit(d.localPosition.dy)
                                            : null,
                                        child: MeterEntrance(
                                          vertical: true,
                                          child: Column(
                                            children: [
                                              for (
                                                int i = sizes.length - 1;
                                                i >= 0;
                                                i--
                                              )
                                                Expanded(
                                                  flex: sizes[i],
                                                  child: Container(
                                                    margin:
                                                        const EdgeInsets.only(
                                                          bottom: 2,
                                                        ),
                                                    alignment: Alignment.center,
                                                    decoration: BoxDecoration(
                                                      color:
                                                          assigned >=
                                                              sizes
                                                                  .take(i + 1)
                                                                  .fold<int>(
                                                                    0,
                                                                    (a, b) =>
                                                                        a + b,
                                                                  )
                                                          ? colors.primary
                                                                .withValues(
                                                                  alpha:
                                                                      i >=
                                                                          steps
                                                                              .length
                                                                      ? .91
                                                                      : .68,
                                                                )
                                                          : colors
                                                                .outlineVariant
                                                                .withValues(
                                                                  alpha: .53,
                                                                ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            3,
                                                          ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    CupertinoButton(
                                      padding: EdgeInsets.zero,
                                      minimumSize: const Size(42, 46),
                                      onPressed: enabled
                                          ? () => allocate(
                                              row,
                                              assigned > 0 ? 0 : steps.first,
                                            )
                                          : null,
                                      child: Semantics(
                                        label: interfaceLabel(c, label),
                                        child: Opacity(
                                          opacity: assigned == 0 ? .42 : 1,
                                          child:
                                              _equipmentIcon(
                                                c,
                                                _powerIcons[label],
                                              ) ??
                                              const Icon(
                                                CupertinoIcons.bolt_fill,
                                                size: 21,
                                              ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: RefugeSegments(
                  labels: const ['SCM', 'NAV'],
                  value: field(data, 'flightMode') == 'NAV' ? 1 : 0,
                  onChanged: (i) {
                    if (enabled) onMode(i == 0 ? 'SCM' : 'NAV');
                  },
                ),
              ),
              const SizedBox(width: 10),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                onPressed: enabled ? auto : null,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(CupertinoIcons.wand_stars, size: 17),
                    SizedBox(width: 5),
                    RefugeText('自动'),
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

class _PlanName extends StatefulWidget {
  const _PlanName();
  @override
  State<_PlanName> createState() => _PlanNameState();
}

class _PlanNameState extends State<_PlanName> {
  String name = '';
  @override
  Widget build(BuildContext context) => prism.AlertDialog(
    title: '保存方案',
    hasFields: true,
    child: CupertinoTextField(
      autofocus: true,
      placeholder: interfaceLabel(context, '方案名称'),
      maxLength: 80,
      onChanged: (v) => setState(() => name = v),
      onSubmitted: (v) {
        if (v.trim().isNotEmpty) Navigator.pop(context, v);
      },
    ),
    actions: [
      prism.TextButton(
        onPressed: () => Navigator.pop(context),
        child: const RefugeText('取消'),
      ),
      prism.TextButton(
        onPressed: name.trim().isEmpty
            ? null
            : () => Navigator.pop(context, name),
        child: const RefugeText('保存'),
      ),
    ],
  );
}
