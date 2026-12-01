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
  final optical = prism.LiquidGlassScope.of(c);
  final label = Padding(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlyphIcon(icon, size: 15, color: cs.onSurfaceVariant),
        const SizedBox(width: 6),
        Text(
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
    child: optical
        ? prism.LiquidGlass(
            style: prism.LiquidGlassStyle.pill(cs),
            borderRadius: BorderRadius.circular(24),
            child: label,
          )
        : DecoratedBox(
            decoration: BoxDecoration(
              color: cs.surfaceContainer,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: label,
          ),
  );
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
    final style = lens
        ? prism.LiquidGlassStyle(
            tint: dark ? const Color(0x45b5b5ba) : const Color(0x526e7075),
            blur: 0,
            saturation: 1,
            bevel: pressed ? 10 : 6,
            refraction: pressed ? 14 : 6,
            rim: pressed ? .10 : .07,
            rimWidth: .8,
          )
        : prism.LiquidGlassStyle.navigation(colors);
    return prism.LiquidGlass(
      borderRadius: corners,
      style: style,
      steadyFrost: !lens,
      child: child,
    );
  }
}

class HangarSections extends StatefulWidget {
  const HangarSections({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final int value;
  final ValueChanged<int> onChanged;
  @override
  State<HangarSections> createState() => _SectionsState();
}

class _SectionsState extends State<HangarSections>
    with SingleTickerProviderStateMixin {
  static const labels = ['机库', '回购', '升级'];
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
  void didUpdateWidget(HangarSections old) {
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
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: LayoutBuilder(
            builder: (c, box) {
              final cell = box.maxWidth / labels.length;
              double at(double x) => (x / cell - .5).clamp(0.0, 2.0);
              void finish() {
                dragging = false;
                final index = position.value.round().clamp(0, 2);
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
                    (e.localPosition.dx / cell).floor().clamp(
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
                    children: [
                      AnimatedBuilder(
                        animation: position,
                        builder: (c, child) => Positioned(
                          top: 0,
                          bottom: 0,
                          left: cell * position.value.clamp(0.0, 2.0),
                          width: cell,
                          child: AnimatedScale(
                            scale: pressed && !MediaQuery.disableAnimationsOf(c)
                                ? 1.045
                                : 1,
                            duration: const Duration(milliseconds: 130),
                            curve: Curves.easeOutCubic,
                            child: child,
                          ),
                        ),
                        child: RefugeSegmentSurface.lens(
                          radius: height,
                          pressed: pressed,
                        ),
                      ),
                      Positioned.fill(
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
                                    child: Text(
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
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
