import '../catalog_query.dart';
import '../catalog_controls.dart';
import '../interface_language.dart';
// The Android module uses the Cupertino widgets shipped by the pinned SDK.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import '../refuge_dialogs.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../page_header.dart';
import '../root_tab_actions.dart';
import '../account_avatar.dart';
import 'secondary_data.dart';

Future<T?> openPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(prism.CardPageRoute<T>(builder: (_) => page));

const notice = refugeNotice;
Future<bool> confirmAction(
  BuildContext c,
  String title,
  String message,
  String button,
) => refugeConfirm(c, title, message, button, destructive: true);
Widget backButton(BuildContext context) => CupertinoButton(
  padding: EdgeInsets.zero,
  onPressed: () => Navigator.of(context).maybePop(),
  child: Semantics(
    label: '返回',
    child: GlyphIcon(
      Glyphs.chevronBack,
      color: prism.Theme.of(context).colorScheme.primary,
    ),
  ),
);

/// The list is painted behind the dock. Reserve its safe inset at the end only.
class SecondaryPage extends StatelessWidget {
  const SecondaryPage({
    super.key,
    required this.title,
    required this.slivers,
    this.back = false,
    this.actions = const [],
    this.menu = const [],
    this.searchLabel,
    this.initialQuery = '',
    this.controller,
    this.onHour,
    this.onQuery,
    this.refresh,
    this.root = false,
  });
  final String title;
  final List<Widget> slivers;
  final bool back, root;
  final List<PageAction> actions;
  final List<PageMenuItem> menu;
  final String? searchLabel;
  final String initialQuery;
  final ValueChanged<String>? onQuery;
  final Future<void> Function()? refresh, onHour;
  final ScrollController? controller;
  @override
  Widget build(BuildContext context) {
    final theme = prism.Theme.of(context);
    final page = ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          controller: controller,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          // The pinned header already fades the content behind its controls.
          scrollBehavior: ScrollConfiguration.of(
            context,
          ).copyWith(overscroll: false),
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            RefugePinnedHeader(
              color: theme.scaffoldBackgroundColor,
              child: RefugePageHeader(
                title: title,
                rootPage: root,
                leading: back
                    ? backButton(context)
                    : root
                    ? const RefugeAccountAvatar()
                    : null,
                searchLabel: searchLabel,
                initialQuery: initialQuery,
                onQuery: onQuery,
                actions: actions,
                menu: menu,
              ),
            ),
            if (refresh != null)
              CupertinoSliverRefreshControl(onRefresh: refresh),
            ...slivers,
            SliverToBoxAdapter(
              child: SizedBox(
                height: root
                    ? prism.NavigationDock.insetOf(context) + 18
                    : MediaQuery.paddingOf(context).bottom + 30,
              ),
            ),
          ],
        ),
      ),
    );
    return !root && refresh != null
        ? VisiblePageRefresh(onRefresh: onHour ?? refresh!, child: page)
        : page;
  }
}

Widget inset(
  Widget child, {
  double top = 8,
  double bottom = 0,
  double horizontal = 16,
}) => SliverPadding(
  padding: EdgeInsets.fromLTRB(horizontal, top, horizontal, bottom),
  sliver: SliverToBoxAdapter(child: child),
);

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 10, 4, 6),
    child: RefugeText(
      text,
      style: TextStyle(
        color: prism.Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class DataGroup extends StatelessWidget {
  const DataGroup({super.key, required this.children, this.dividerInset = 16});
  final double dividerInset;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final colors = prism.Theme.of(context).colorScheme;
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: colors.surface,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0)
                Container(
                  margin: EdgeInsetsDirectional.only(start: dividerInset),
                  height: 1 / MediaQuery.devicePixelRatioOf(context),
                  color: colors.outlineVariant,
                ),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

class DataRowItem extends StatelessWidget {
  const DataRowItem(
    this.title, {
    super.key,
    this.subtitle,
    this.caption,
    this.illustrated = false,
    this.titleSuffix,
    this.compact = false,
    this.value,
    this.leading,
    this.trailing,
    this.onTap,
  });
  final String title;
  final String? subtitle, value;
  final Widget? leading, trailing, caption, titleSuffix;
  final bool illustrated, compact;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final label = RefugeText(
      title,
      style: TextStyle(
        color: cs.onSurface,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
    );
    final content = prism.ListRow(
      minHeight: illustrated ? 66 : 52,
      padding: compact
          ? const EdgeInsetsDirectional.only(start: 10, end: 2)
          : const EdgeInsets.symmetric(horizontal: 16),
      horizontalTitleGap: compact
          ? 10
          : illustrated
          ? 12
          : null,
      leading: leading,
      title: titleSuffix == null
          ? label
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: label),
                titleSuffix!,
              ],
            ),
      subtitle: caption != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (subtitle?.isNotEmpty == true)
                  RefugeText(
                    subtitle!,
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                  ),
                caption!,
              ],
            )
          : subtitle?.isNotEmpty == true
          ? RefugeText(subtitle!, style: TextStyle(color: cs.onSurfaceVariant))
          : null,
      trailing:
          trailing ??
          (value?.isNotEmpty == true
              ? ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * .46,
                  ),
                  child: RefugeText(
                    value!,
                    textAlign: TextAlign.end,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                )
              : onTap != null
              ? GlyphIcon(
                  Glyphs.chevronForward,
                  size: 15,
                  color: cs.onSurfaceVariant,
                )
              : null),
    );
    return onTap == null
        ? content
        : Semantics(
            button: true,
            child: CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size.fromHeight(48),
              alignment: Alignment.centerLeft,
              onPressed: onTap,
              child: content,
            ),
          );
  }
}

