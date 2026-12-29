part of 'secondary_pages.dart';

List<RecordMap> _catalogFacts(
  BuildContext context,
  RecordMap data,
  RecordMap? weapon,
) {
  final rest = _remainingFacts(data);
  if (weapon == null) return rest;
  final english = Localizations.maybeLocaleOf(context)?.languageCode == 'en';
  final profile = records(weapon['modes']).isNotEmpty;
  return [
    for (final g in rest)
      // Per-ammunition Wiki falloff describes the default projectile. A
      // selected beam or alternate fire mode uses its own chart and range.
      if (!profile || field(g, 'title') != '游戏伤害衰减')
        {
          ...g,
          'rows': records(g['rows'])
              .where((r) {
                final label = field(r, 'label');
                if (const {
                  '厂商',
                  'Manufacturer',
                  '游戏内最低价',
                  '游戏内价格',
                }.contains(label))
                  return false;
                if (field(weapon, 'kind').isNotEmpty &&
                    const {
                      '类型',
                      '武器类型',
                      '子类别',
                      '子类型',
                      'Item Type',
                    }.contains(label))
                  return false;
                if (records(weapon['ports']).isNotEmpty &&
                    const {'附件', '可搭载附件'}.contains(label))
                  return false;
                if (profile &&
                    const {
                      '射速',
                      '单发伤害',
                      'DPS',
                      '爆发 DPS',
                      '射程',
                      '弹匣容量',
                      '有效射程',
                      '武器类别',
                      '射击模式',
                      '每发弹丸',
                      '持续 DPS',
                      '每发伤害',
                      '单次总伤害',
                      '开火模式',
                      'Battery Size',
                      'Battery Capacity',
                      'Magazine Capacity',
                      'Magazine Size',
                      'Fire Mode',
                      'Firing Mode',
                      'Rate of Fire',
                      'Effective Range',
                      '电池容量',
                      '电池尺寸',
                      '有效范围',
                      '弹夹容量',
                    }.contains(label))
                  return false;
                if (label == '分类' || label == '类别') return false;
                return true;
              })
              .map((row) {
                if (english || field(row, 'label') != '稀有度') return row;
                return <String, dynamic>{
                  ...row,
                  'value': switch (field(row, 'value')) {
                    'Common' => '普通',
                    'Uncommon' => '少见',
                    'Rare' => '稀有',
                    'Epic' => '史诗',
                    'Legendary' => '传奇',
                    final v => v,
                  },
                };
              })
              .toList(),
        },
  ];
}

String _gunKind(String value) => switch (value) {
  'Assault Rifle' => '突击步枪',
  'Sniper Rifle' => '狙击步枪',
  'Rifle' => '步枪',
  'Shotgun' => '霰弹枪',
  'Pistol' => '手枪',
  'SMG' => '冲锋枪',
  'LMG' || 'Light Machine Gun' => '轻机枪',
  'HMG' => '重机枪',
  'Medical Device' => '医疗设备',
  'Grenade Launcher' => '榴弹发射器',
  'Missile Launcher' => '导弹发射器',
  'Crossbow' => '弩',
  'Railgun' => '电磁炮',
  'Launcher' => '发射器',
  'Toy Pistol' => '玩具手枪',
  'Frag Pistol' => '破片手枪',
  _ => value,
};

