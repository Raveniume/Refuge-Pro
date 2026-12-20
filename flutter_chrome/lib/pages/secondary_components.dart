import '../catalog_query.dart';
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
  final ValueChanged<String>? onQuery;
  final Future<void> Function()? refresh;
  @override
  Widget build(BuildContext context) {
    final theme = prism.Theme.of(context);
    final page = ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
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
        ? VisiblePageRefresh(onRefresh: refresh!, child: page)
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
  const DataGroup({super.key, required this.children});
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
                  margin: const EdgeInsets.only(left: 16),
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
    this.value,
    this.leading,
    this.trailing,
    this.onTap,
  });
  final String title;
  final String? subtitle, value;
  final Widget? leading, trailing, caption;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final content = prism.ListRow(
      minHeight: 52,
      leading: leading,
      title: RefugeText(
        title,
        style: TextStyle(
          color: cs.onSurface,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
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
  String? current,
) {
  return refugeOptionsSheet<String>(
    context,
    (_) => _Picker(title: title, items: items, current: current),
    height: items.length > 8 ? .78 : .52,
  );
}

class _Picker extends StatefulWidget {
  const _Picker({
    required this.title,
    required this.items,
    required this.current,
  });
  final String title;
  final List<RecordMap> items;
  final String? current;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final filter = CatalogQuery(query);
    final rows = widget.items
        .where(
          (x) => filter.matches([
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
          if (widget.items.length > 8)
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
