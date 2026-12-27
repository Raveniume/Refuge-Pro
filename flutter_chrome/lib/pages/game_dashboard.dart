import 'dart:async';
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import '../app_api.dart';
import '../interface_language.dart';
import '../refuge_dialogs.dart';
import 'secondary_components.dart';

class GameDashboard extends StatefulWidget {
  const GameDashboard({super.key});
  @override
  State<GameDashboard> createState() => _DashboardState();
}

class _DashboardState extends State<GameDashboard> with WidgetsBindingObserver {
  final host = TextEditingController(), phrase = TextEditingController();
  Timer? timer;
  bool showSetup = true;
  Map<String, dynamic> frame = {};
  String state = 'off', feedback = '';
  int epoch = 0;
  bool reading = false, showPass = false, acting = false;
  List<String> controls = [];
  bool get active => state == 'live' || state == 'connecting';
  static const errors = {
    'auth': '口令不正确，请核对游戏中的口令',
    'timeout': '没收到游戏数据，请检查电脑地址和防火墙',
    'unreachable': '连接失败，请检查网络和游戏设置',
    'busy': '请求过于频繁，请稍后重试',
    'protocol': '游戏接口版本不匹配',
    'ended': '游戏已断开',
    'invalid': '请输入电脑的局域网 IPv4 地址和遥测口令',
  };
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    appCall<String>('game.saved')
        .then((v) {
          if (mounted && host.text.isEmpty && v.isNotEmpty) {
            host.text = v;
            setState(() => showSetup = false);
          }
        })
        .catchError((_) {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused && active) stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    epoch++;
    unawaited(appCall('game.stop'));
    host.dispose();
    phrase.dispose();
    super.dispose();
  }

  void stop([String reason = 'off']) {
    epoch++;
    timer?.cancel();
    unawaited(appCall('game.stop'));
    if (mounted)
      setState(() {
        state = reason;
        frame = {};
        controls = [];
        feedback = '';
        acting = false;
      });
  }

  Future<void> connect() async {
    if (active) return;
    FocusScope.of(context).unfocus();
    final id = ++epoch;
    setState(() => state = 'connecting');
    try {
      await appCall('game.connect', {
        'host': host.text.trim(),
        'phrase': phrase.text,
      });
      if (!mounted || epoch != id) return;
      timer = Timer.periodic(const Duration(milliseconds: 200), (_) async {
        if (reading || !mounted || epoch != id) return;
        reading = true;
        try {
          final value = await appMap('game.read');
          if (!mounted || epoch != id) return;
          final next = value['state'] as String;
          if (next != 'live' && next != 'connecting') {
            if (next == 'auth') phrase.clear();
            stop(next);
            return;
          }
          if (next != state || frame['sequence'] != value['sequence'])
            setState(() {
              frame = value;
              state = next;
            });
        } catch (_) {
          if (mounted && epoch == id) stop('unreachable');
        } finally {
          reading = false;
        }
      });
    } catch (_) {
      if (mounted && epoch == id) stop('invalid');
    }
  }

  Future<void> loadControls() async {
    final id = epoch;
    setState(() => acting = true);
    try {
      final list = (await appCall<List>('game.controls')).cast<String>();
      if (mounted && id == epoch) {
        controls = list;
        feedback = list.isEmpty ? '请在游戏中启用遥测操作' : '';
      }
    } catch (_) {
      if (mounted && id == epoch) feedback = '请在游戏中启用遥测操作';
    } finally {
      if (mounted && id == epoch) setState(() => acting = false);
    }
  }