class _CatalogHero extends StatelessWidget {
  const _CatalogHero({
    required this.title,
    required this.original,
    required this.image,
    required this.facts,
    this.weapon,
  });
  final String title, original, image;
  final RecordMap facts;
  final RecordMap? weapon;
  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final gun = weapon;
    final vehicle = gun == null;
    if (vehicle && MediaQuery.sizeOf(context).width >= 540) {
      return _RecordIdentity(
        title: title,
        original: original,
        image: image,
        vehicle: true,
        rating: '',
      );
    }
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final surface = cs.surfaceContainer;
    final category = gun == null
        ? ''
        : interfaceLabel(context, _gunKind(field(gun, 'kind')));
    final specs = {
      for (final g in records(facts['sections']))
        for (final r in records(g['rows']))
          field(r, 'label'): field(r, 'value'),
    };
    final classification = switch (specs['武器类别'] ?? specs['分类']) {
      'Ballistic' => '实弹',
      'Energy' => '能量',
      'Energy (Electron)' || 'Electron' => '电子',
      'Energy (Laser)' || 'Laser' => '激光',
      'Energy (Plasma)' || 'Plasma' => '等离子',
      'Rocket' => '火箭弹',
      'Foam Dart' => '泡沫弹',
      'Gadget' => '工具',
      final String s => s,
      _ => '',
    };
    final showKind = category.isNotEmpty && !title.contains(category);
    final caption = Padding(
      padding: EdgeInsets.fromLTRB(16, vehicle ? 4 : 3, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: cs.onSurface,
                    fontSize: vehicle ? 23 : 21,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
              ),
              if (!vehicle && (showKind || classification.isNotEmpty)) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 108),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 3,
                    children: [
                      if (showKind)
                        Text(
                          category,
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            color: cs.onSurfaceVariant,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      if (classification.isNotEmpty)
                        EquipmentMark(interfaceLabel(context, classification)),
                    ],
                  ),
                ),
              ],
            ],
          ),
          if (original.isNotEmpty && original != title) ...[
            const SizedBox(height: 3),
            Text(
              original,
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
            ),
          ],
        ],
      ),
    );
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(21),
      child: ColoredBox(
        color: surface,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (gun != null)
              _ArmamentArt(gun: gun, dark: dark)
            else if (image.isNotEmpty)
              GestureDetector(
                onTap: () => _viewPhoto(context, {
                  'url': image,
                  'preview': image,
                  'title': title,
                }),
                child: LayoutBuilder(
                  builder: (context, b) {
                    final height = b.maxWidth * 9 / 16;
                    return SizedBox(
                      height: height,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          networkPhoto(
                            image,
                            width: b.maxWidth,
                            height: height,
                            fit: BoxFit.cover,
                            cacheWidth:
                                (b.maxWidth *
                                        MediaQuery.devicePixelRatioOf(context))
                                    .round(),
                            placeholder: const Center(
                              child: CupertinoActivityIndicator(),
                            ),
                            errorBuilder: (_, _, _) => Icon(
                              CupertinoIcons.airplane,
                              color: cs.onSurfaceVariant,
                              size: 48,
                            ),
                          ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0, .56, .74, .87, .95, 1],
                                colors: [
                                  surface.withValues(alpha: .03),
                                  surface.withValues(alpha: 0),
                                  surface.withValues(alpha: .16),
                                  surface.withValues(alpha: .55),
                                  surface.withValues(alpha: .9),
                                  surface,
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            caption,
          ],
        ),
      ),
    );
  }
}

