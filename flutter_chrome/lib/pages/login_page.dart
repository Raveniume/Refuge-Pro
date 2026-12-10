import '../interface_language.dart';
// ignore_for_file: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import '../app_api.dart';
import '../challenge_field.dart';
import '../header_model.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    required this.emailDraft,
    required this.onAuthenticated,
    this.onCancel,
  });
  final String emailDraft;
  final VoidCallback onAuthenticated;
  final VoidCallback? onCancel;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with WidgetsBindingObserver {
  late String _email = widget.emailDraft;
  final _password = TextEditingController();
  String _code = '', _captcha = '', _message = '';
  bool _verifying = false, _needsCaptcha = false, _busy = false;
  int _reset = 0, _generation = 0;
  Uint8List? _image;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    markFirstContentReady();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      final retainSubmission = widget.onCancel != null && _busy;
      if (!retainSubmission) _generation++;
      _password.clear();
      setState(() {
        _code = '';
        _captcha = '';
        if (!retainSubmission) _busy = false;
        _reset++;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _password.dispose();
    super.dispose();
  }

  Future<void> _loadCaptcha() async {
    final image = await appCall<Uint8List?>('app.captcha');
    if (mounted)
      setState(() {
        _needsCaptcha = true;
        _captcha = '';
        _image = image;
      });
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_verifying
        ? _code.trim().isEmpty
        : (_email.trim().isEmpty ||
              _password.text.isEmpty ||
              (_needsCaptcha && _captcha.trim().isEmpty))) {
      setState(
        () => _message = _verifying || _needsCaptcha ? '请输入验证码' : '请输入邮箱和密码',
      );
      return;
    }
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      final result = _verifying
          ? await appMap('app.verify', {'code': _code.trim()})
          : await appMap('app.login', {
              'email': _email.trim(),
              'password': _password.text,
              if (_needsCaptcha) 'captcha': _captcha.trim(),
            });
      if (!mounted || generation != _generation) return;
      if (result['step'] == 'AUTHENTICATED') {
        _password.clear();
        widget.onAuthenticated();
      } else if (result['step'] == 'NEED_CODE') {
        _password.clear();
        setState(() {
          _verifying = true;
          _needsCaptcha = false;
          _code = '';
        });
      } else if (result['step'] == 'NEED_CAPTCHA' ||
          result['retryCaptcha'] == true) {
        await _loadCaptcha();
      } else {
        setState(() => _message = result['message']?.toString() ?? '登录失败');
      }
    } on PlatformException catch (e) {
      if (mounted && generation == _generation)
        setState(() => _message = e.message ?? '连接失败，请重试');
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    Widget editor({
      required String key,
      required bool credentials,
      bool code = false,
    }) {
      return SizedBox(
        key: ValueKey(key),
        height: credentials ? 112 : 56,
        child: ChallengeField(
          key: ValueKey(key),
          dark: dark,
          credentialPassword: credentials ? _password : null,
          model: ChallengeModel.fromWire({
            'value': credentials
                ? _email
                : code
                ? _code
                : _captcha,
            'credentials': credentials,
            'oneTimeCode': code,
            'enabled': !_busy,
            'autofocus': !credentials,
            'label': code
                ? 'RSI 二步验证码'
                : credentials
                ? 'RSI 账户'
                : '图形验证码',
            'reset': _reset,
          }),
          onEvent: (event, value) {
            if (event == 'email') _email = value;
            if (event == 'input') {
              if (code) {
                _code = value;
              } else {
                _captcha = value;
              }
            }
            if (event == 'submit') _submit();
          },
        ),
      );
    }

    return PopScope(
      canPop: widget.onCancel == null || !_busy,
      child: CupertinoPageScaffold(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 60, 22, 32),
            children: [
              RefugeText(
                _verifying ? '双重认证' : '登录 RSI',
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 24),
              AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 450),
                switchInCurve: Curves.linear,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, t) => FadeTransition(
                  opacity: t.drive(CurveTween(curve: Curves.easeIn)),
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, .14),
                      end: Offset.zero,
                    ).animate(t.drive(CurveTween(curve: Curves.easeOutBack))),
                    child: child,
                  ),
                ),
                child: _verifying
                    ? editor(key: 'code', credentials: false, code: true)
                    : editor(key: 'credentials', credentials: true),
              ),
              if (_needsCaptcha && !_verifying) ...[
                const SizedBox(height: 12),
                CupertinoButton(
                  onPressed: _busy ? null : _loadCaptcha,
                  child: _image == null
                      ? const RefugeText('重新获取图形验证码')
                      : Image.memory(
                          _image!,
                          height: 52,
                          semanticLabel: interfaceLabel(context, '更换图形验证码'),
                        ),
                ),
                editor(key: 'captcha', credentials: false),
              ],
              if (_message.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: RefugeText(
                    _message,
                    style: const TextStyle(color: CupertinoColors.systemRed),
                  ),
                ),
              const SizedBox(height: 22),
              CupertinoButton.filled(
                onPressed: _busy ? null : _submit,
                disabledColor: CupertinoTheme.of(context).primaryColor.withValues(alpha: .72),
                child: _busy
                    ? const CupertinoActivityIndicator(color: CupertinoColors.white)
                    : RefugeText(_verifying ? '验证' : '登录'),
              ),
              if (widget.onCancel != null)
                CupertinoButton(
                  onPressed: _busy ? null : widget.onCancel,
                  child: const RefugeText('取消'),
                ),
              if (_verifying)
                CupertinoButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _verifying = false;
                          _code = '';
                          _message = '';
                        }),
                  child: const RefugeText('返回登录'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