class RequestStatus extends StatelessWidget {
  const RequestStatus({
    super.key,
    this.error,
    this.busy = false,
    this.empty = false,
    this.refreshed = false,
    this.onRetry,
  });
  final String? error;
  final bool busy, empty, refreshed;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) {
    if (error == null && busy && empty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CupertinoActivityIndicator()),
      );
    }
    if (error == null && (busy || !empty)) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        child: Row(
          children: [
            Expanded(
              child: RefugeText(
                error ?? '没有符合条件的结果',
                style: TextStyle(
                  color: prism.Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 14,
                ),
              ),
            ),
            if (error != null && onRetry != null)
              CupertinoButton(
                onPressed: onRetry,
                child: const RefugeText('重试'),
              ),
          ],
        ),
      ),
    );
  }
}

List<Widget> detailSections(RecordMap data) => [
  for (final section in records(data['sections'])) ...[
    if (field(section, 'title').isNotEmpty)
      inset(SectionLabel(field(section, 'title'))),
    inset(
      DataGroup(
        children: [
          for (final r in records(section['rows']))
            _DetailField(field(r, 'label'), field(r, 'value')),
        ],
      ),
    ),
  ],
  if (field(data, 'source').isNotEmpty)
    inset(SectionLabel(field(data, 'source'))),
];

class _DetailField extends StatelessWidget {
  const _DetailField(this.label, this.value);

  final String label, value;

  @override
  Widget build(BuildContext context) => prism.ListRow(
    minHeight: 52,
    title: OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      spacing: 16,
      overflowSpacing: 4,
      overflowAlignment: OverflowBarAlignment.start,
      children: [
        RefugeText(label),
        if (value.isNotEmpty)
          RefugeText(
            value,
            style: prism.AppTextStyle.subheadline
                .of(context)
                .copyWith(
                  color: prism.Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
      ],
    ),
  );
}

Future<String?> chooseItem(
  BuildContext context,
  String title,
  List<RecordMap> items,
  String? current, {
  ValueChanged<bool>? onScope,
  int localCount = 1,
  String? currentLabel,
}) {
  return refugeOptionsSheet<String>(
    context,
    (_) => _Picker(
      title: title,
      items: items,
      current: current,
      onScope: onScope,
      localCount: localCount,
      currentLabel: currentLabel,
    ),
    height: items.length > 8 || onScope != null ? .83 : .58,
  );
}

/// The same compact grade mark is used on directory, detail and fitting views.
class EquipmentMark extends StatelessWidget {
  const EquipmentMark(this.value, {super.key, this.color});
  final Color? color;
  final String value;
  @override
  Widget build(BuildContext context) {
    final theme = prism.Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final tint =
        color ??
        switch (value.split(' ').first.toLowerCase()) {
          '红外' ||
          'ir' => dark ? const Color(0xffffac9e) : const Color(0xff9c3322),
          '实弹' ||
          'ballistic' ||
          '工' ||
          'ind' => dark ? const Color(0xffffc583) : const Color(0xff884300),
          '民' ||
          'civil' => dark ? const Color(0xff8ae1ca) : const Color(0xff026653),
          '截面' ||
          'cs' ||
          '畸变' ||
          'distortion' ||
          '隐' ||
          'stealth' => dark ? const Color(0xffc6b2ff) : const Color(0xff5d3a99),
          '竞' ||
          'comp' => dark ? const Color(0xffffa8bf) : const Color(0xff98234b),
          _ => dark ? const Color(0xff95c9ff) : const Color(0xff175492),
        };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tint.withValues(alpha: dark ? .14 : .09),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: RefugeText(
          value,
          style: TextStyle(
            color: tint,
            fontWeight: FontWeight.w600,
            fontSize: 12,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}

String metricValue(RecordMap row) {
  final value = field(row, 'value');
  final unit = field(row, 'unit');
  return [value, if (unit.isNotEmpty) unit else field(row, 'name')].join(' ');
}

class EquipmentNumbers extends StatelessWidget {
  const EquipmentNumbers(this.rows, {super.key});
  final List<RecordMap> rows;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (i, row) in rows.take(2).indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: row['key'] == '制导方式'
                  ? EquipmentMark(field(row, 'value'))
                  : RefugeText(
                      metricValue(row),
                      style: TextStyle(
                        color: i == 0 ? cs.onSurface : cs.onSurfaceVariant,
                        fontWeight: i == 0 ? FontWeight.w600 : FontWeight.w400,
                        fontSize: i == 0 ? 14 : 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
            ),
          ),
      ],
    );
  }
}

/// Column definitions come from the complete candidate list. Filtering does
/// not move a spec into a different column when one item lacks a value.
class _PartComparison extends StatefulWidget {
  const _PartComparison(this.all, this.rows, this.current, this.bulk);
  final bool bulk;
  final List<RecordMap> all, rows;
  final String? current;
  @override
  State<_PartComparison> createState() => _PartComparisonState();
}

class _PartComparisonState extends State<_PartComparison> {
  String? sort;
  bool descending = true;
  RecordMap? metric(RecordMap row, String key) {
    final cell = records(
      row['metrics'],
    ).where((m) => m['key'] == key).firstOrNull;
    return widget.bulk && cell?['bulk'] != null
        ? {...cell!, 'value': cell['bulk']}
        : cell;
  }

