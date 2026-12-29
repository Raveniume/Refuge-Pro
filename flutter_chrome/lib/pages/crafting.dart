part of 'secondary_pages.dart';

class _BatchPlan extends StatelessWidget {
  const _BatchPlan(this.data, this.count, this.onCount);
  final RecordMap data;
  final int count;
  final ValueChanged<int> onCount;

  Future<void> amount(BuildContext c) async {
    final qty = await refugeOptionsSheet<int>(
      c,
      (context) => _QuantityInput(count),
      height: .47,
    );
    if (qty != null && qty != count && c.mounted) onCount(qty);
  }

  String line(BuildContext c, RecordMap pick) =>
      '${pick["name"]}   ${pick["amount"]}   ${_label(c, "品质")} ${pick["quality"]}';

  @override
  Widget build(BuildContext context) {
    final c = context, cs = prism.Theme.of(c).colorScheme;
    final rows = records(data['shopping']);
    final volume = field(data, 'volume');
    final title = field(data, 'title');
    final copied = [
      '$title × $count',
      for (final item in rows) line(c, item),
      if (volume.isNotEmpty && volume != '0')
        '${_label(c, "材料体积")}  $volume SCU',
    ].join('\n');
    return DataGroup(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 7, 10, 7),
          child: Row(
            children: [
              Expanded(child: RefugeText('制造数量', style: _value(c))),
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: count == 1 ? null : () => onCount(count - 1),
                child: Icon(
                  CupertinoIcons.minus_circle,
                  semanticLabel: _label(c, '减少数量'),
                  size: 24,
                ),
              ),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                onPressed: () => amount(c),
                child: Text(
                  '$count',
                  style: _value(c, size: 19, color: cs.primary),
                ),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: count == 999 ? null : () => onCount(count + 1),
                child: Icon(
                  CupertinoIcons.plus_circle,
                  semanticLabel: _label(c, '增加数量'),
                  size: 24,
                ),
              ),
            ],
          ),
        ),
        for (final item in rows)
          DataRowItem(
            field(item, 'name'),
            caption: Text(
              '${_label(c, '品质')} ${item['quality']}',
              style: _small(c),
            ),
            trailing: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(c).width * .44,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      field(item, 'amount'),
                      style: _value(c, size: 15),
                    ),
                  ),
                  if (item['ore'] != null || item['cargo'] != null) ...[
                    const SizedBox(width: 6),
                    Icon(
                      CupertinoIcons.chevron_forward,
                      size: 14,
                      color: cs.primary,
                    ),
                  ],
                ],
              ),
            ),
            onTap: item['ore'] != null
                ? () => openPage(
                    c,
                    _OrePage({'id': item['ore'], 'name': item['name']}),
                  )
                : item['cargo'] != null
                ? () => openPage(
                    c,
                    _CargoPage({'id': item['cargo'], 'name': item['name']}),
                  )
                : null,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 5, 12, 5),
          child: Row(
            children: [
              if (volume != '0' && volume.isNotEmpty)
                Expanded(child: _Stat('材料体积', '$volume SCU', size: 15))
              else
                const Spacer(),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: copied));
                  if (c.mounted)
                    await notice(c, '已复制', _label(c, '材料清单已复制到剪贴板'));
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      CupertinoIcons.doc_on_doc,
                      size: 17,
                      color: cs.primary,
                    ),
                    const SizedBox(width: 5),
                    RefugeText(
                      '复制清单',
                      style: _value(c, size: 14, color: cs.primary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _QuantityInput extends StatefulWidget {
  const _QuantityInput(this.count);
  final int count;
  @override
  State<_QuantityInput> createState() => _QuantityInputState();
}

class _QuantityInputState extends State<_QuantityInput> {
  late final controller = TextEditingController(text: '${widget.count}')
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: '${widget.count}'.length,
    );
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void submit() {
    final n = int.tryParse(controller.text);
    if (n != null && n >= 1 && n <= 999) Navigator.pop(context, n);
  }

  @override
  Widget build(BuildContext context) => RefugeSheetPanel(
    title: '制造数量',
    body: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        CupertinoTextField(
          controller: controller,
          autofocus: true,
          placeholder: '1 – 999',
          keyboardType: TextInputType.number,
          onSubmitted: (_) => submit(),
          textInputAction: TextInputAction.done,
          style: _value(context, size: 20),
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(3),
          ],
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: prism.Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(13),
          ),
        ),
        const SizedBox(height: 15),
        ValueListenableBuilder(
          valueListenable: controller,
          builder: (c, v, _) => CupertinoButton.filled(
            onPressed: (int.tryParse(v.text) ?? 0) < 1 ? null : submit,
            child: const RefugeText('应用'),
          ),
        ),
      ],
    ),
  );
}
