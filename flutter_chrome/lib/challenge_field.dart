import 'interface_language.dart';
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:prism_ui/icons/icons.dart' show GlyphIcon, Glyphs;
import 'header_model.dart';

class ChallengeField extends StatefulWidget {
  const ChallengeField({
    super.key,
    required this.model,
    required this.dark,
    required this.onEvent,
    this.credentialPassword,
  });
  final ChallengeModel model;
  final bool dark;
  final void Function(String action, String value) onEvent;
  final TextEditingController? credentialPassword;
  @override
  State<ChallengeField> createState() => ChallengeFieldState();
}

class ChallengeFieldState extends State<ChallengeField> {
  late final _first = TextEditingController(text: widget.model.value);
  final _localPassword = TextEditingController();
  TextEditingController get _password =>
      widget.credentialPassword ?? _localPassword;
  var _firstFocus = FocusNode(), _passwordFocus = FocusNode();
  final _selectionMenu = GlobalKey();
  bool _suspended = false, _showPassword = false, _reportedFocus = false;
  FocusNode? _retryFocus;
  int _editorVersion = 0;
  bool get focused => _firstFocus.hasFocus || _passwordFocus.hasFocus;
  bool get selecting => _selectionMenu.currentContext != null;

  @override
  void initState() {
    super.initState();
    _firstFocus.addListener(_focusChanged);
    _passwordFocus.addListener(_focusChanged);
    if (widget.model.autofocus) _request(_firstFocus);
  }

