// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class RefugeCategoryStrip extends StatefulWidget {
  const RefugeCategoryStrip({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelect,
  });
  final List<String> items;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  State<RefugeCategoryStrip> createState() => _RefugeCategoryStripState();
}

class _RefugeCategoryStripState extends State<RefugeCategoryStrip> {
  bool touching = false;
  late final controller = PageController(
    initialPage: widget.items
        .indexOf(widget.selected)
        .clamp(0, widget.items.length),
    viewportFraction: .24,
    keepPage: false,
  );

  void select(BuildContext context, int page) {
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpToPage(page);
    } else {
      controller.animateToPage(
        page,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void didUpdateWidget(RefugeCategoryStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = widget.items.indexOf(widget.selected);
    if (selected < 0 ||
        !controller.hasClients ||
        controller.position.isScrollingNotifier.value)
      return;
    if (controller.page?.round() != selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            controller.hasClients &&
            widget.items.indexOf(widget.selected) == selected) {
          controller.jumpToPage(selected);
        }
      });
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final cs = prism.Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(14);
    final height = (scale + 28).clamp(42.0, double.infinity);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
      child: FractionallySizedBox(
        widthFactor: .9,
        child: LayoutBuilder(
          builder: (c, box) {
            final width = box.maxWidth, cell = width * .24;
            return Center(
              child: Listener(
                onPointerDown: (_) => setState(() => touching = true),
                onPointerUp: (_) => setState(() => touching = false),
                onPointerCancel: (_) => setState(() => touching = false),
                child: AnimatedContainer(
                  duration: Duration(
                    milliseconds: MediaQuery.disableAnimationsOf(c) ? 0 : 180,
                  ),
                  curve: Curves.easeOutCubic,
                  width: width * (touching ? 1 : .70),
                  height: height,
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(height),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: OverflowBox(
                    minWidth: width,
                    maxWidth: width,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox(
                          width: cell,
                          height: height - 8,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color:
                                  prism.Theme.of(c).brightness ==
                                      Brightness.dark
                                  ? const Color(0xff454753)
                                  : const Color(0xffdcdee2),
                              borderRadius: BorderRadius.circular(height),
                            ),
                            child: prism.LiquidGlassScope.of(c) && touching
                                ? prism.LiquidGlass(
                                    style: prism.LiquidGlassStyle.lens(cs),
                                    borderRadius: BorderRadius.circular(height),
                                    child: const SizedBox.expand(),
                                  )
                                : null,
                          ),
                        ),
                        PageView.builder(
                          controller: controller,
                          itemCount: widget.items.length,
                          onPageChanged: (i) {
                            if (widget.items[i] != widget.selected)
                              widget.onSelect(widget.items[i]);
                          },
                          itemBuilder: (c, i) {
                            final label = widget.items[i],
                                active = label == widget.selected;
                            return Semantics(
                              button: true,
                              selected: active,
                              child: CupertinoButton(
                                padding: EdgeInsets.zero,
                                minimumSize: Size.zero,
                                onPressed: () => select(c, i),
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 14,
                                    height: 20 / 14,
                                    fontWeight: FontWeight.w600,
                                    color: active
                                        ? cs.primary
                                        : cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
