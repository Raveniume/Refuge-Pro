import 'interface_language.dart';
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

Future<bool> refugeConfirm(
  BuildContext c,
  String title,
  String message,
  String action, {
  bool destructive = false,
}) async =>
    await prism.showFloatingDialog<bool>(
      context: c,
      child: Builder(
        builder: (d) => prism.AlertDialog(
          title: interfaceLabel(c, title),
          destructive: destructive,
          child: RefugeText(message),
          actions: [
            prism.TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const RefugeText('取消'),
            ),
            prism.TextButton(
              onPressed: () => Navigator.pop(d, true),
              child: RefugeText(action),
            ),
          ],
        ),
      ),
    ) ??
    false;

Future<void> refugeNotice(BuildContext c, String title, String message) =>
    prism.showFloatingDialog<void>(
      context: c,
      child: Builder(
        builder: (d) => prism.AlertDialog(
          title: interfaceLabel(c, title),
          child: RefugeText(message),
          actions: [
            prism.TextButton(
              onPressed: () => Navigator.pop(d),
              child: const RefugeText('完成'),
            ),
          ],
        ),
      ),
    );

/// The same header, dismissal target and safe-area treatment used by hangar details.
class RefugeSheetPanel extends StatelessWidget {
  const RefugeSheetPanel({
    super.key,
    required this.title,
    required this.body,
    this.trailing,
    this.footer,
    this.edgeColor,
  });
  final String title;
  final Widget body;
  final Widget? trailing, footer;
  final Color? edgeColor;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: RefugeText(
                  title,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: prism.Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
              Semantics(
                container: true,
                child:
                    trailing ??
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => Navigator.pop(context),
                      child: Icon(
                        CupertinoIcons.xmark_circle_fill,
                        semanticLabel: interfaceLabel(context, '关闭'),
                        size: 27,
                      ),
                    ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _SheetScrollEdge(color: edgeColor, child: body),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              child: footer,
            ),
          ),
      ],
    ),
  );
}

class _SheetScrollEdge extends StatefulWidget {
  const _SheetScrollEdge({required this.child, this.color});
  final Color? color;
  final Widget child;

  @override
  State<_SheetScrollEdge> createState() => _SheetScrollEdgeState();
}

class _SheetScrollEdgeState extends State<_SheetScrollEdge> {
  double? viewportTop;

  @override
  Widget build(BuildContext context) {
    final theme = prism.Theme.of(context);
    final color =
        widget.color ??
        (theme.brightness == Brightness.dark
            ? const Color(0xff2c2c2e)
            : theme.colorScheme.surfaceContainer);
    return NotificationListener<ScrollNotification>(
      onNotification: (event) {
        if (event.depth != 0 || event.metrics.axis != Axis.vertical)
          return false;
        // A picker can pin a search bar above its list. Fade the scrolling
        // viewport only, even as the sheet changes detents or the IME opens.
        final visible =
            event.metrics.extentBefore > 0 ||
            event.metrics.pixels < event.metrics.minScrollExtent ||
            (event is OverscrollNotification && event.overscroll < 0);
        final box = event.context?.findRenderObject();
        final host = context.findRenderObject();
        final next =
            visible &&
                box is RenderBox &&
                host is RenderBox &&
                box.attached &&
                host.attached
            ? box
                  .localToGlobal(Offset.zero, ancestor: host)
                  .dy
                  .clamp(0.0, host.size.height)
            : null;
        if (next != viewportTop) setState(() => viewportTop = next);
        return false;
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (viewportTop case final top?)
            Positioned(
              top: top,
              left: 0,
              right: 0,
              height: 12,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [color, color.withValues(alpha: 0)],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<T?> refugeOptionsSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  double height = .56,
}) => prism.showSheet<T>(
  context: context,
  props: prism.SheetProps(
    detents: [height, .9],
    backgroundColor: prism.Theme.of(context).brightness == Brightness.dark
        ? const Color(0xff2c2c2e)
        : null,
  ),
  builder: (sc) =>
      SizedBox(height: MediaQuery.sizeOf(sc).height, child: builder(sc)),
);

class RefugeChoiceGroup extends StatelessWidget {
  const RefugeChoiceGroup({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Column(
          children: [
            for (final (i, row) in children.indexed) ...[
              if (i > 0)
                SizedBox(
                  height: 1 / MediaQuery.devicePixelRatioOf(context),
                  child: ColoredBox(color: cs.outlineVariant),
                ),
              row,
            ],
          ],
        ),
      ),
    );
  }
}

class RefugeChoiceRow extends StatelessWidget {
  const RefugeChoiceRow({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      onPressed: onTap,
      child: Row(
        children: [
          Expanded(
            child: RefugeText(
              label,
              style: TextStyle(
                color: prism.Theme.of(context).colorScheme.onSurface,
                fontSize: 16,
              ),
            ),
          ),
          if (selected) const Icon(CupertinoIcons.check_mark, size: 18),
        ],
      ),
    ),
  );
}

Future<T?> refugeChoice<T>(
  BuildContext context,
  String title,
  Map<T, String> choices,
  T? selected, {
  double height = .56,
}) => refugeOptionsSheet<T>(
  context,
  (sc) => RefugeSheetPanel(
    title: title,
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        RefugeChoiceGroup(
          children: [
            for (final entry in choices.entries)
              RefugeChoiceRow(
                label: entry.value,
                selected: entry.key == selected,
                onTap: () => Navigator.pop(sc, entry.key),
              ),
          ],
        ),
      ],
    ),
  ),
  height: height,
);