  @override
  Widget build(BuildContext c) {
    final theme = prism.Theme.of(c);
    final cs = theme.colorScheme;
    final english = Localizations.localeOf(c).languageCode == 'en';
    final sizes = widget.all.map((r) => r['size']).toSet();
    final graded = widget.all.any((r) => field(r, 'rating').isNotEmpty);
    final specs = <String, RecordMap>{
      for (final row in widget.all)
        for (final m in records(row['metrics'])) field(m, 'key'): m,
    };
    final keys = specs.keys.take(2).toList();
    final baseline = widget.all
        .where((r) => r['id'] == widget.current)
        .firstOrNull;
    final rows = [...widget.rows];
    if (sort != null) {
      double? value(RecordMap row) => double.tryParse(
        field(metric(row, sort!) ?? {}, 'value').replaceAll(',', ''),
      );
      rows.sort((left, right) {
        final a = value(left), b = value(right);
        if (a == null || b == null) {
          if (a == b) {
            final order = field(
              metric(left, sort!) ?? {},
              'value',
            ).compareTo(field(metric(right, sort!) ?? {}, 'value'));
            return descending ? -order : order;
          }
          return a == null ? 1 : -1;
        }
        final order = descending ? b.compareTo(a) : a.compareTo(b);
        return order == 0
            ? field(left, 'name').compareTo(field(right, 'name'))
            : order;
      });
    }
    final hint = TextStyle(
      color: cs.onSurfaceVariant,
      fontSize: 12,
      fontWeight: FontWeight.w500,
    );
    final narrow =
        MediaQuery.sizeOf(c).width < 345 ||
        MediaQuery.textScalerOf(c).scale(14) > 16;
    final markerWidth = graded ? (english ? 64.0 : 48.0) : 0.0;
    Widget? difference(String k, RecordMap? row) {
      if (row == null) return null;
      final b = metric(row, k);
      if (b == null) return null;
      final a = baseline == null ? null : metric(baseline, k);
      final reference = field(b, 'baseline');
      if (reference.isEmpty &&
          (row['id'] == widget.current || a == null || a['unit'] != b['unit']))
        return null;
      final was = double.tryParse(
        (reference.isNotEmpty ? reference : field(a!, 'value')).replaceAll(
          ',',
          '',
        ),
      );
      final now = double.tryParse(field(b, 'value').replaceAll(',', ''));
      if (was == null ||
          now == null ||
          was == now ||
          !now.isFinite ||
          !was.isFinite)
        return null;
      final delta = now - was;
      final up = k == '量子燃耗' ? delta < 0 : delta > 0;
      final magnitude = delta.abs();
      final digits = magnitude == magnitude.round()
          ? 0
          : magnitude < .01
          ? 4
          : 2;
      return Text(
        '${delta > 0 ? "+" : "−"}${magnitude.toStringAsFixed(digits)}',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: up
              ? (theme.brightness == Brightness.dark
                    ? const Color(0xff5add94)
                    : const Color(0xff197442))
              : CupertinoColors.systemRed.resolveFrom(c),
        ),
      );
    }

