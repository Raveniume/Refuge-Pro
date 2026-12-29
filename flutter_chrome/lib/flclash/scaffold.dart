import '../interface_language.dart';
// Android host adapter for FlClash's adapted scaffold_search.dart.
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/control_capsule.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../header_model.dart';
import '../refuge_glyphs.dart';

part 'scaffold_search.dart';

// FlClash's original scaffold_search part uses Glyphs.search for its traveling
// magnifier. Bind it to the same Refuge glyph at both ends of the transition.
typedef Glyphs = RefugeGlyphs;

const _glyphs = <String, Glyph>{
  'close': RefugeGlyphs.close,
  'back': RefugeGlyphs.back,
  'search': RefugeGlyphs.search,
  'more': RefugeGlyphs.more,
  'check': RefugeGlyphs.check,
  'sort': RefugeGlyphs.sort,
  'down': RefugeGlyphs.down,
  'up': RefugeGlyphs.up,
  'upgrade': RefugeGlyphs.upgrade,
  'cart': RefugeGlyphs.bag,
  'filter': RefugeGlyphs.filter,
  'log': RefugeGlyphs.log,
  'refresh': RefugeGlyphs.refresh,
  'reset': RefugeGlyphs.reset,
  'save': RefugeGlyphs.save,
  'undo': RefugeGlyphs.undo,
  'redo': RefugeGlyphs.redo,
  'bookmark': RefugeGlyphs.bookmark,
  'bookmarked': RefugeGlyphs.bookmarked,
  'analytics': RefugeGlyphs.analytics,
  'featured': RefugeGlyphs.featured,
  'settings': RefugeGlyphs.settings,
  'profile': RefugeGlyphs.person,
  'loadout': RefugeGlyphs.loadout,
};

Rect? _bounds(GlobalKey key, {RenderBox? ancestor}) {
  final box = key.currentContext?.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  final result = MatrixUtils.transformRect(
    box.getTransformTo(ancestor),
    Offset.zero & box.size,
  );
  return result.isFinite && !result.isEmpty ? result : null;
}

class RefugeBar extends StatefulWidget {
  const RefugeBar({
    super.key,
    required this.model,
    required this.onEvent,
    required this.onPopup,
    required this.motion,
    this.leading,
  });
  final HeaderModel model;
  final void Function(String action, [String? value]) onEvent;
  final void Function(TransitionRoute<dynamic> route, GlobalKey menuKey)
  onPopup;
  final bool motion;
  final Widget? leading;
  @override
  State<RefugeBar> createState() => RefugeBarState();
}

