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
    final dark = prism.Theme.of(c).brightness == Brightness.dark;
    final glass = prism.LiquidGlassScope.of(c),
        height = (MediaQuery.textScalerOf(c).scale(14) + 28).clamp(
          42.0,
          double.infinity,
        );
    return Container(
      height: height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh.withValues(alpha: dark ? .67 : .63),
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(
          color: glass
              ? (dark ? const Color(0x42ffffff) : const Color(0xe8ffffff))
              : cs.outlineVariant,
          width: 1,
        ),
        boxShadow: glass
            ? [
                BoxShadow(
                  color: const Color(
                    0xff152332,
                  ).withValues(alpha: dark ? .13 : .055),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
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
                (e.localPosition.dx / cell).floor().clamp(0, labels.length - 1),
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
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: dark
                            ? const Color(0xff414144)
                            : const Color(0xffdcdee2),
                        borderRadius: BorderRadius.circular(height),
                      ),
                      child: glass
                          ? prism.LiquidGlass(
                              style: prism.LiquidGlassStyle(
                                tint: const Color(0x00000000),
                                blur: 0,
                                saturation: 1,
                                bevel: pressed ? 10 : 6,
                                refraction: pressed ? 14 : 3,
                                rim: pressed ? .08 : .04,
                                rimWidth: .8,
                              ),
                              borderRadius: BorderRadius.circular(height),
                              child: const SizedBox.expand(),
                            )
                          : null,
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
    );
  }
}