    Widget column(String k, RecordMap? row) {
      final def = specs[k]!;
      final number = row == null ? null : metric(row, k);
      final active = sort == k;
      final unit = field(def, 'unit');
      final name = field(def, 'name');
      final selected = field(row ?? {}, 'id') == widget.current;
      final width = k == '制导方式'
          ? (english ? 56.0 : 44.0)
          : keys.length > 1
          ? (english ? 62.0 : 54.0)
          : 75.0;
      return SizedBox(
        width: width,
        child: Align(
          alignment: Alignment.centerRight,
          child: row == null
              ? CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: Size(width, 44),
                  alignment: Alignment.centerRight,
                  onPressed: () => setState(() {
                    if (active && !descending) {
                      sort = null;
                      descending = true;
                    } else {
                      descending = !active;
                      sort = k;
                    }
                  }),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (active)
                          Icon(
                            descending
                                ? CupertinoIcons.arrow_down
                                : CupertinoIcons.arrow_up,
                            size: 11,
                            color: cs.primary,
                          ),
                        RefugeText(
                          name,
                          style: hint.copyWith(
                            color: active ? cs.primary : cs.onSurfaceVariant,
                          ),
                        ),
                        if (unit.isNotEmpty)
                          RefugeText(
                            ' $unit',
                            style: hint.copyWith(fontSize: 10),
                          ),
                      ],
                    ),
                  ),
                )
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (k == '制导方式' && number != null)
                        EquipmentMark(field(number, 'value'))
                      else
                        RefugeText(
                          field(number ?? {}, 'value', '—'),
                          style: TextStyle(
                            color: selected ? cs.primary : cs.onSurface,
                            fontSize: 14,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      if (difference(k, row) case final Widget delta) delta,
                    ],
                  ),
                ),
        ),
      );
    }

    Widget content(RecordMap? row) {
      final selected = row != null && widget.current == row['id'];
      final rating = field(row ?? {}, 'rating');
      final name = row == null
          ? (english ? 'Name' : '名称')
          : field(row, 'name', field(row, 'label'));
      final title = Row(
        children: [
          Expanded(
            child: Text(
              name,
              style: row == null
                  ? hint
                  : TextStyle(
                      fontSize: 15,
                      height: 1.23,
                      fontWeight: FontWeight.w500,
                      color: selected ? cs.primary : cs.onSurface,
                    ),
            ),
          ),
          if (widget.bulk && row != null && row['compatible'] != null)
            Text(
              " ×${row['compatible']}",
              style: hint.copyWith(color: cs.primary),
            ),
          if (row != null && sizes.length > 1 && row['size'] != null)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: RefugeText('S${row['size']}', style: hint),
            ),
          if (graded)
            SizedBox(
              width: markerWidth,
              child: Center(
                child: row == null
                    ? RefugeText(english ? 'Class' : '品类', style: hint)
                    : rating.isEmpty
                    ? RefugeText('—', style: hint)
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        child: EquipmentMark(rating),
                      ),
              ),
            ),
        ],
      );
      return Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          row == null ? 0 : 7,
          12,
          row == null ? 0 : 7,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 23,
              child: selected
                  ? Icon(CupertinoIcons.check_mark, size: 16, color: cs.primary)
                  : null,
            ),
            Expanded(
              child: narrow && row != null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        if (records(row['metrics']).isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Wrap(
                              spacing: 12,
                              runSpacing: 4,
                              children: [
                                for (final m in records(row['metrics']))
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (m['key'] == '制导方式')
                                        EquipmentMark(field(m, 'value'))
                                      else
                                        RefugeText(metricValue(m), style: hint),
                                      if (difference(field(m, 'key'), row)
                                          case final Widget delta) ...[
                                        const SizedBox(width: 4),
                                        delta,
                                      ],
                                    ],
                                  ),
                              ],
                            ),
                          ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: title),
                        if (!narrow)
                          for (final k in keys) ...[
                            const SizedBox(width: 12),
                            column(k, row),
                          ],
                      ],
                    ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Column(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 38),
            child: content(null),
          ),
          Expanded(
            child: ClipRSuperellipse(
              borderRadius: BorderRadius.circular(16),
              child: ColoredBox(
                color: cs.surface,
                child: ListView.separated(
                  padding: EdgeInsets.zero,
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => Container(
                    margin: const EdgeInsets.only(left: 32),
                    height: 1 / MediaQuery.devicePixelRatioOf(c),
                    color: cs.outlineVariant,
                  ),
                  itemBuilder: (_, i) {
                    final row = rows[i], selected = widget.current == row['id'];
                    return Semantics(
                      selected: selected,
                      button: true,
                      child: ColoredBox(
                        color: selected
                            ? cs.primary.withValues(alpha: .085)
                            : const Color(0x00000000),
                        child: CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size.fromHeight(50),
                          onPressed: () => Navigator.pop(c, field(row, 'id')),
                          child: content(row),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Picker extends StatefulWidget {
  const _Picker({
    required this.title,
    required this.items,
    required this.current,
    required this.onScope,
    required this.localCount,
    required this.currentLabel,
  });
  final String title;
  final List<RecordMap> items;
  final String? current, currentLabel;
  final ValueChanged<bool>? onScope;
  final int localCount;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  bool bulk = false;
  String query = '';
  @override
  Widget build(BuildContext context) {
    final filter = CatalogQuery(query);
    final rows = widget.items
        .where(
          (x) => filter.matchesEquipment(field(x, 'ratingTerms'), [
            if (x['component'] == true && x['size'] != null) 'S${x['size']}',
            field(x, 'subtitle'),
            for (final key in ['name', 'label', 'alias', 'originalName', 'id'])
              field(x, key),
            englishLabel(field(x, 'name')),
          ]),
        )
        .toList();
    final colors = prism.Theme.of(context).colorScheme;
    return RefugeSheetPanel(
      title: widget.title,
      body: Column(
        children: [
          if (widget.onScope != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 9),
              child: RefugeSegments(
                value: bulk ? 1 : 0,
                labels: [
                  widget.localCount > 1
                      ? "${interfaceLabel(context, '本组')} ×${widget.localCount}"
                      : '当前挂点',
                  '同规格全部',
                ],
                onChanged: (v) {
                  setState(() => bulk = v == 1);
                  widget.onScope!(bulk);
                },
              ),
            ),
          if ((widget.currentLabel ?? '').isNotEmpty &&
              widget.current != null &&
              widget.items.firstOrNull?['component'] == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Row(
                children: [
                  RefugeText(
                    '当前装备',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.currentLabel!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.primary,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (widget.items.length > 8 ||
              widget.items.any((row) => field(row, 'ratingTerms').isNotEmpty))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: CupertinoSearchTextField(
                placeholder: interfaceLabel(context, '搜索'),
                onChanged: (value) => setState(() => query = value),
              ),
            ),
          Expanded(
            child: rows.isEmpty
                ? const Center(child: RefugeText('没有符合条件的结果'))
                : widget.items.first['component'] == true
                ? _PartComparison(widget.items, rows, widget.current, bulk)
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    itemCount: rows.length,
                    itemBuilder: (_, i) {
                      final row = rows[i];
                      final id = field(row, 'id');
                      final selected = widget.current == id;
                      return Semantics(
                        selected: selected,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(i == 0 ? 16 : 0),
                              bottom: Radius.circular(
                                i == rows.length - 1 ? 16 : 0,
                              ),
                            ),
                          ),
                          child: Column(
                            children: [
                              DataRowItem(
                                field(row, 'name', field(row, 'label')),
                                subtitle: field(row, 'subtitle'),
                                trailing: selected
                                    ? GlyphIcon(
                                        Glyphs.check,
                                        color: colors.primary,
                                      )
                                    : const SizedBox.shrink(),
                                onTap: () => Navigator.pop(context, id),
                              ),
                              if (i + 1 < rows.length)
                                Container(
                                  margin: const EdgeInsets.only(left: 16),
                                  height:
                                      1 /
                                      MediaQuery.devicePixelRatioOf(context),
                                  color: colors.outlineVariant,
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
  }
}

/// Keep the layout and hit region stable while the fill grows into place.
class MeterEntrance extends StatelessWidget {
  const MeterEntrance({super.key, required this.child, this.vertical = false});
  final Widget child;
  final bool vertical;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 620),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (_, value, body) => Transform.scale(
        alignment: vertical ? Alignment.bottomCenter : Alignment.centerLeft,
        scaleX: vertical ? 1 : value,
        scaleY: vertical ? value : 1,
        transformHitTests: false,
        child: body,
      ),
    );
  }
}