class RefugeBarState extends State<RefugeBar>
    with SingleTickerProviderStateMixin {
  final _barKey = GlobalKey();
  final _groupKey = GlobalKey();
  final _leadKey = GlobalKey();
  final _fieldKey = GlobalKey();
  final _cancelKey = GlobalKey();
  final _menuKey = GlobalKey();
  final _moreKey = GlobalKey();
  final _origin = ValueNotifier<_SearchOrigin?>(null);
  late final _motion = _SearchMotion(this);
  late final _groupOpacity = _motion.drive((f) => f.leadOpacity);
  late final _titleOpacity = _motion.drive((f) => f.titleOpacity);
  late final _fieldOpacity = _motion.drive((f) => f.fieldOpacity);
  late final _text = TextEditingController(text: widget.model.query);
  final _focus = FocusNode();
  late bool searching = widget.model.expanded;

  double get titleOpacity => _motion.frame.titleOpacity;
  bool get editorFocused => searching && _focus.hasFocus;
  Iterable<Rect> get interactiveBounds sync* {
    for (final key
        in searching ? [_fieldKey, _cancelKey] : [_groupKey, _moreKey]) {
      final rect = _bounds(key);
      if (rect != null) yield rect;
    }
  }

  Iterable<Rect> get glassBounds sync* {
    for (final key in [
      if (_motion.frame.leadOpacity > 0) ...[_groupKey, _moreKey],
      if (_motion.frame.fieldOpacity > 0) ...[_fieldKey, _cancelKey],
    ]) {
      final rect = _bounds(key);
      if (rect != null) yield rect;
    }
  }

  @override
  void initState() {
    super.initState();
    _motion.jumpTo(open: searching);
  }

  @override
  void didUpdateWidget(RefugeBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final model = widget.model;
    if (model.expanded != oldWidget.model.expanded &&
        model.expanded != searching) {
      searching = model.expanded;
      _motion.jumpTo(open: searching);
      if (!searching) _focus.unfocus();
    }
    if (!_focus.hasFocus &&
        model.query != oldWidget.model.query &&
        model.query != _text.text) {
      _text.value = TextEditingValue(
        text: model.query,
        selection: TextSelection.collapsed(offset: model.query.length),
      );
    }
    if (oldWidget.motion && !widget.motion) _motion.jumpTo(open: searching);
  }

  _SearchOrigin? _measureOrigin() {
    final bar = _barKey.currentContext?.findRenderObject();
    if (bar is! RenderBox) return null;
    final group = _bounds(_groupKey, ancestor: bar);
    return group == null
        ? null
        : _SearchOrigin.of(
            group,
            lead: _bounds(_leadKey, ancestor: bar),
            leading: null,
          );
  }

  void _move(bool open) {
    if (!widget.motion || context.disableAnimations) {
      _motion.jumpTo(open: open);
    } else {
      _motion.moveTo(
        open: open,
        returns: _origin.value?.lone == true
            ? _SearchReturn.droplet
            : _SearchReturn.group,
      );
    }
  }

  void _open() {
    if (searching) return;
    _origin.value = _measureOrigin();
    setState(() => searching = true);
    _move(true);
    widget.onEvent('searchOpen');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && searching) _focus.requestFocus();
    });
  }

  bool closeSearch() {
    if (!searching) return false;
    final bar = _barKey.currentContext?.findRenderObject();
    final field = bar is RenderBox ? _bounds(_fieldKey, ancestor: bar) : null;
    _origin.value = _origin.value?.withField(field);
    _focus.unfocus();
    _text.clear();
    setState(() => searching = false);
    _move(false);
    widget.onEvent('searchClose');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !searching)
        _origin.value = _measureOrigin()?.withField(field) ?? _origin.value;
    });
    return true;
  }

  PopupMenuItem _menuItem(HeaderItem item) => PopupMenuItem(
    label: item.label,
    glyph: _glyphs[item.icon],
    checked: item.checked,
    subItems: item.children.map(_menuItem).toList(),
    onPressed: item.enabled && item.children.isEmpty
        ? () => widget.onEvent('pick', item.id)
        : null,
  );

  Widget _action(HeaderItem item) {
    final glyph = _glyphs[item.icon] ?? Glyphs.more;
    return Semantics(
      value: item.badge > 0 ? item.badge.toString() : null,
      child: AppBarActionButton(
        data: IconButtonData(
          glyph: glyph,
          tooltip: item.label,
          onPressed: item.enabled
              ? () => widget.onEvent('action', item.id)
              : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final label = model.searchLabel;
    final hasGroup = model.actions.isNotEmpty;
    final buttonSize = TonalButtonSize.bar.button;
    final buttons = <Widget>[
      ...model.actions.map(_action),
      if (label != null)
        if (hasGroup)
          _SearchLead(
            key: _leadKey,
            motion: _motion,
            child: AppBarActionButton(
              data: IconButtonData(
                glyph: Glyphs.search,
                tooltip: label,
                onPressed: _open,
              ),
            ),
          )
        else
          AppBarActionButton(
            data: IconButtonData(
              glyph: Glyphs.search,
              tooltip: label,
              onPressed: _open,
            ),
            icon: _SearchGlyph(
              motion: _motion,
              child: const GlyphIcon(Glyphs.search),
            ),
          ),
    ];
    final glass = LiquidGlassScope.of(context);
    final colors = context.colorScheme;
    // Same exterior shadow as RefugeGlassStyle.controlShadow in the four-tab build.
    const shadows = [
      BoxShadow(color: Color(0x24000000), blurRadius: 10, offset: Offset(0, 2)),
    ];
    final group = Stack(
      clipBehavior: Clip.none,
      children: [
        TonalButtonGroup(shadows: shadows, children: buttons),
        // Paint after the whole glass group. Neither the per-button press clip
        // nor the capsule's highlight can cover any part of the badge.
        for (final (i, item) in model.actions.indexed)
          if (item.badge > 0)
            PositionedDirectional(
              start: i * buttonSize,
              width: buttonSize,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Align(
                    alignment: const AlignmentDirectional(.78, -.76),
                    child: SizedBox(
                      key: ValueKey('badge:${item.label}'),
                      width: item.badge > 99 ? 22 : 16,
                      height: 16,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ControlCapsule(colors.surface),
                          Padding(
                            padding: EdgeInsets.all(
                              1 / MediaQuery.devicePixelRatioOf(context),
                            ),
                            child: const ControlCapsule(Color(0xffff8a00)),
                          ),
                          Center(
                            child: Text(
                              item.badge > 99 ? '99+' : item.badge.toString(),
                              style: TextStyle(
                                color: const Color(0xffffffff),
                                fontSize: item.badge > 9 ? 8 : 10,
                                fontWeight: FontWeight.w600,
                                height: 1,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
    return TonalButtonTheme(
      glass: glass,
      shadows: shadows,
      child: Stack(
        key: _barKey,
        clipBehavior: Clip.none,
        children: [
          if (widget.leading != null)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              right:
                  appBarActionInset(true) +
                  buttons.length * buttonSize +
                  (model.menu.isNotEmpty ? buttonSize + barButtonGap : 0),
              child: FadeTransition(
                opacity: _titleOpacity,
                child: IgnorePointer(
                  ignoring: searching,
                  child: widget.leading,
                ),
              ),
            ),
          Positioned(
            right: appBarActionInset(true),
            top: (pageToolbarHeight - buttonSize) / 2,
            child: _UnderBarSearch(
              opacity: _groupOpacity,
              searching: searching,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (buttons.isNotEmpty)
                    KeyedSubtree(
                      key: _groupKey,
                      child: _SearchSwell(
                        motion: _motion,
                        width: buttons.length * buttonSize,
                        slotWidth: label != null && hasGroup ? buttonSize : 0,
                        droplet: !hasGroup ? _origin : null,
                        liftOf: (frame) => frame.glassLift + frame.groupSwell,
                        child: group,
                      ),
                    ),
                  if (model.menu.isNotEmpty) ...[
                    if (buttons.isNotEmpty) const SizedBox(width: barButtonGap),
                    ElasticPress(
                      key: _moreKey,
                      child: PopupAnchor(
                        targetBuilder: (open) => IconButton(
                          tooltip: model.moreLabel,
                          onPressed: open,
                          icon: BarItemGlyph(
                            child: GlyphIcon(_glyphs['more']!),
                          ),
                        ),
                        popupBuilder: (context) {
                          final route = ModalRoute.of(context);
                          if (route != null) widget.onPopup(route, _menuKey);
                          return PopupMenu(
                            key: _menuKey,
                            items: model.menu.map(_menuItem).toList(),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (label != null)
            Positioned.fill(
              child: _BarSearch(
                motion: _motion,
                opacity: _fieldOpacity,
                origin: _origin,
                fieldKey: _fieldKey,
                searching: searching,
                actions: const [],
                actionsWidth: 0,
                cancel: ElasticPress(
                  key: _cancelKey,
                  child: AppBarActionButton(
                    data: IconButtonData(
                      glyph: Glyphs.close,
                      tooltip: interfaceLabel(context, '关闭搜索'),
                      onPressed: closeSearch,
                    ),
                  ),
                ),
                glass: glass ? LiquidGlassStyle.toolbarButton(colors) : null,
                color: context.raisedSurfaceLevel.colorOf(colors),
                field: ButtonTheme(
                  data: ButtonTheme.of(context),
                  child: SearchField(
                    glyph: RefugeGlyphs.search,
                    controller: _text,
                    focusNode: _focus,
                    hintText: label,
                    onChanged: (value) => widget.onEvent('query', value),
                    onSubmitted: () {
                      SystemChannels.textInput.invokeMethod<void>(
                        'TextInput.hide',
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

  @override
  void dispose() {
    _motion.dispose();
    _origin.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }
}
