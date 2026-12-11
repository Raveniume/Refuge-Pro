part of 'secondary_account.dart';

Widget _settingsInset(Widget child, {double top = 8}) =>
    inset(child, horizontal: 24, top: top);

String _appearanceLabel(RefugePreferences prefs) =>
    prefs.values['followSystem'] == true
    ? '自动'
    : prefs.values['dark'] == true
    ? '深色'
    : '浅色';

class _LanguageSettingsPage extends StatelessWidget {
  const _LanguageSettingsPage();

  @override
  Widget build(BuildContext context) {
    final prefs = RefugePreferences.of(context);
    final english = prefs.values['english'] == true;
    return SecondaryPage(
      title: '界面语言',
      back: true,
      slivers: [
        _settingsInset(const SectionLabel('界面语言')),
        _settingsInset(
          DataGroup(
            children: [
              for (final entry in const [(false, '简体中文'), (true, 'English')])
                _PreferenceChoice(
                  label: entry.$2,
                  selected: english == entry.$1,
                  select: () => prefs.change('english', entry.$1),
                ),
            ],
          ),
        ),
        if (!english) ...[
          _settingsInset(const SectionLabel('译名'), top: 16),
          _settingsInset(
            DataGroup(
              children: [_AppearanceToggle('translation', '物品译名', prefs)],
            ),
          ),
        ],
      ],
    );
  }
}

class _AppearanceToggle extends StatelessWidget {
  const _AppearanceToggle(this.setting, this.label, this.prefs);
  final String setting, label;
  final RefugePreferences prefs;
  @override
  Widget build(BuildContext context) => DataRowItem(
    label,
    trailing: prism.Switch(
      value: prefs.values[setting] ?? false,
      semanticLabel: interfaceLabel(context, label),
      onChanged: (v) => prefs.change(setting, v),
    ),
  );
}

class _PreferenceChoice extends StatelessWidget {
  const _PreferenceChoice({
    required this.label,
    required this.selected,
    required this.select,
    this.preview,
  });
  final String label;
  final bool selected;
  final VoidCallback select;
  final Widget? preview;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: DataRowItem(
      label,
      leading: preview,
      trailing: selected
          ? Icon(
              CupertinoIcons.check_mark,
              size: 21,
              color: prism.Theme.of(context).colorScheme.primary,
            )
          : const SizedBox(width: 21),
      onTap: select,
    ),
  );
}

/// Compact preview of the hangar surface, item rows and navigation selection.
class _ThemePreview extends StatelessWidget {
  const _ThemePreview({
    required this.dark,
    this.split = false,
    this.pureBlack = false,
  });
  final bool dark, split, pureBlack;

