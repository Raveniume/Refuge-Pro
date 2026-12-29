import 'interface_language.dart';
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/physics.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:prism_ui/icons/icons.dart' show Glyph, GlyphIcon;

Widget refugeCatalogTool(
  BuildContext c,
  String title,
  Glyph icon,
  VoidCallback tap,
) {
  final cs = prism.Theme.of(c).colorScheme;
  final label = Padding(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlyphIcon(icon, size: 15, color: cs.onSurfaceVariant),
        const SizedBox(width: 6),
        RefugeText(
          title,
          style: TextStyle(
            fontSize: 12,
            height: 17 / 12,
            fontWeight: FontWeight.w600,
            color: cs.onSurface,
          ),
        ),
      ],
    ),
  );
  return CupertinoButton(
    padding: EdgeInsets.zero,
    minimumSize: const Size(44, 44),
    onPressed: tap,
    child: prism.ElasticPress(
      enabled: !MediaQuery.disableAnimationsOf(c),
      maxGrowth: 4,
      child: RefugeControlCapsule(child: label),
    ),
  );
}

class RefugeControlCapsule extends StatelessWidget {
  const RefugeControlCapsule({
    super.key,
    required this.child,
    this.active = false,
  });
  final Widget child;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = prism.Theme.of(context).colorScheme;
    final shape = BorderRadius.circular(28);
    if (prism.LiquidGlassScope.of(context)) {
      return prism.LiquidGlass(
        style: active
            ? prism.LiquidGlassStyle.tinted(colors, colors.primary)
            : prism.LiquidGlassStyle.toolbarButton(colors),
        borderRadius: shape,
        child: child,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: active ? colors.primary : colors.surfaceContainerHigh,
        borderRadius: shape,
      ),
      child: child,
    );
  }
}

class RefugeSegmentSurface extends StatelessWidget {
  const RefugeSegmentSurface.track({
    super.key,
    required this.radius,
    required this.child,
  }) : lens = false,
       pressed = false;
  const RefugeSegmentSurface.lens({
    super.key,
    required this.radius,
    required this.pressed,
  }) : lens = true,
       child = const SizedBox.expand();

  final double radius;
  final bool lens;
  final bool pressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = prism.Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final corners = BorderRadius.circular(radius);
    if (!prism.LiquidGlassScope.of(context)) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: lens
              ? (dark ? const Color(0xff454547) : const Color(0xffdcdee2))
              : colors.surfaceContainerHigh,
          borderRadius: corners,
        ),
        child: child,
      );
    }
    if (!lens) {
      return prism.LiquidGlass(
        borderRadius: corners,
        style: prism.LiquidGlassStyle.navigation(colors),
        steadyFrost: true,
        child: child,
      );
    }
    // Kyant LiquidBottomTabs lifts a 56 dp lens to 78 dp while its neutral
    // fill gives way to the refracted backdrop. Keep the labels in that backdrop.
    final reduced = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: pressed ? 1.0 : 0.0),
        duration: reduced
            ? Duration.zero
            : Duration(milliseconds: pressed ? 160 : 290),
        curve: pressed ? Curves.easeOutCubic : Curves.easeOutBack,
        builder: (_, progress, _) {
          final lift = progress.clamp(0.0, 1.0);
          final tint = (dark ? CupertinoColors.white : CupertinoColors.black)
              .withValues(alpha: .13 * (1 - lift) + .03 * lift);
          return Transform.scale(
            scale: reduced ? 1 : 1 + (78 / 56 - 1) * lift,
            child: prism.LiquidGlass(
              borderRadius: corners,
              style: prism.LiquidGlassStyle.tabLens(lift, tint: tint),
              pressed: pressed,
              shadows: lift > 0
                  ? [
                      BoxShadow(
                        color: CupertinoColors.black.withValues(
                          alpha: .16 * lift,
                        ),
                        blurRadius: 4 * lift,
                      ),
                    ]
                  : const [],
              child: child,
            ),
          );
        },
      ),
    );
  }
}

class HangarSections extends RefugeSegments {
  const HangarSections({
    super.key,
    required super.value,
    required super.onChanged,
  }) : super(labels: const ['机库', '回购', '升级']);
}

class RefugeSegments extends StatefulWidget {
  const RefugeSegments({
    required this.labels,
    super.key,
    required this.value,
    required this.onChanged,
  });
  final List<String> labels;
  final int value;
  final ValueChanged<int> onChanged;
  @override
  State<RefugeSegments> createState() => _SectionsState();
}

