import '../catalog_query.dart';
import '../session_notice.dart';
import '../interface_language.dart';
import 'dart:async';

// The Android module uses the Cupertino widgets shipped by the pinned SDK.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../app_api.dart';
import '../account_avatar.dart';
import '../network_photo.dart';
import '../page_header.dart';
import '../refuge_preferences.dart';
import '../refuge_dialogs.dart' show refugeConfirm;
import '../root_tab_actions.dart';
import 'secondary_components.dart';
import 'secondary_data.dart';
import 'secondary_pages.dart' show TerminalPage;

part 'theme_settings.dart';
part 'account_gifts.dart';
part 'spectrum_friends.dart';

class FlexibleAccountValue extends StatelessWidget {
  const FlexibleAccountValue(this.value);
  final String value;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: MediaQuery.sizeOf(context).width * .45,
    ),
    child: RefugeText(
      value,
      textAlign: TextAlign.end,
      style: TextStyle(
        color: prism.Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  RecordMap account = {};
  bool busy = false;
  String? error;
  late RefugeAccountState shared;
  bool started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    shared = RefugeAccountScope.of(context);
    if (!started) {
      started = true;
      load(false);
    }
  }

  Future<void> load(bool refresh) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    if (!refresh && account.isEmpty) {
      try {
        final cached = await shared.cachedProfile;
        if (!mounted) return;
        setState(() => account = cached);
      } catch (_) {
        /* A failed cache read still permits an online lookup. */
      }
    }
    try {
      unawaited(shared.refreshPresence());
      final a = await appMap('profile.get', {'refresh': true});
      if (!mounted) return;
      const SessionReadStatus(expired: false).dispatch(context);
      shared.acceptProfile(a);
      setState(() {
        account = a;
      });
    } catch (e) {
      if (mounted &&
          e is PlatformException &&
          e.code == 'rsi_session_expired') {
        const SessionReadStatus(expired: true).dispatch(context);
      }
      if (mounted &&
          !(account.isNotEmpty &&
              e is PlatformException &&
              e.code == 'rsi_session_expired')) {
        setState(() => error = errorText(e));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = prism.Theme.of(context).colorScheme,
        avatar = field(account, 'avatarUrl');
    final name = field(
      account,
      'displayName',
      field(account, 'handle', 'RSI 账户'),
    );
    final online = RefugePresenceMenu.labels[field(shared.profile, 'presence')];
    final secondary = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      height: 18 / 13,
      color: cs.onSurfaceVariant,
    );
    final org = [
      field(account, 'organizationName'),
      field(account, 'organizationRank'),
    ].where((v) => v.isNotEmpty).join('  ');
    final reputation = int.tryParse(field(account, 'level'));
    return RootTabActions(
      onRefresh: () => load(true),
      child: SecondaryPage(
        title: '我的',
        root: true,
        refresh: () => load(true),
        actions: [
          PageAction(
            label: '连接 RSI 账户',
            icon: 'profile',
            onPressed: RefugePreferences.of(context).reauthenticate,
          ),
        ],
        slivers: [
          inset(
            DataGroup(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      ClipOval(
                        child: SizedBox.square(
                          dimension: 64,
                          child: ColoredBox(
                            color: cs.primaryContainer,
                            child: avatar.isEmpty
                                ? Center(
                                    child: RefugeText(
                                      name.characters.first,
                                      style: TextStyle(
                                        color: cs.onPrimaryContainer,
                                        fontSize: 25,
                                      ),
                                    ),
                                  )
                                : networkPhoto(
                                    avatar,
                                    avatarOwner: field(account, 'handle'),
                                    fit: BoxFit.cover,
                                    cacheWidth:
                                        (64 *
                                                MediaQuery.devicePixelRatioOf(
                                                  context,
                                                ))
                                            .round(),
                                    errorBuilder: (_, _, _) => Center(
                                      child: RefugeText(name.characters.first),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            RefugeText(
                              name,
                              style: const TextStyle(
                                fontSize: 19,
                                height: 24 / 19,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (org.isNotEmpty)
                              RefugeText(org, style: secondary),
                            if (field(account, 'handle').isNotEmpty &&
                                field(account, 'handle') != name)
                              RefugeText(
                                field(account, 'handle'),
                                style: secondary,
                              ),
                            if (reputation != null && reputation > 0)
                              Semantics(
                                label: interfaceLabel(
                                  context,
                                  '账户等级 $reputation',
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (var i = 0; i < 5; i++)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: 4,
                                        ),
                                        child: Icon(
                                          i < reputation
                                              ? CupertinoIcons.star_fill
                                              : CupertinoIcons.star,
                                          size: 15,
                                          color: cs.primary,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            if (online != null)
                              RefugePresenceMenu(
                                state: shared,
                                builder: (open) => Semantics(
                                  label: interfaceLabel(context, '在线状态'),
                                  button: true,
                                  child: CupertinoButton(
                                    padding: EdgeInsets.zero,
                                    minimumSize: const Size(44, 32),
                                    alignment: Alignment.centerLeft,
                                    onPressed: open,
                                    child: RefugeText(
                                      online,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: cs.primary,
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
              ],
            ),
            top: 0,
            horizontal: 24,
          ),
          if ([
            'totalSpent',
            'hangarValue',
            'credit',
          ].any((key) => field(account, key).isNotEmpty))
            inset(
              DataGroup(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 8,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final item in const [
                          ('totalSpent', '消费额'),
                          ('hangarValue', '机库价值'),
                          ('credit', '信用点'),
                        ])
                          Expanded(
                            child: Column(
                              children: [
                                RefugeText(
                                  field(account, item.$1, '—'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                RefugeText(item.$2, style: secondary),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              top: 16,
              horizontal: 24,
            ),
          if (account.isEmpty && (error != null || busy))
            inset(
              RequestStatus(
                error: error,
                busy: busy,
                onRetry: () => load(true),
              ),
            ),
          inset(const SectionLabel('账户'), horizontal: 24),
          inset(
            DataGroup(
              children: [
                for (final (key, label) in const [
                  ('registerDate', '注册时间'),
                  ('uec', 'UEC'),
                  ('rec', 'REC'),
                  ('currentValue', '当前机库价值'),
                  ('referralCode', '邀请码'),
                ])
                  if (field(account, key).isNotEmpty)
                    DataRowItem(
                      label,
                      trailing: FlexibleAccountValue(field(account, key)),
                      leading: Icon(
                        _accountIcon(key),
                        size: 19,
                        color: cs.primary,
                      ),
                    ),
              ],
            ),
            horizontal: 24,
          ),
          inset(
            DataGroup(
              children: [
                DataRowItem(
                  '工具目录',
                  leading: Icon(
                    CupertinoIcons.square_grid_2x2,
                    color: cs.primary,
                  ),
                  onTap: () => openPage(context, const ToolsPage()),
                ),
                DataRowItem(
                  '设置',
                  leading: Icon(CupertinoIcons.settings, color: cs.primary),
                  onTap: () => openPage(context, const SettingsPage()),
                ),
              ],
            ),
            top: 16,
            horizontal: 24,
          ),
        ],
      ),
    );
  }
}

IconData _accountIcon(String id) => switch (id) {
  'registerDate' => CupertinoIcons.bell,
  'uec' => CupertinoIcons.check_mark_circled,
  'rec' => CupertinoIcons.slider_horizontal_3,
  'currentValue' || 'web-hangar' => CupertinoIcons.bag,
  'friend-add' => CupertinoIcons.person_badge_plus,
  'player-search' => CupertinoIcons.search,
  'social' || 'my-fleet' => CupertinoIcons.person_2,
  'gift-redeem' || 'referralCode' => CupertinoIcons.tag,
  'equipment' => CupertinoIcons.wrench,
  'crowdfunding' => CupertinoIcons.chart_bar,
  'ships' => CupertinoIcons.airplane,
  'loot-verse-map' => CupertinoIcons.map,
  _ => CupertinoIcons.link,
};

Future<void> _openTool(BuildContext context, RecordMap row) async {
  final url = field(row, 'shortcutUrl');
  if (url.isNotEmpty) {
    try {
      await appCall('app.openUrl', {'url': url});
    } catch (e) {
      if (context.mounted) await notice(context, '无法打开链接', errorText(e));
    }
    return;
  }
  final id = field(row, 'id');
  if (id == 'friend-add') {
    openPage(context, const _FriendPage());
  } else if (id == 'gift-redeem') {
    openPage(context, const _GiftPage());
  } else if (id == 'ships' || id == 'equipment') {
    openPage(
      context,
      TerminalPage(
        root: false,
        initialCategory: id == 'ships' ? 'VEHICLES' : 'SHIP_COMPONENTS',
      ),
    );
  } else {
    openPage(context, _ToolDetail(id: id, title: field(row, 'title')));
  }
}

class ToolsPage extends StatefulWidget {
  const ToolsPage({super.key});
  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  List<RecordMap> groups = [];
  String query = '';
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final v = await appMap('tools.groups');
      if (mounted) setState(() => groups = records(v['groups']));
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filter = CatalogQuery(query);
    final filtered = [
      for (final group in groups)
        (
          title: field(group, 'title'),
          items: records(group['items'])
              .where(
                (r) => filter.matches([
                  field(r, 'title'),
                  field(r, 'subtitle'),
                  englishLabel(field(r, 'title')),
                  englishLabel(field(r, 'subtitle')),
                ]),
              )
              .toList(),
        ),
    ];
    return SecondaryPage(
      title: '工具目录',
      back: true,
      searchLabel: '搜索工具',
      onQuery: (q) => setState(() => query = q),
      refresh: load,
      slivers: [
        inset(
          RequestStatus(
            busy: busy,
            error: error,
            empty: filtered.every((g) => g.items.isEmpty),
            onRetry: load,
          ),
        ),
        for (final g in filtered.where((g) => g.items.isNotEmpty)) ...[
          inset(SectionLabel(g.title)),
          inset(
            DataGroup(
              children: [
                for (final r in g.items)
                  DataRowItem(
                    field(r, 'title'),
                    subtitle: field(r, 'subtitle'),
                    leading: Icon(
                      _accountIcon(field(r, 'id')),
                      color: prism.Theme.of(context).colorScheme.primary,
                    ),
                    onTap: () => _openTool(context, r),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ToolDetail extends StatefulWidget {
  const _ToolDetail({required this.id, required this.title});
  final String id, title;
  @override
  State<_ToolDetail> createState() => _ToolDetailState();
}

class _ToolDetailState extends State<_ToolDetail> {
  final input = TextEditingController();
  RecordMap data = {};
  String? error;
  bool busy = false;
  int revision = 0;
  String? submitted;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({String? query}) async {
    if (query != null) submitted = query;
    final request = ++revision;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final v = await appMap('tools.detail', {
        'id': widget.id,
        if (submitted != null) 'input': submitted,
      });
      if (mounted && request == revision) setState(() => data = v);
    } catch (e) {
      if (mounted && request == revision) setState(() => error = errorText(e));
    } finally {
      if (mounted && request == revision) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SecondaryPage(
    title: widget.title,
    back: true,
    refresh: load,
    slivers: [
      if (widget.id == 'player-search')
        inset(
          CupertinoTextField(
            controller: input,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            prefix: Padding(
              padding: const EdgeInsets.only(left: 14),
              child: Icon(
                CupertinoIcons.search,
                size: 20,
                color: prism.Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            decoration: BoxDecoration(
              color: prism.Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(16),
            ),
            placeholder: interfaceLabel(context, '输入公民 Handle'),
            autocorrect: false,
            enableSuggestions: false,
            suffix: ValueListenableBuilder<TextEditingValue>(
              valueListenable: input,
              builder: (context, value, _) => CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: value.text.trim().isEmpty
                    ? null
                    : () => load(query: value.text.trim()),
                child: Icon(
                  CupertinoIcons.arrow_up_circle_fill,
                  semanticLabel: interfaceLabel(context, '查询公民'),
                ),
              ),
            ),
            textInputAction: TextInputAction.search,
            onSubmitted: (q) {
              if (q.trim().isNotEmpty) load(query: q.trim());
            },
          ),
        ),
      inset(RequestStatus(busy: busy, error: error, onRetry: load)),
      if (field(data, 'description').isNotEmpty)
        inset(RefugeText(field(data, 'description'))),
      ...detailSections(data),
      if (records(data['sections']).isEmpty && records(data['rows']).isNotEmpty)
        inset(
          DataGroup(
            children: [
              for (final r in records(data['rows']))
                DataRowItem(field(r, 'label'), value: field(r, 'value')),
            ],
          ),
        ),
      if (field(data, 'externalUrl').isNotEmpty)
        inset(
          DataGroup(
            children: [
              DataRowItem(
                '在浏览器中打开',
                onTap: () async {
                  try {
                    await appCall('app.openUrl', {'url': data['externalUrl']});
                  } catch (e) {
                    if (context.mounted)
                      await notice(context, '无法打开链接', errorText(e));
                  }
                },
              ),
            ],
          ),
        ),
    ],
  );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  RecordMap info = {};
  final pending = <String>{};
  String? status, error;
  @override
  void initState() {
    super.initState();
    readInfo();
  }

  Future<void> readInfo() async {
    try {
      final v = await appMap('settings.info');
      if (mounted) setState(() => info = v);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> run(String name, Future<void> Function() work) async {
    if (pending.contains(name)) return;
    setState(() {
      pending.add(name);
      error = null;
      status = null;
    });
    try {
      await work();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => pending.remove(name));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = RefugePreferences.of(context), version = field(info, 'version');
    return SecondaryPage(
      title: '设置',
      back: true,
      slivers: [
        _settingsInset(const SectionLabel('偏好设置')),
        _settingsInset(
          DataGroup(
            children: [
              DataRowItem(
                '主题',
                value: _appearanceLabel(p),
                leading: const Icon(CupertinoIcons.paintbrush),
                onTap: () => openPage(context, const ThemeSettingsPage()),
              ),
              DataRowItem(
                '界面语言',
                value: p.values['english'] == true ? 'English' : '简体中文',
                leading: const Icon(CupertinoIcons.globe),
                onTap: () => openPage(context, const _LanguageSettingsPage()),
              ),
            ],
          ),
        ),
        _settingsInset(const SectionLabel('数据')),
        _settingsInset(
          DataGroup(
            children: [
              DataRowItem(
                '大力神高清模型',
                value: pending.contains('models')
                    ? '正在校验…'
                    : info['hasHercules'] == true
                    ? '已安装'
                    : '导入',
                onTap: info['hasHercules'] == true
                    ? null
                    : () => run('models', () async {
                        try {
                          if (await appCall<bool>('settings.importHercules') &&
                              mounted) {
                            await refugeApi.invokeMethod<void>(
                              'terminal.model.invalidate',
                            );
                            await readInfo();
                          }
                        } catch (_) {
                          if (mounted)
                            setState(
                              () => error = '导入失败，请选择完整的 Hercules-HD.zip',
                            );
                        }
                      }),
              ),
              DataRowItem(
                '清理图片缓存',
                value: pending.contains('cache') ? '正在清理…' : null,
                onTap: () => run('cache', () async {
                  await appCall('settings.clearCache');
                  await RefugePhotoCache.shared.emptyCache();
                  PaintingBinding.instance.imageCache
                    ..clear()
                    ..clearLiveImages();
                  if (mounted) setState(() => status = '图片缓存已清理');
                }),
              ),
              DataRowItem(
                '数据来源',
                onTap: () => notice(
                  context,
                  '数据来源',
                  '机库与账户　RSI\n终端资料　Star Citizen Wiki / UEX\n舰船视图　STARJUMP / SC Org.Tools\n舰船模型　RSI\n相关图片　vmxeo\n舰船配装　Erkul\n货物网格　sc-cargo.space / Erec / Fros\n制造蓝图　SCM\n任务数据库　SCMDB',
                ),
              ),
            ],
          ),
        ),
        _settingsInset(const SectionLabel('关于')),
        _settingsInset(
          DataGroup(
            children: [
              DataRowItem('Refuge Pro', value: version),
              DataRowItem(
                '开源协议',
                onTap: () => openPage(context, const _Licenses()),
              ),
              DataRowItem(
                '检查更新',
                value: pending.contains('update') ? '正在检查…' : null,
                onTap: () => run('update', () async {
                  await p.checkForUpdates?.call(context);
                }),
              ),
            ],
          ),
        ),
        if (error != null || status != null)
          _settingsInset(
            Semantics(liveRegion: true, child: RefugeText(error ?? status!)),
          ),
        _settingsInset(
          DataGroup(
            children: [
              DataRowItem(
                '自动登录',
                subtitle: info['remember'] == true
                    ? '关闭后删除本机保存的密码'
                    : '验证一次后自动续登',
                trailing: prism.Switch(
                  value: info['remember'] == true,
                  semanticLabel: interfaceLabel(context, '自动登录'),
                  onChanged: (value) => run('remember', () async {
                    if (value) {
                      await (p.enableAutoLogin ?? p.reauthenticate)();
                    } else {
                      await appCall('app.forgetPassword');
                    }
                    if (mounted) await readInfo();
                  }),
                ),
              ),
              DataRowItem(
                '重新验证账户',
                onTap: () => run('reauth', p.manualLogin ?? p.reauthenticate),
              ),
              DataRowItem(
                '退出账户',
                onTap: () => run('logout', () async {
                  if (await confirmAction(
                        context,
                        '退出账户',
                        '下次查看机库时需要重新登录 RSI。',
                        '退出',
                      ) &&
                      mounted)
                    await p.logout();
                }),
              ),
            ],
          ),
          top: 24,
        ),
      ],
    );
  }
}

class _Licenses extends StatefulWidget {
  const _Licenses();
  @override
  State<_Licenses> createState() => _LicensesState();
}

class _LicensesState extends State<_Licenses> {
  late final Future<List<({String name, String text})>> licenses = load();
  Future<List<({String name, String text})>> load() async {
    final result = <({String name, String text})>[];
    try {
      final native = await appMap('settings.licenses');
      for (final r in records(native['licenses']))
        result.add((name: field(r, 'name'), text: field(r, 'text')));
    } on MissingPluginException {
      /* Pure Flutter also ships its own registered licenses. */
    }
    await for (final e in LicenseRegistry.licenses) {
      result.add((
        name: e.packages.join('  '),
        text: e.paragraphs.map((p) => p.text).join('\n\n'),
      ));
    }
    return result;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: licenses,
    builder: (context, s) {
      final list = s.data ?? [];
      return SecondaryPage(
        title: '开源协议',
        back: true,
        slivers: [
          inset(
            RequestStatus(
              busy: s.connectionState != ConnectionState.done,
              error: s.hasError ? errorText(s.error!) : null,
            ),
          ),
          SliverList.builder(
            itemCount: list.length,
            itemBuilder: (context, i) => DataRowItem(
              list[i].name,
              onTap: () => openPage(
                context,
                SecondaryPage(
                  title: list[i].name,
                  back: true,
                  slivers: [
                    inset(
                      RefugeText(
                        list[i].text,
                        style: const TextStyle(fontSize: 14, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