class _ArmamentArt extends StatelessWidget {
  const _ArmamentArt({required this.gun, required this.dark});
  final RecordMap gun;
  final bool dark;
  @override
  Widget build(BuildContext context) {
    final colors = prism.Theme.of(context).colorScheme;
    final sizes = (gun['cm'] as List).cast<num>();
    final ports = records(gun['ports']);
    final maker = field(gun, 'brand');
    final logo = gun['logo'];
    String cm(num value) =>
        '${value.toStringAsFixed(value == value.round() ? 0 : 1)} cm';
    final details = [
      for (final entry in ports)
        '${interfaceLabel(context, _slotName(field(entry, "slot")))} S${entry["size"]}',
      for (final (i, s) in ['长', '高', '宽'].indexed)
        '${interfaceLabel(context, s)} ${cm(sizes[i])}',
    ];
    return Semantics(
      label: [field(gun, 'maker'), ...details].join(', '),
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, b) {
            final w = b.maxWidth;
            final ratio = (gun['ratio'] as num).toDouble();
            final areaH = math.min(
              154.0,
              math.max(w * .30, math.min(w * .45, (w - 62) / ratio)),
            );
            final boxH = areaH + 100;
            final gunW = math.min(w - 62, areaH * ratio);
            final left = (w - 24 - gunW) * .5;
            final hull = Rect.fromLTWH(
              left,
              45 + (areaH - gunW / ratio) / 2,
              gunW,
              gunW / ratio,
            );
            final tone = dark
                ? const Color(0xff485b70)
                : const Color(0xffc2d2e0);
            final labels = {
              for (final entry in ports) field(entry, 'slot'): entry,
            };
            return SizedBox(
              height: boxH,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          radius: .79,
                          colors: [tone, colors.surfaceContainer],
                          center: const Alignment(0, -.06),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _DraftGrid(
                        colors.onSurface.withValues(alpha: dark ? .064 : .075),
                      ),
                    ),
                  ),
                  // Blend the grid and the studio backdrop into the title card.
                  // Dimension rules, labels and the weapon stay above this layer.
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            colors.surfaceContainer.withValues(alpha: 0),
                            colors.surfaceContainer,
                          ],
                          stops: const [.62, 1],
                        ),
                      ),
                    ),
                  ),
                  if (maker != 'UNKN')
                    Positioned(
                      top: 5,
                      right: 14,
                      child: SizedBox(
                        width: 57,
                        height: 38,
                        child: logo is Uint8List
                            ? Image.memory(
                                logo,
                                fit: BoxFit.contain,
                                // Keep the interior marks of full-colour badges.
                                color:
                                    const {
                                      'APAR',
                                      'BEHR',
                                      'KLWE',
                                    }.contains(maker)
                                    ? colors.onSurface.withValues(alpha: .78)
                                    : null,
                                filterQuality: FilterQuality.high,
                              )
                            : Center(
                                child: Text(
                                  maker,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontStyle: FontStyle.italic,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                      ),
                    ),
                  Positioned.fromRect(
                    rect: hull,
                    child: Image.memory(
                      gun['image'] as Uint8List,
                      fit: BoxFit.fill,
                      filterQuality: FilterQuality.high,
                      gaplessPlayback: true,
                    ),
                  ),
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _MountLines(
                        hull,
                        labels,
                        colors.primary,
                        colors.onSurfaceVariant,
                        [
                          cm(sizes[0]),
                          cm(sizes[1]),
                          '${interfaceLabel(context, "宽")} ${cm(sizes[2])}',
                        ],
                        {
                          for (final k in labels.keys)
                            k: interfaceLabel(context, _slotName(k)),
                        },
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

String _slotName(String slot) => switch (slot) {
  'optics_attach' => '瞄具',
  'barrel_attach' => '枪口',
  _ => '下挂',
};

class _DraftGrid extends CustomPainter {
  const _DraftGrid(this.color);
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    final pen = Paint()
      ..strokeWidth = .55
      ..shader = ui.Gradient.radial(
        s.center(Offset.zero),
        s.longestSide * .56,
        [color, color.withValues(alpha: 0)],
      );
    for (double x = s.width / 2 % 19; x < s.width; x += 19) {
      c.drawLine(Offset(x, 0), Offset(x, s.height), pen);
    }
    for (double y = 0; y < s.height; y += 19) {
      c.drawLine(Offset(0, y), Offset(s.width, y), pen);
    }
  }

  @override
  bool shouldRepaint(_DraftGrid old) => old.color != color;
}

class _MountLines extends CustomPainter {
  const _MountLines(
    this.box,
    this.slots,
    this.accent,
    this.ink,
    this.sizes,
    this.names,
  );
  final Rect box;
  final Map<String, RecordMap> slots;
  final Map<String, String> names;
  final List<String> sizes;
  final Color accent, ink;
  TextPainter text(
    String s,
    Color color, {
    double font = 11.5,
    bool emphasized = false,
  }) => TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(
        fontSize: font,
        color: color,
        fontFamily: 'PingFang SC',
        fontFeatures: const [FontFeature.tabularFigures()],
        fontWeight: emphasized ? FontWeight.w600 : FontWeight.w500,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  @override
  void paint(Canvas c, Size s) {
    final rule = Paint()
      ..color = ink.withValues(alpha: .52)
      ..strokeWidth = .85;
    final hair = Paint()
      ..color = accent.withValues(alpha: .68)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeJoin = StrokeJoin.round;
    for (final entry in slots.entries) {
      final slot = entry.key, row = entry.value;
      final below = slot == 'underbarrel_attach';
      final label = text(names[slot]!, ink, font: 11.5, emphasized: true);
      final size = text(
        'S${row["size"]}',
        accent,
        font: 11.5,
        emphasized: true,
      );
      final pillWidth = size.width + 10;
      final total = label.width + 5 + pillWidth;
      final targetX = slot == 'optics_attach'
          ? s.width * .49
          : below
          ? s.width * .22
          : s.width * .145;
      final targetY = below ? s.height - 40 : 21.0;
      final tx = targetX
          .clamp(6 + total / 2, s.width - 6 - total / 2)
          .toDouble();
      final left = tx - total / 2;
      label.paint(c, Offset(left, targetY - label.height / 2));
      final badge = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(tx + total / 2 - pillWidth / 2, targetY),
          width: pillWidth,
          height: size.height + 4,
        ),
        const Radius.circular(5),
      );
      c.drawRRect(badge, Paint()..color = accent.withValues(alpha: .14));
      size.paint(c, Offset(left + label.width + 10, targetY - size.height / 2));
      if (row['x'] is! num || row['y'] is! num) continue;
      final hit = Offset(
        box.left + box.width * (row['x'] as num),
        box.top + box.height * (row['y'] as num),
      );
      final y = targetY + (below ? -1 : 1) * (label.height / 2 + 3);
      final elbow = Offset(tx, y + (below ? -4 : 4));
      c.drawPath(
        Path()
          ..moveTo(tx, y)
          ..lineTo(elbow.dx, elbow.dy)
          ..lineTo(hit.dx, elbow.dy + (hit.dy - elbow.dy) * .48)
          ..lineTo(hit.dx, hit.dy),
        hair,
      );
      c.drawCircle(hit, 3.9, Paint()..color = const Color(0x990a1724));
      c.drawCircle(hit, 2.5, Paint()..color = accent);
    }
    final x = math.min(s.width - 22, box.right + 14), y = s.height - 17;
    final len = text(sizes[0], ink, emphasized: true);
    final a = box.left + .015 * box.width,
        z = box.right - .015 * box.width,
        mid = (a + z) * .5;
    c.drawLine(Offset(a, y), Offset(mid - len.width / 2 - 6, y), rule);
    c.drawLine(Offset(mid + len.width / 2 + 6, y), Offset(z, y), rule);
    for (final t in [a, z]) {
      c.drawLine(Offset(t, y - 3.5), Offset(t, y + 3.5), rule);
    }
    len.paint(c, Offset(mid - len.width / 2, y - len.height / 2));
    final height = text(sizes[1], ink, emphasized: true);
    final hi = box.top + .015 * box.height, lo = box.bottom - .015 * box.height;
    c.save();
    c.translate(x, box.center.dy);
    c.rotate(-math.pi * .5);
    height.paint(c, Offset(-height.width * .5, -height.height * .5));
    c.restore();
    if (lo - hi > height.width + 12) {
      c.drawLine(
        Offset(x, hi),
        Offset(x, box.center.dy - height.width / 2 - 4),
        rule,
      );
      c.drawLine(
        Offset(x, box.center.dy + height.width / 2 + 4),
        Offset(x, lo),
        rule,
      );
      for (final t in [hi, lo]) {
        c.drawLine(Offset(x - 3, t), Offset(x + 3, t), rule);
      }
    }
    final width = text(sizes[2], ink, font: 10.5);
    width.paint(
      c,
      Offset(s.width - width.width - 16, s.height - 40 - width.height / 2),
    );
  }

  @override
  bool shouldRepaint(_MountLines old) =>
      old.box != box ||
      old.slots != slots ||
      old.ink != ink ||
      old.accent != accent;
}
