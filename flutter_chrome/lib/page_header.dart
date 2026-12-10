import 'interface_language.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart'
    show pageToolbarHeight, TonalButtonSize, barButtonGap, appBarActionInset;
import 'flclash/scaffold.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'header_model.dart';

class PageAction {
  const PageAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.badge = 0,
  });
  final String label, icon;
  final VoidCallback? onPressed;
  final int badge;
}

class PageMenuItem {
  const PageMenuItem({
    required this.label,
    this.icon,
    this.onPressed,
    this.children = const [],
    this.checked,
  });
  final String label;
  final String? icon;
  final VoidCallback? onPressed;
  final List<PageMenuItem> children;
  final bool? checked;
}

class RefugePageHeader extends StatefulWidget {
  const RefugePageHeader({
    super.key,
    required this.title,
    this.rootPage = false,
    this.leading,
    this.searchLabel,
    this.initialQuery = '',
    this.onQuery,
    this.actions = const [],
    this.menu = const [],
    this.moreLabel = '更多操作',
  });
  final String title, moreLabel, initialQuery;
  final bool rootPage;
  final String? searchLabel;
  final Widget? leading;
  final ValueChanged<String>? onQuery;
  final List<PageAction> actions;
  final List<PageMenuItem> menu;
  @override
  State<RefugePageHeader> createState() => _PageHeaderState();
}

class _PageHeaderState extends State<RefugePageHeader> {
  final _bar = GlobalKey<RefugeBarState>();
  late bool _expanded = widget.initialQuery.isNotEmpty;
  late String _query = widget.initialQuery;

  @override
  Widget build(BuildContext context) {
    final callbacks = <String, VoidCallback?>{};
    Map<String, dynamic> encodeMenu(PageMenuItem item, String id) {
      callbacks[id] = item.onPressed;
      return {
        'id': id,
        'label': interfaceLabel(context, item.label),
        'icon': item.icon,
        'checked': item.checked,
        'children': [
          for (var i = 0; i < item.children.length; i++)
            encodeMenu(item.children[i], '$id.$i'),
        ],
      };
    }

    final actions = <Map<String, dynamic>>[];
    for (final (i, item) in widget.actions.indexed) {
      callbacks['a$i'] = item.onPressed;
      actions.add({
        'id': 'a$i',
        'label': interfaceLabel(context, item.label),
        'icon': item.icon,
        'enabled': item.onPressed != null,
        'badge': item.badge,
      });
    }
    final model = HeaderModel.fromWire({
      'id': widget.title,
      'expanded': _expanded,
      'query': _query,
      'searchLabel': widget.searchLabel == null ? null : interfaceLabel(context, widget.searchLabel!),
      'moreLabel': interfaceLabel(context, widget.moreLabel),
      'actions': actions,
      'menu': [
        for (var i = 0; i < widget.menu.length; i++)
          encodeMenu(widget.menu[i], 'm$i'),
      ],
    });
    final width = MediaQuery.sizeOf(context).width;
    final compact = widget.rootPage && width < 360;
    final edge = compact ? 4.0 : 8.0;
    final buttons =
        widget.actions.length +
        (widget.searchLabel == null ? 0 : 1) +
        (widget.menu.isEmpty ? 0 : 1);
    final titleSpace =
        width -
        2 * edge -
        (compact ? 10 : 16) -
        (widget.leading == null ? 0 : 48 + (compact ? 8 : 16)) -
        appBarActionInset(true) -
        buttons * TonalButtonSize.bar.button -
        (widget.menu.isEmpty ? 0 : barButtonGap);
    // Root titles are Chinese. Measure their actual rendered advance, including
    // the current font and accessibility scaling, before fitting the actions.
    final titleStyle = TextStyle(
      fontSize: widget.rootPage ? 22 : 21,
      height: 28 / 22,
      fontWeight: widget.rootPage ? FontWeight.w800 : FontWeight.w700,
    );
    final separateRows =
        widget.rootPage &&
        TextPainter.computeWidth(
              text: TextSpan(
                text: interfaceLabel(context, widget.title),
                style: DefaultTextStyle.of(context).style.merge(titleStyle),
              ),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            ) >
            titleSpace;
    final heading = Row(
      children: [
        SizedBox(width: compact ? 10 : 16),
        if (widget.leading != null) ...[
          if (widget.rootPage)
            widget.leading!
          else
            SizedBox.square(
              dimension: 44,
              child: prism.LiquidGlassScope.of(context)
                  ? prism.LiquidGlass(
                      style: prism.LiquidGlassStyle.toolbarButton(
                        prism.Theme.of(context).colorScheme,
                      ),
                      borderRadius: BorderRadius.circular(22),
                      child: widget.leading,
                    )
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: prism.Theme.of(
                          context,
                        ).colorScheme.surfaceContainer,
                      ),
                      child: widget.leading,
                    ),
            ),

          SizedBox(width: widget.rootPage && !compact ? 16 : 8),
        ],
        Flexible(
          child: RefugeText(
            widget.title,
            maxLines: separateRows ? null : 1,
            overflow: TextOverflow.ellipsis,
            style: titleStyle,
          ),
        ),
      ],
    );
    return PopScope(
      canPop: !_expanded || !TickerMode.valuesOf(context).enabled,
      onPopInvokedWithResult: (didPop, _) {
        if (TickerMode.valuesOf(context).enabled && !didPop && _expanded)
          _bar.currentState?.closeSearch();
      },
      child: Padding(
        padding: widget.rootPage
            ? EdgeInsets.fromLTRB(edge, 16, edge, 4)
            : EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (separateRows) heading,
            SizedBox(
              height: 56,
              child: OverflowBox(
                minHeight: pageToolbarHeight,
                maxHeight: pageToolbarHeight,
                child: RefugeBar(
                  key: _bar,
                  model: model,
                  motion: !MediaQuery.disableAnimationsOf(context),
                  leading: separateRows ? null : heading,
                  onPopup: (_, _) {},
                  onEvent: (event, [value]) {
                    switch (event) {
                      case 'searchOpen':
                        setState(() => _expanded = true);
                      case 'searchClose':
                        setState(() {
                          _expanded = false;
                          _query = '';
                        });
                        widget.onQuery?.call('');
                      case 'query':
                        _query = value ?? '';
                        widget.onQuery?.call(_query);
                      case 'action':
                      case 'pick':
                        callbacks[value]?.call();
                    }
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The viewport lays this header out at its intrinsic height, including wrapped titles.
/// Scrolled content paints behind the gradient and the interactive material above it.
class RefugePinnedHeader extends StatelessWidget {
  const RefugePinnedHeader({
    super.key,
    required this.color,
    required this.child,
  });
  final Color color;
  final Widget child;
  @override
  Widget build(BuildContext context) => PinnedHeaderSliver(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color,
            color.withValues(alpha: .86),
            color.withValues(alpha: 0),
          ],
          stops: const [0, .48, 1],
        ),
      ),
      child: child,
    ),
  );
}