  @override
  Widget build(BuildContext context) {
    final accent = prism.Theme.of(context).colorScheme.primary;
    Widget thumbnail(bool night) {
      final canvas = night
          ? (pureBlack ? const Color(0xff000000) : const Color(0xff141416))
          : const Color(0xffeceef3);
      final row = night ? const Color(0xff37373c) : const Color(0xffffffff);
      final ink = night ? const Color(0xffadadb2) : const Color(0xff88888d);
      Widget bar(double w, double h, Color color) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(h),
        ),
      );
      return ColoredBox(
        color: canvas,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bar(22, 3, ink),
              for (var i = 0; i < 2; i++)
                Container(
                  height: 6,
                  decoration: BoxDecoration(
                    color: row,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  bar(9, 3, accent),
                  for (var i = 0; i < 3; i++) bar(5, 3, ink),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return ExcludeSemantics(
      child: SizedBox(
        width: 54,
        height: 36,
        child: ClipRSuperellipse(
          borderRadius: BorderRadius.circular(7),
          child: Stack(
            fit: StackFit.expand,
            children: [
              thumbnail(dark),
              if (split)
                ClipRect(
                  clipper: const _DarkPreviewHalf(),
                  child: thumbnail(true),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DarkPreviewHalf extends CustomClipper<Rect> {
  const _DarkPreviewHalf();
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(size.width / 2, 0, size.width / 2, size.height);
  @override
  bool shouldReclip(_DarkPreviewHalf oldClipper) => false;
}

class ThemeSettingsPage extends StatelessWidget {
  const ThemeSettingsPage({super.key});

  Future<void> _edit(
    BuildContext context,
    RefugePreferences prefs,
    String? key,
  ) async {
    final persist = prefs.editColor;
    if (persist == null) return;
    await openPage<void>(
      context,
      _ColorEditor(
        initial: key,
        fallback:
            (prism.Theme.of(context).brightness == Brightness.dark
                ? prefs.accent.dark
                : prefs.accent.light) &
            0xffffff,
        persist: (value) => persist(key, value),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = RefugePreferences.of(context);
    final mode = _appearanceLabel(p);
    final pureBlack = p.values['pureBlack'] != false;
    final cs = prism.Theme.of(context).colorScheme;
    final presets = [
      ...RefugeAccent.values,
      ...p.customColors.map(RefugeAccent.parse).whereType<RefugeAccent>(),
    ];
    return SecondaryPage(
      title: '主题',
      back: true,
      slivers: [
        _settingsInset(const SectionLabel('主题模式')),
        _settingsInset(
          DataGroup(
            children: [
              for (final choice in const ['自动', '浅色', '深色'])
                _PreferenceChoice(
                  label: choice,
                  selected: mode == choice,
                  preview: _ThemePreview(
                    dark: choice == '深色',
                    split: choice == '自动',
                    pureBlack: pureBlack,
                  ),
                  select: () => choice == '自动'
                      ? p.change('followSystem', true)
                      : p.change('dark', choice == '深色'),
                ),
            ],
          ),
        ),
        _settingsInset(const SectionLabel('纯黑模式'), top: 16),
        _settingsInset(
          DataGroup(
            children: [
              for (final entry in const [(false, '标准'), (true, '纯黑')])
                _PreferenceChoice(
                  label: entry.$2,
                  selected: pureBlack == entry.$1,
                  preview: _ThemePreview(dark: true, pureBlack: entry.$1),
                  select: () => p.change('pureBlack', entry.$1),
                ),
            ],
          ),
        ),
        _settingsInset(const SectionLabel('主题色'), top: 16),
        _settingsInset(
          DataGroup(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final a in presets)
                        Semantics(
                          label: interfaceLabel(context, a.label),
                          button: true,
                          selected: p.accent.name == a.name,
                          child: CupertinoButton(
                            minimumSize: const Size.square(44),
                            padding: EdgeInsets.zero,
                            onPressed: () async {
                              try {
                                await p.setAccent?.call(a);
                              } catch (e) {
                                if (context.mounted)
                                  await notice(context, '无法保存颜色', errorText(e));
                              }
                            },
                            child: _ColorDot(
                              color: a.name.startsWith('#')
                                  ? Color(
                                      0xff000000 |
                                          int.parse(
                                            a.name.substring(1),
                                            radix: 16,
                                          ),
                                    )
                                  : Color(
                                      cs.brightness == Brightness.dark
                                          ? a.dark
                                          : a.light,
                                    ),
                              selected: p.accent.name == a.name,
                            ),
                          ),
                        ),
                      Semantics(
                        button: true,
                        label: interfaceLabel(context, '添加颜色'),
                        child: CupertinoButton(
                          minimumSize: const Size.square(44),
                          padding: EdgeInsets.zero,
                          onPressed: () => _edit(context, p, null),
                          child: Icon(
                            CupertinoIcons.plus_circle,
                            size: 32,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (p.customColors.contains(p.accent.name))
                DataRowItem(
                  '编辑颜色',
                  value: p.accent.name,
                  onTap: () => _edit(context, p, p.accent.name),
                ),
            ],
          ),
        ),
        _settingsInset(const SectionLabel('动效与材质'), top: 16),
        _settingsInset(
          DataGroup(
            children: [
              _AppearanceToggle('glass', '液态玻璃', p),
              if (p.values['glass'] == true)
                _AppearanceToggle('doubleGlass', '双层液态玻璃', p),
              _AppearanceToggle('motion', '弹性页面动画', p),
            ],
          ),
        ),
      ],
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({required this.color, required this.selected});
  final Color color;
  final bool selected;
  @override
  Widget build(BuildContext context) => Container(
    width: 44,
    height: 44,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(
        width: 2.5,
        color: selected ? color : const Color(0x00000000),
      ),
    ),
    padding: const EdgeInsets.all(3),
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(color: prism.Theme.of(context).colorScheme.outline),
      ),
      child: selected
          ? Icon(
              CupertinoIcons.check_mark,
              size: 18,
              color: color.computeLuminance() > .179
                  ? CupertinoColors.black
                  : CupertinoColors.white,
            )
          : null,
    ),
  );
}

class _ColorEditor extends StatefulWidget {
  const _ColorEditor({
    required this.initial,
    required this.fallback,
    required this.persist,
  });
  final Future<void> Function(String?) persist;
  final String? initial;
  final int fallback;
  @override
  State<_ColorEditor> createState() => _ColorEditorState();
}

class _ColorEditorState extends State<_ColorEditor> {
  late int rgb =
      int.tryParse(widget.initial?.substring(1) ?? '', radix: 16) ??
      widget.fallback;
  late final controller = TextEditingController(text: '#$hex');
  final focus = FocusNode();
  bool saving = false;
  String? failure;
  bool valid = true;
  String get hex => rgb.toRadixString(16).padLeft(6, '0').toUpperCase();
  @override
  void dispose() {
    focus.dispose();
    controller.dispose();
    super.dispose();
  }

  void slide(int shift, double value) {
    setState(() {
      rgb = (rgb & ~(255 << shift)) | (value.round() << shift);
      valid = true;
      controller.value = TextEditingValue(
        text: '#$hex',
        selection: const TextSelection.collapsed(offset: 7),
      );
    });
  }

  Future<void> persist(String? value) async {
    if (saving || (value != null && !valid)) return;
    setState(() {
      saving = true;
      failure = null;
    });
    try {
      await widget.persist(value);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted)
        setState(() {
          saving = false;
          failure = errorText(e);
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = prism.Theme.of(context).colorScheme;
    final ink = colors.onSurface;
    final useBlack = colors.primary.computeLuminance() > .179;
    final scaler = MediaQuery.textScalerOf(context);
    return SecondaryPage(
      title: '自定义颜色',
      back: true,
      slivers: [
        _settingsInset(
          DataGroup(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _ColorDot(
                          color: Color(0xff000000 | rgb),
                          selected: false,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: RefugeText(
                            '颜色代码',
                            style: TextStyle(
                              color: ink,
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ListenableBuilder(
                      listenable: focus,
                      builder: (c, _) => Semantics(
                        label: interfaceLabel(c, '颜色代码'),
                        child: CupertinoTextField(
                          controller: controller,
                          focusNode: focus,
                          enabled: !saving,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: focus.hasFocus
                                  ? colors.primary
                                  : colors.outline,
                            ),
                          ),
                          style: DefaultTextStyle.of(c).style.copyWith(
                            color: ink,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                          cursorColor: colors.primary,
                          textInputAction: TextInputAction.done,
                          keyboardType: TextInputType.visiblePassword,
                          autocorrect: false,
                          enableSuggestions: false,
                          textCapitalization: TextCapitalization.characters,
                          onChanged: (v) => setState(() {
                            final digits = v.trim().replaceFirst(
                              RegExp('^#'),
                              '',
                            );
                            valid = RegExp(
                              r'^[0-9a-fA-F]{6}$',
                            ).hasMatch(digits);
                            if (valid) rgb = int.parse(digits, radix: 16);
                            failure = null;
                          }),
                          onSubmitted: (_) {
                            if (valid) persist('#$hex');
                          },
                        ),
                      ),
                    ),
                    if (!valid || failure != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Semantics(
                          liveRegion: true,
                          child: RefugeText(
                            !valid ? '颜色代码需要六位十六进制数字' : failure!,
                            style: TextStyle(color: ink, fontSize: 14),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              for (final ch in const [
                (16, 'R', '红色'),
                (8, 'G', '绿色'),
                (0, 'B', '蓝色'),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: scaler.scale(16) * 1.6,
                        child: RefugeText(
                          ch.$2,
                          style: TextStyle(
                            color: ink,
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Semantics(
                          label: interfaceLabel(context, ch.$3),
                          child: prism.Slider(
                            liquid: true,
                            max: 255,
                            value: ((rgb >> ch.$1) & 255).toDouble(),
                            onChanged: (v) {
                              if (!saving) slide(ch.$1, v);
                            },
                          ),
                        ),
                      ),
                      SizedBox(
                        width: scaler.scale(15) * 2.85,
                        child: RefugeText(
                          ((rgb >> ch.$1) & 255).toString(),
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        _settingsInset(
          CupertinoButton(
            color: colors.primary,
            disabledColor: colors.surfaceContainerHigh,
            minimumSize: const Size.fromHeight(48),
            borderRadius: BorderRadius.circular(14),
            onPressed: valid && !saving ? () => persist('#$hex') : null,
            child: RefugeText(
              '保存',
              style: TextStyle(
                color: valid && !saving
                    ? (useBlack ? CupertinoColors.black : CupertinoColors.white)
                    : colors.onSurfaceVariant,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          top: 16,
        ),
        if (widget.initial != null)
          _settingsInset(
            CupertinoButton(
              onPressed: saving ? null : () => persist(null),
              child: RefugeText(
                '删除颜色',
                style: TextStyle(
                  color: CupertinoColors.destructiveRed.resolveFrom(context),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