  Future<void> trigger(String name) async {
    final id = epoch;
    if (acting ||
        !await refugeConfirm(context, '执行游戏操作', name, '执行') ||
        !mounted ||
        epoch != id)
      return;
    setState(() => acting = true);
    try {
      final code = await appCall<int>('game.trigger', {'name': name});
      if (mounted && epoch == id)
        feedback = code == 1
            ? '已执行'
            : code == 4
            ? '请求过于频繁，请稍后重试'
            : '游戏暂时无法执行此操作';
    } catch (_) {
      if (mounted && id == epoch) feedback = '操作失败，请重试';
    } finally {
      if (mounted && id == epoch) setState(() => acting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme;
    final live = state == 'live';
    String text(String k) => frame[k]?.toString() ?? '';
    Widget readingTile(String key, String label, String suffix) {
      final value = (frame[key] as num).toStringAsFixed(key == 'g' ? 1 : 0);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RefugeText(
              label,
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(
                TextSpan(
                  text: value,
                  style: TextStyle(
                    color: cs.onSurface,
                    fontSize: 21,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  children: [
                    TextSpan(
                      text: ' $suffix',
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final meters = {
      'shield': '护盾',
      'hull': '船体',
      'hydrogen': '氢燃料',
      'quantum': '量子燃料',
      'boost': '加力储备',
      'health': '生命',
      'oxygen': '氧气',
      'food': '饱食度',
      'water': '水分',
    };
    final numeric = {
      'speed': ('速度', 'm/s'),
      'altitude': ('高度', 'm'),
      'g': ('过载', 'G'),
      'eta': ('抵达时间', 's'),
      'bpm': ('心率', 'bpm'),
      'fps': ('客户端', 'FPS'),
      'server': ('服务器', 'FPS'),
      'ping': ('延迟', 'ms'),
    };
    final readings = numeric.entries.where((e) => frame[e.key] is num).toList();
    final cols = MediaQuery.textScalerOf(context).scale(14) > 20 ? 1 : 2;
    return SecondaryPage(
      title: '手机互联',
      back: true,
      slivers: [
        inset(
          DataGroup(
            children: [
              DataRowItem(
                live
                    ? (text('ship').isNotEmpty
                          ? text('ship')
                          : frame['actor'] == true
                          ? '角色状态'
                          : '等待进入游戏')
                    : (active ? '正在连接' : '游戏遥测'),
                subtitle: live && text('location').isNotEmpty
                    ? text('location')
                    : active
                    ? '${host.text.trim()}:2942'
                    : 'Star Citizen',
                leading: Icon(
                  CupertinoIcons.antenna_radiowaves_left_right,
                  color: live ? CupertinoColors.systemGreen : cs.primary,
                ),
                trailing: active && !live
                    ? const CupertinoActivityIndicator()
                    : null,
              ),
              if (!active) ...[
                _input(host, '电脑局域网地址', false),
                _input(phrase, '游戏遥测口令', true),
              ],
              Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: CupertinoButton(
                    color: active ? cs.surfaceContainerHigh : cs.primary,
                    borderRadius: BorderRadius.circular(15),
                    onPressed: active ? () => stop() : connect,
                    child: RefugeText(
                      active ? '断开连接' : '连接游戏',
                      style: TextStyle(
                        color: active
                            ? CupertinoColors.systemRed.resolveFrom(context)
                            : cs.onPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (errors[state] != null)
          inset(
            RefugeText(
              errors[state]!,
              style: const TextStyle(
                color: CupertinoColors.systemOrange,
                fontSize: 14,
              ),
            ),
          ),
        if (!active) ...[
          inset(
            DataGroup(
              children: [
                DataRowItem(
                  '首次连接',
                  trailing: Icon(
                    showSetup
                        ? CupertinoIcons.chevron_up
                        : CupertinoIcons.chevron_down,
                    size: 16,
                    color: cs.primary,
                  ),
                  onTap: () => setState(() => showSetup = !showSetup),
                ),
                if (showSetup) ...[
                  for (final (index, step) in const [
                    ('连接同一个局域网', '遥测数据不加密，请使用可信的局域网。'),
                    (
                      '打开游戏设置里的「通信」',
                      '开启 Game Telemetry，在 Local Services Access 中选择 External。',
                    ),
                    (
                      '输入电脑地址和游戏口令',
                      '在电脑上运行 ipconfig 查找 IPv4 地址。口令填游戏里的 Game Telemetry Passphrase。',
                    ),
                  ].indexed)
                    DataRowItem(
                      step.$1,
                      subtitle: step.$2,
                      leading: Container(
                        width: 26,
                        height: 26,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: cs.primary.withValues(alpha: .13),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            color: cs.primary,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
          inset(
            CupertinoButton(
              onPressed: () => appCall('app.openUrl', {
                'url':
                    'https://developers.robertsspaceindustries.com/sc/sdk/5.0.0/telemetry/',
              }),
              child: const RefugeText('查看官方连接说明'),
            ),
          ),
        ],
        if (live) ...[
          if (text('destination').isNotEmpty)
            inset(
              DataGroup(
                children: [DataRowItem('跃迁目标', value: text('destination'))],
              ),
            ),
          if (readings.isNotEmpty)
            inset(
              DataGroup(
                children: [
                  for (int i = 0; i < readings.length; i += cols)
                    Row(
                      children: [
                        for (int j = i; j < i + cols; j++)
                          Expanded(
                            child: j >= readings.length
                                ? const SizedBox.shrink()
                                : readingTile(
                                    readings[j].key,
                                    readings[j].value.$1,
                                    readings[j].value.$2,
                                  ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          if (meters.keys.any(frame.containsKey))
            inset(
              DataGroup(
                children: [
                  for (final e in meters.entries)
                    if (frame[e.key] is num)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 86,
                              child: RefugeText(
                                e.value,
                                style: const TextStyle(fontSize: 14),
                              ),
                            ),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: ColoredBox(
                                  color: cs.surfaceContainerHigh,
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: FractionallySizedBox(
                                      widthFactor: (frame[e.key] as num)
                                          .toDouble()
                                          .clamp(0, 1),
                                      child: ColoredBox(
                                        color: cs.primary,
                                        child: const SizedBox(height: 7),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 58,
                              child: Text(
                                '${((frame[e.key] as num) * 100).round()}%',
                                textAlign: TextAlign.end,
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          inset(
            DataGroup(
              children: [
                DataRowItem(
                  '游戏操作',
                  subtitle: feedback.isEmpty
                      ? '在游戏里开启 Game Telemetry Actions'
                      : feedback,
                  trailing: acting ? const CupertinoActivityIndicator() : null,
                  onTap: acting ? null : loadControls,
                ),
                for (final name in controls)
                  DataRowItem(name, onTap: acting ? null : () => trigger(name)),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _input(TextEditingController input, String hint, bool secret) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: CupertinoTextField(
          controller: input,
          placeholder: interfaceLabel(context, hint),
          prefix: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Icon(
              secret ? CupertinoIcons.lock : CupertinoIcons.desktopcomputer,
              size: 19,
              color: prism.Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          autocorrect: false,
          enableSuggestions: false,
          decoration: null,
          obscureText: secret && !showPass,
          maxLength: secret ? 128 : 15,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 5),
          keyboardType: secret
              ? TextInputType.visiblePassword
              : const TextInputType.numberWithOptions(decimal: true),
          textInputAction: secret ? TextInputAction.done : TextInputAction.next,
          onSubmitted: secret ? (_) => connect() : null,
          inputFormatters: secret
              ? null
              : [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          suffix: secret
              ? CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  onPressed: () => setState(() => showPass = !showPass),
                  child: Icon(
                    showPass ? CupertinoIcons.eye_slash : CupertinoIcons.eye,
                    size: 20,
                  ),
                )
              : null,
        ),
      );
}