class _SectionsState extends State<RefugeSegments>
    with SingleTickerProviderStateMixin {
  List<String> get labels => widget.labels;
  static final spring = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 400),
    bounce: .15,
  );
  late final position = AnimationController.unbounded(
    vsync: this,
    value: widget.value.toDouble(),
  );
  bool dragging = false;
  int? pointer;
  bool pressed = false;
  @override
  void didUpdateWidget(RefugeSegments old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && !dragging) settle(widget.value);
  }

  @override
  void dispose() {
    position.dispose();
    super.dispose();
  }

  void settle(int index) {
    if (MediaQuery.disableAnimationsOf(context)) {
      position.value = index.toDouble();
    } else {
      position.animateWith(
        SpringSimulation(spring, position.value, index.toDouble(), 0),
      );
    }
  }

  @override
  Widget build(BuildContext c) {
    final cs = prism.Theme.of(c).colorScheme;
    final height = (MediaQuery.textScalerOf(c).scale(14) + 28).clamp(
      42.0,
      double.infinity,
    );
    return SizedBox(
      height: height,
      child: RefugeSegmentSurface.track(
        radius: height / 2,
        child: LayoutBuilder(
          builder: (c, box) {
            final cell = (box.maxWidth - 10) / labels.length;
            double at(double x) => ((x - 5) / cell - .5).clamp(
              0.0,
              (labels.length - 1).toDouble(),
            );
            void finish() {
              dragging = false;
              final index = position.value.round().clamp(0, labels.length - 1);
              settle(index);
              widget.onChanged(index);
            }

            void release(PointerEvent event) {
              if (pointer == event.pointer) {
                pointer = null;
                setState(() => pressed = false);
              }
            }

            return Listener(
              onPointerDown: (e) {
                if (pointer != null) return;
                pointer = e.pointer;
                settle(
                  ((e.localPosition.dx - 5) / cell).floor().clamp(
                    0,
                    labels.length - 1,
                  ),
                );
                setState(() => pressed = true);
              },
              onPointerUp: release,
              onPointerCancel: (event) {
                release(event);
                settle(widget.value);
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapUp: (details) {
                  final index = at(details.localPosition.dx).round();
                  settle(index);
                  widget.onChanged(index);
                },
                onHorizontalDragStart: (d) {
                  dragging = true;
                  position.stop();
                  position.value = at(d.localPosition.dx);
                },
                onHorizontalDragUpdate: (d) =>
                    position.value = at(d.localPosition.dx),
                onHorizontalDragEnd: (_) => finish(),
                onHorizontalDragCancel: () {
                  dragging = false;
                  settle(widget.value);
                },
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (!prism.LiquidGlassScope.of(c)) indicator(cell, height),
                    Positioned.fill(
                      left: 5,
                      right: 5,
                      child: Row(
                        children: [
                          for (final (i, label) in labels.indexed)
                            Expanded(
                              child: Semantics(
                                selected: widget.value == i,
                                button: true,
                                child: CupertinoButton(
                                  padding: EdgeInsets.zero,
                                  minimumSize: Size.zero,
                                  onPressed: () => widget.onChanged(i),
                                  child: RefugeText(
                                    label,
                                    style: TextStyle(
                                      fontSize: 14,
                                      height: 20 / 14,
                                      fontWeight: FontWeight.w600,
                                      color: widget.value == i
                                          ? cs.primary
                                          : cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (prism.LiquidGlassScope.of(c)) indicator(cell, height),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget indicator(double cell, double height) => AnimatedBuilder(
    animation: position,
    builder: (_, child) => Positioned(
      top: 5,
      bottom: 5,
      left:
          5 + cell * position.value.clamp(0.0, (labels.length - 1).toDouble()),
      width: cell,
      child: IgnorePointer(child: child),
    ),
    child: RefugeSegmentSurface.lens(radius: height, pressed: pressed),
  );
}

/// A filter should be removable where its effect is visible. Only applied
/// values occupy space. Nested facets may share the same translated label.
class RefugeActiveFilters extends StatelessWidget {
  const RefugeActiveFilters({
    required this.values,
    required this.onRemove,
    super.key,
  });
  final Map<String, String> values;
  final ValueChanged<String?> onRemove;

  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final limit = MediaQuery.sizeOf(context).width * .66;
    return Wrap(
      spacing: 8,
      runSpacing: 0,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final pair in values.entries)
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            onPressed: () => onRemove(pair.key),
            child: RefugeControlCapsule(
              child: Container(
                constraints: BoxConstraints(maxWidth: limit),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: RefugeText(
                        pair.value,
                        style: TextStyle(
                          color: cs.primary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      CupertinoIcons.xmark_circle_fill,
                      size: 16,
                      color: cs.primary,
                      semanticLabel: interfaceLabel(context, '移除筛选'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (values.length > 1)
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: const Size(44, 44),
            onPressed: () => onRemove(null),
            child: const RefugeText('清除筛选', style: TextStyle(fontSize: 14)),
          ),
      ],
    );
  }
}
