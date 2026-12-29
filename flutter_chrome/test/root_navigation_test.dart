import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' as host show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/app_api.dart';
import 'package:refuge_chrome/pages/secondary_pages.dart';
import 'package:refuge_chrome/refuge_shell.dart';
import 'package:refuge_chrome/refuge_preferences.dart';
import 'package:refuge_chrome/pages/login_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  Map<String, dynamic> latest = {};
  bool githubOffline = false;
  setUp(() {
    latest = {};
    githubOffline = false;
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, (call) async {
          calls.add(call);
          return switch (call.method) {
        'app.settings' => {'translation': true,'emailDraft':'pilot@example.test'},
        'settings.checkUpdate' => githubOffline
            ? throw PlatformException(code: 'network')
            : latest,
        'settings.install' => {},
        'app.openUrl' => null,
        'app.login' => {'step':'AUTHENTICATED'},
            'profile.get' => {'handle': 'Test Pilot', 'presence': 'ONLINE'},
            'hangar.list' ||
            'hangar.cache' ||
            'hangar.refresh' => {'items': [], 'rows': [], 'pledges': []},
            'store.list' || 'store.cache' || 'store.refresh' => {
              'products': [],
              'categories': ['舰船'],
              'discounts': 0,
            },
            'terminal.list' => {
              'rows': [
                {
                  'id': 'ship1',
                  'name': 'Test Vehicle',
                  'className': 'TEST_VEHICLE',
                },
              ],
              'total': 1,
              'version': '4.0.TEST',
            },
            'knowledge.list' => {
              'rows': [
                {'id': 'bp1', 'name': 'Test Blueprint'},
              ],
              'total': 1,
              'version': '4.0.TEST',
            },
            'knowledge.detail' => {
              'title': 'Blueprint Detail',
              'source': 'SCM',
              'version': '4.0.TEST',
              'craftSeconds': 123,
            },
            'settings.info' => {'version': 'test'},
            _ => throw PlatformException(code: 'fixture', message: '无缓存'),
          };
        });
  });
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, null),
  );
  Future<void> start(
    WidgetTester t, {
    bool authenticated = true,
    bool glass = false,
    bool dark = false,
    bool motion = true,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(420, 860);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      RefugeShell(
        initial: {
          'authenticated': authenticated,
          'dark': dark,
          'glass': glass,
          'doubleGlass': true,
          'motion': motion,
        },
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 320));
    await t.pump();
  }

  Finder dock() => find.byType(prism.FloatingNavigationBar);
  Offset point(WidgetTester t, int index) {
    final r = t.getRect(dock());
    return Offset(r.left + r.width * (index + .5) / 4, r.center.dy);
  }

  int index(WidgetTester t) =>
      t.widget<prism.FloatingNavigationBar>(dock()).selectedIndex;
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 26; i++) {
      await t.pump(const Duration(milliseconds: 40));
    }
  }

  testWidgets('a fresh login checks after authentication and a network error stays silent', (t) async {
    githubOffline = true;
    await start(t, authenticated: false);
    expect(calls.where((c) => c.method == 'settings.checkUpdate'), isEmpty);
    await t.enterText(find.byType(EditableText).first, 'pilot@example.test');
    await t.enterText(find.byType(EditableText).last, 'synthetic-test-only');
    await t.tap(find.text('登录').last);
    await settle(t);
    expect(dock(), findsOneWidget);
    expect(calls.where((c) => c.method == 'settings.checkUpdate'), hasLength(1));
    expect(find.byType(prism.AlertDialog), findsNothing);
  });

  testWidgets('restoring a login offers the new release once and only installs on tap', (t) async {
    latest = {'version':'5.0.0','url':'https://github.com/Raveniume/Refuge-Pro/releases/tag/v5.0.0','hasApk':true};
    await start(t);
    await settle(t);
    expect(find.text('Refuge Pro 5.0.0'), findsOneWidget);
    expect(calls.where((c) => c.method == 'settings.install'), isEmpty);
    await t.tap(find.text('更新'));
    await settle(t);
    expect(calls.singleWhere((c) => c.method == 'settings.install').arguments, {'version':'5.0.0'});
    await t.tapAt(point(t, 2));
    await settle(t);
    expect(calls.where((c) => c.method == 'settings.checkUpdate'), hasLength(1));
  });

  testWidgets('a release without an APK offers the release page and can be dismissed', (t) async {
    latest = {'version':'5.0.0','url':'https://github.com/Raveniume/Refuge-Pro/releases/tag/v5.0.0','hasApk':false};
    await start(t);
    await settle(t);
    expect(find.text('查看更新'), findsOneWidget);
    expect(find.text('更新'), findsNothing);
    await t.tap(find.text('稍后'));
    await settle(t);
    expect(find.text('发现新版本'), findsNothing);
    expect(calls.where((c) => c.method == 'app.openUrl' || c.method == 'settings.install'), isEmpty);
  });

  testWidgets('a tab return keeps a recent store snapshot and reselect refreshes it', (t) async {
    await start(t);
    var reads = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, (call) async {
      if (call.method == 'store.products') {
        if (call.arguments['mode'] == 'refresh') reads++;
        return {
          'audience': 'fixture',
          'recentlyChecked': true,
          'categories': ['舰船', '涂装'],
          'products': [
            {'id': '101', 'name': 'Aurora', 'title': 'Aurora', 'metadata': '单船',
             'price': 3000, 'category': '舰船', 'warbond': false, 'image': ''},
          ],
        };
      }
      return <String,dynamic>{};
    });
    for (final tab in [1, 0, 1]) {
      await t.tapAt(point(t,tab));
      await settle(t);
    }
    expect(find.text('Aurora'), findsOneWidget);
    expect(reads, 0);
    await t.tapAt(point(t,1));
    await settle(t);
    expect(reads, 1);
    expect(t.takeException(), isNull);
  });

  testWidgets('root contents slide on tap and keep the same terminal state', (t) async {
    await start(t);
    await t.tapAt(point(t,2));
    await t.pump();
    await t.pump(const Duration(milliseconds: 65));
    final terminal = find.byType(TerminalPage);
    final state = t.state(terminal);
    final left = t.getTopLeft(terminal).dx;
    expect(left, greaterThan(0));
    expect(left, lessThan(420));
    await settle(t);
    expect(t.getTopLeft(terminal).dx, closeTo(0,.01));
    expect(t.state(terminal), same(state));
    await t.tapAt(point(t,0));
    await t.pump();
    await t.pump(const Duration(milliseconds: 65));
    expect(t.getTopLeft(terminal).dx, greaterThan(0));
    await settle(t);
    expect(terminal, findsNothing);
  });

  testWidgets('Terminal vehicle artwork uses the full phone hero and the wide landscape split', (t) async {
    await start(t);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, (_) async => <String,dynamic>{});
    final nav=Navigator.of(t.element(dock()));
    Future<void> open(String category) async {
      nav.push(prism.CardPageRoute(builder:(_)=>RecordDetailPage(
        kind:'terminal',id:'100i',title:'100i',seed:{'category':category,'imageUrl':'https://example.test/ship.jpg'},
      )));
      await settle(t);
    }
    Finder picture() => find.byWidgetPredicate((w) => w is Image && w.width != null && w.height != null);
    await open('VEHICLES');
    expect(find.text('载具详情'), findsOneWidget);
    Size pictureSize()=>t.getSize(picture().last);
    final narrow=pictureSize();
    expect(narrow.width,closeTo(388,1));
    expect(narrow.aspectRatio,closeTo(16/9,.001));
    expect(t.getTopLeft(find.text('100i')).dy,greaterThan(t.getBottomLeft(picture().last).dy));
    t.view.physicalSize=const Size(740,860);
    await settle(t);
    expect(pictureSize().aspectRatio,closeTo(3/2,.001));
    expect(t.getTopLeft(find.text('100i')).dx,greaterThan(t.getTopRight(picture().last).dx));
    nav.pop();await settle(t);
    await open('COOLERS');
    expect(pictureSize(),const Size.square(92));
  });

  testWidgets('each blueprint material has an independent full-width quality slider', (t) async {
    final choices = <String,Map<String, dynamic>>{};
    final updates = <String,int>{};
    await start(t);
    await t.pumpWidget(prism.PrismApp(home: StatefulBuilder(builder: (c,set) =>
      Column(children: [for(final id in ['钛','钨']) MaterialChoice(
        key: ValueKey(id),slot: {'label':id,'id':id,'options':[{'id':'0','name':id,'minQuality':100}],
          'rows': [{'label':'数量','value':'2 SCU'}, {'label':'耐久','value':'+5%'}]},
        choice: choices[id],onChange:(v) => set(() { choices[id]=v; updates[id]=v['quality'] as int; }),
      )]))));
    await t.pumpAndSettle();
    final sliders=find.byType(prism.Slider);
    expect(sliders,findsNWidgets(2));
    final rect=t.getRect(sliders.first);
    expect(rect.width,greaterThan(300));
    expect(find.text('钛'),findsOneWidget);
    expect(t.getCenter(find.text('2 SCU').first).dy, lessThan(rect.top));
    expect(t.getCenter(find.text('+5%').first).dy, greaterThan(rect.bottom));
    await t.tapAt(Offset(rect.left+rect.width*.8,rect.center.dy));
    await t.pumpAndSettle();
    expect(updates.keys,['钛']);
    expect(updates['钛'],greaterThan(750));
    expect(t.widget<prism.Slider>(sliders.last).value,500);
  });

  testWidgets('mission details hide the data version, contract terms above the brief and working language selection', (t) async {
    await start(t);
    final requests = <bool>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(refugeApi, (call) async {
      if (call.method != 'knowledge.detail') return <String, dynamic>{};
      final chinese = call.arguments['chinese'] == true;
      requests.add(chinese);
      return {
        'title': chinese ? '护送补给舰' : 'Escort the transport',
        'source': 'SCMDB',
        'version': '4.4.0',
        'description': 'Meet the transport at [Facility].',
        'sections': [
          {'title':'委托概况','rows':[{'label':'报酬','value':'25000 UEC'}]},
          {'title':'接取与执行','rows':[
            {'label':'共享','value':'可共享'},
            {'label':'合法性','value':'非法任务'},
            {'label':'仅限一次','value':'否'},
            {'label':'最低声望','value':'Lv.0  申请人  0 XP'},
            {'label':'最高声望','value':'Lv.6  精英承包商  21,150 XP'},
            {'label':'冷却时间','value':'15 min'},
            {'label':'放弃后冷却','value':'1 min'},
            {'label':'放弃后可重接','value':'否'},
            {'label':'失败后可重接','value':'否'},
          ]},
        ],
        'missionPlaces':[
          {'roles':['接取地点','任务地点'],'names':['Last Landings','Rustville',"Seer’s Canyon"]},
          {'roles':['目的地'],'names':['Outpost Warehouse','Outpost Storage Shed','Outpost Landing Area','Outpost Depot','Rustville']},
        ],
      };
    });
    Navigator.of(t.element(dock())).push(prism.CardPageRoute<void>(
      builder: (_) => const RecordDetailPage(kind: 'missions', id: 'm1', title: 'Mission', missionChinese: true),
    ));
    await settle(t);
    final brief = find.text('Meet the transport at [Facility].',findRichText: true);
    expect(find.textContaining('4.4.0'), findsNothing);
    expect(find.text('任务语言'), findsOneWidget);
    expect(t.getTopLeft(find.text('25000 UEC')).dy, lessThan(t.getTopLeft(brief).dy));
    expect(t.getTopLeft(find.text('接取与执行')).dy, lessThan(t.getTopLeft(brief).dy));
    expect(t.getTopLeft(find.text('任务原文')).dy, greaterThan(t.getTopLeft(find.text('冷却时间')).dy));
    expect(t.getTopLeft(find.text('最低声望')).dy,t.getTopLeft(find.text('最高声望')).dy);
    expect(t.getTopLeft(find.text('15 分钟')).dy,t.getTopLeft(find.text('1 分钟')).dy);
    expect(find.text('放弃或失败后不可重接'),findsOneWidget);
    expect(find.text('接取与任务地点'),findsOneWidget);
    expect(find.text('Lv.6'),findsOneWidget);
    expect(find.text('21,150 XP'),findsOneWidget);
    await t.tap(find.text('EN'));
    await settle(t);
    expect(requests.last, false);
    expect(find.text('Escort the transport',findRichText: true), findsOneWidget);
  });

  testWidgets('Terminal restores direct catalog controls, Profile restores the account entry', (tester) async {
    await start(tester);
    await tester.tapAt(point(tester,2));
    await settle(tester);
    Finder tool(String label) => find.byWidgetPredicate((w)=>w is prism.IconButton && w.tooltip==label);
    expect(tool('搜索终端'),findsOneWidget);
    expect(tool('更多操作'),findsNothing);
    expect(find.text('载具资料'),findsOneWidget);
    expect(find.text('筛选'),findsOneWidget);
    await tester.tap(find.text('排序：默认'));
    await settle(tester);
    expect(calls.lastWhere((c)=>c.method=='terminal.list').arguments['descending'],true);
    expect(find.text('排序：Z-A'),findsOneWidget);
    await tester.tapAt(point(tester,3));
    await settle(tester);
    expect(tool('连接 RSI 账户'),findsOneWidget);
    expect(find.text('Test Pilot'),findsOneWidget);
    await tester.tap(tool('连接 RSI 账户'));
    await settle(tester);
    expect(find.byType(LoginPage),findsOneWidget);
    expect(calls.where((c)=>c.method=='app.logout'),isEmpty);
    expect(calls.where((c)=>c.method=='settings.checkUpdate'),hasLength(1));
  });
  testWidgets('one dock commits on release and keeps its root on cancel', (
    t,
  ) async {
    await start(t, glass: true);
    expect(dock(), findsOneWidget);
    expect(prism.LiquidGlassScope.of(t.element(dock())), isTrue);
    final from = point(t, 0), to = point(t, 2);
    final drag = await t.startGesture(from);
    await t.pump(const Duration(milliseconds: 80));
    await drag.moveTo(to);
    await t.pump(const Duration(milliseconds: 100));
    expect(index(t), 0);
    // The lifted refracting lens and its second, clipped glyph pass are
    // actually mounted by the vendored widget while the finger is down.
    expect(
      find.descendant(
        of: dock(),
        matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_LensContent',
        ),
      ),
      findsOneWidget,
    );
    await drag.cancel();
    await settle(t);
    expect(index(t), 0);
    final commit = await t.startGesture(from);
    await t.pump(const Duration(milliseconds: 80));
    await commit.moveTo(to);
    await t.pump(const Duration(milliseconds: 180));
    await commit.moveBy(const Offset(.5, 0));
    await t.pump(const Duration(milliseconds: 120));
    await commit.up();
    await settle(t);
    expect(index(t), 2);
    expect(find.text('Test Vehicle'), findsOneWidget);
    await t.tapAt(point(t, 3));
    await settle(t);
    expect(index(t), 3);
    await t.tapAt(point(t, 2));
    await settle(t);
    expect(calls.where((c) => c.method == 'terminal.list'), hasLength(3));
  });
  testWidgets('covering a root with a sheet preserves its mounted list and loaded data',(t)async{
    await start(t);
    await t.tapAt(point(t,2));await settle(t);
    final original=t.state(find.byType(TerminalPage));
    final route=prism.showSheet<void>(context:original.context,builder:(_)=>const SizedBox(height:180,child:Text('Options')));
    await t.pump();await t.pump(const Duration(milliseconds:120));
    expect(original.mounted,isTrue);expect(find.text('Options'),findsOneWidget);
    await t.binding.handlePopRoute();await settle(t);await route;
    expect(t.state(find.byType(TerminalPage)),same(original));
    expect(calls.where((c)=>c.method=='terminal.list'),hasLength(2));
  });
  testWidgets('cancel preserves current session and successful reauthentication retires every old tab',(t)async{
    await start(t,motion:false);
    await t.tapAt(point(t,2));await settle(t);
    final old=t.state(find.byType(TerminalPage));
    Future<void> launch()async{
      RefugePreferences.of(t.element(dock())).reauthenticate();
      await settle(t);
      expect(find.byType(LoginPage),findsOneWidget);
    }
    await launch();
    await t.tap(find.text('取消'));await settle(t);
    expect(t.state(find.byType(TerminalPage)),same(old));expect(index(t),2);
    expect(calls.where((c)=>c.method=='app.logout'),isEmpty);
    await launch();
    await t.enterText(find.byType(EditableText).at(1),'synthetic-test-only');
    await t.tap(find.text('登录').last);await settle(t);
    expect(index(t),0);expect(old.mounted,isFalse);
    expect(calls.where((c)=>c.method=='app.login'),hasLength(1));
    expect(calls.where((c)=>c.method=='settings.checkUpdate'),hasLength(2));
  });
  testWidgets(
    'dark plain mode retains disclosure, accessible navigation and deep knowledge route',
    (t) async {
      await start(t, dark: true, motion: false);
      await t.tapAt(point(t, 2));
      await settle(t);
      expect(find.byType(TerminalPage), findsOneWidget);
      final ctx = t.element(dock());
      expect(prism.LiquidGlassScope.of(ctx), false);
      expect(MediaQuery.disableAnimationsOf(ctx), true);
      expect(prism.Theme.of(ctx).brightness, Brightness.dark);
      expect(prism.Theme.of(ctx).platform, host.TargetPlatform.iOS);
      expect(host.defaultTargetPlatform, host.TargetPlatform.android);
      await t.tap(find.text('制造蓝图'));
      await settle(t);
      expect(dock(), findsNothing);
      expect(find.text('Test Blueprint'), findsOneWidget);
      await t.tap(find.text('Test Blueprint'));
      await settle(t);
      expect(find.textContaining('2 分钟 3 秒'), findsOneWidget);
      expect(find.textContaining('4.0.TEST'), findsNothing);
      await t.binding.handlePopRoute();
      await settle(t);
      expect(find.text('Test Blueprint'), findsOneWidget);
      await t.binding.handlePopRoute();
      await settle(t);
      expect(index(t), 2);
    },
  );
}