  void _focusChanged() {
    if (focused) _suspended = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _reportedFocus != focused) {
        _reportedFocus = focused;
        widget.onEvent('focus', focused.toString());
      }
    });
  }

  void _request(FocusNode node) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            widget.model.enabled &&
            !_suspended &&
            (node == _firstFocus || node == _passwordFocus))
          node.requestFocus();
      });

  void _setFirst(String value) {
    _first.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void _replaceEditor() {
    _editorVersion++;
    _showPassword = false;
    _retryFocus = null;
    final previous = [_firstFocus, _passwordFocus];
    for (final node in previous) {
      node.removeListener(_focusChanged);
      node.unfocus();
    }
    _firstFocus = FocusNode()..addListener(_focusChanged);
    _passwordFocus = FocusNode()..addListener(_focusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final node in previous) {
        node.dispose();
      }
    });
    _focusChanged();
  }

  @override
  void didUpdateWidget(ChallengeField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.model, next = widget.model;
    if (next.reset != old.reset ||
        next.credentials != old.credentials ||
        next.oneTimeCode != old.oneTimeCode) {
      _replaceEditor();
      _password.clear();
      _setFirst(next.value);
      if (!_suspended && next.autofocus) _request(_firstFocus);
    } else if (!_firstFocus.hasFocus &&
        !_suspended &&
        next.value != old.value &&
        next.value != _first.text) {
      _setFirst(next.value);
    }
    if (old.enabled && !next.enabled) {
      _retryFocus = _passwordFocus.hasFocus
          ? _passwordFocus
          : (_firstFocus.hasFocus ? _firstFocus : null);
    } else if (!old.enabled && next.enabled && _retryFocus != null) {
      _request(_retryFocus!);
      _retryFocus = null;
    }
  }

  bool unfocus() {
    if (selecting) {
      ContextMenuController.removeAny();
      return true;
    }
    if (!focused) return false;
    FocusManager.instance.primaryFocus?.unfocus();
    return true;
  }

  void background() {
    _suspended = true;
    if (selecting) ContextMenuController.removeAny();
    if (widget.model.credentials) {
      if (_password.text.isNotEmpty) widget.onEvent('password', '');
      _password.clear();
    } else {
      _setFirst('');
    }
    setState(_replaceEditor);
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final dark = widget.dark;
    final foreground = dark ? const Color(0xfff5f5f7) : const Color(0xff1c1c1e);
    final muted = dark ? const Color(0xffa7a7ae) : const Color(0xff62626a);
    final fill = dark ? const Color(0xff27272a) : const Color(0xfffafbfd);
    final accent = CupertinoTheme.of(context).primaryColor;
    final style = TextStyle(fontSize: 17, height: 1.15, color: foreground);
    final brightness = dark ? Brightness.dark : Brightness.light;

    Widget row({
      required String leading,
      required String label,
      required String placeholder,
      required TextEditingController controller,
      required FocusNode focus,
      required String event,
      required TextInputType keyboard,
      required List<String> hints,
      bool secret = false,
      bool next = false,
    }) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: model.enabled ? () => focus.requestFocus() : null,
            child: SizedBox(
              width: (MediaQuery.textScalerOf(context).scale(17) * 3 + 18)
                  .clamp(70.0, 118.0)
                  .toDouble(),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 14),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ExcludeSemantics(
                    child: RefugeText(
                      leading,
                      maxLines: 1,
                      style: style.copyWith(fontWeight: FontWeight.w500),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: controller,
                  builder: (_, value, _) => value.text.isNotEmpty
                      ? const SizedBox.shrink()
                      : ExcludeSemantics(
                          child: IgnorePointer(
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(
                                start: 4,
                                end: 4,
                              ),
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: RefugeText(
                                  placeholder,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: style.copyWith(color: muted),
                                ),
                              ),
                            ),
                          ),
                        ),
                ),
                Semantics(
                  label: interfaceLabel(context, label),
                  hint: interfaceLabel(context, placeholder),
                  child: CupertinoTextField(
                    key: ValueKey('$event-$_editorVersion'),
                    controller: controller,
                    focusNode: focus,
                    readOnly: !model.enabled,
                    autocorrect: false,
                    enableSuggestions: false,
                    smartDashesType: SmartDashesType.disabled,
                    smartQuotesType: SmartQuotesType.disabled,
                    enableIMEPersonalizedLearning: false,
                    textCapitalization: TextCapitalization.none,
                    contextMenuBuilder: (_, editor) => KeyedSubtree(
                      key: _selectionMenu,
                      child: CupertinoAdaptiveTextSelectionToolbar.editableText(
                        editableTextState: editor,
                      ),
                    ),
                    textDirection: TextDirection.ltr,
                    textAlignVertical: TextAlignVertical.center,
                    style: style,
                    cursorColor: accent,
                    keyboardAppearance: brightness,
                    padding: EdgeInsetsDirectional.only(
                      start: 4,
                      end: secret ? 0 : 14,
                    ),
                    decoration: null,
                    keyboardType: keyboard,
                    textInputAction: next
                        ? TextInputAction.next
                        : TextInputAction.done,
                    autofillHints: hints,
                    obscureText: secret && !_showPassword,
                    onChanged: (value) => widget.onEvent(event, value),
                    onEditingComplete: () {},
                    onSubmitted: (value) {
                      if (!model.enabled) return;
                      if (next) {
                        _passwordFocus.requestFocus();
                      } else {
                        widget.onEvent('submit', value);
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          if (secret)
            Semantics(
              label: interfaceLabel(context, _showPassword ? '隐藏密码' : '显示密码'),
              button: true,
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: !model.enabled
                    ? null
                    : () => setState(() => _showPassword = !_showPassword),
                child: GlyphIcon(
                  _showPassword ? Glyphs.eyeOff : Glyphs.eye,
                  size: 21,
                  color: muted,
                ),
              ),
            ),
        ],
      );
    }

    return CupertinoTheme(
      data: CupertinoThemeData(brightness: brightness, primaryColor: accent),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(14),
        ),
        child: AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            children: [
              if (model.credentials) ...[
                Expanded(
                  child: row(
                    leading: '邮箱',
                    label: '邮箱',
                    placeholder: 'RSI 账户邮箱',
                    controller: _first,
                    focus: _firstFocus,
                    event: 'email',
                    keyboard: TextInputType.emailAddress,
                    hints: const [AutofillHints.username, AutofillHints.email],
                    next: true,
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 14),
                  child: SizedBox(
                    width: double.infinity,
                    height: 1 / MediaQuery.devicePixelRatioOf(context),
                    child: ColoredBox(
                      color: dark
                          ? const Color(0xff434348)
                          : const Color(0xffd9d9df),
                    ),
                  ),
                ),
                Expanded(
                  child: row(
                    leading: '密码',
                    label: '密码',
                    placeholder: '账户密码',
                    controller: _password,
                    focus: _passwordFocus,
                    event: 'password',
                    keyboard: TextInputType.visiblePassword,
                    hints: const [AutofillHints.password],
                    secret: true,
                  ),
                ),
              ] else
                Expanded(
                  child: row(
                    leading: '验证码',
                    label: model.label,
                    placeholder: model.placeholder,
                    controller: _first,
                    focus: _firstFocus,
                    event: 'input',
                    keyboard: TextInputType.text,
                    hints: model.oneTimeCode
                        ? const [AutofillHints.oneTimeCode]
                        : const [],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    for (final node in [_firstFocus, _passwordFocus]) {
      node.removeListener(_focusChanged);
      node.dispose();
    }
    _localPassword.dispose();
    _first.dispose();
    super.dispose();
  }
}
