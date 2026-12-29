import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:refuge_chrome/pages/secondary_pages.dart';
import 'package:refuge_chrome/strings.dart';

void main() {
  const physical = {
    'threshold': 36,
    'minR': .4,
    'maxR': .5,
    'minA': 0,
    'maxA': .8,
  };
  const energy = {
    'threshold': 32,
    'minR': .35,
    'maxR': .45,
    'minA': 1,
    'maxA': 1,
  };
  test('per-projectile thresholds at exact tick, zero and full shield', () {
    final gun = ArmorImpact(physical, 97.2);
    expect(gun.at(1), closeTo(9.72, 1e-8));
    expect(gun.at(.5), closeTo(32.076, 1e-8));
    final tick = gun.critical!;
    expect(gun.through(tick / 1000), isTrue);
    expect(gun.through((tick + 1) / 1000), isFalse);
    expect(ArmorImpact(physical, 360).critical, 1000);
    expect(ArmorImpact(physical, 36).critical, 0);
    expect(ArmorImpact(physical, 35.999).critical, isNull);
    expect(ArmorImpact(energy, 117.6).critical, 0);
    expect(ArmorImpact(energy, 117.6).at(.001), 0);
    expect(ArmorImpact({'threshold': 15}, 16).at(.7), 16);
  });
  for (final lang in ['en', 'zh']) {
    testWidgets('armor panel 320pt $lang shield and weapon selection', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 970);
      addTearDown(t.view.reset);
      final data = <String, dynamic>{
        'shielded': true,
        'defense': {'physical': physical, 'energy': energy},
        'turrets': [
          for (final ground in [true, false])
            <String, dynamic>{
              'id': ground ? 'pts' : 'fos',
              'ground': ground,
              'site': ground ? 'station' : 'nyx1',
              'model': ground ? 'PTS-4R' : 'FOS-M8',
              'weapon': 'Attrition-4',
              'barrels': 2,
              'channel': 'energy',
              'hit': 367.5,
              'rating': 'Energy',
              'name': ground ? 'PTS-4R  Attrition-4' : 'FOS-M8  Cannon',
            },
        ],
        'guns': [
          for (final kind in ['physical', 'energy', 'alternate'])
            <String, dynamic>{
              'id': kind,
              'channel': kind == 'energy' ? 'energy' : 'physical',
              'hit': 97.2,
              'name': '$kind CF-337 Panther Repeater',
              'rating': kind == 'energy' ? 'Energy' : 'Ballistic',
            },
        ],
      };
      await t.pumpWidget(
        prism.PrismApp(
          locale: Locale(lang),
          supportedLocales: [Locale(lang)],
          localizationsDelegates: const [
            RefugeStringsDelegate(), GlobalWidgetsLocalizations.delegate,
            // ignore: deprecated_member_use
            GlobalCupertinoLocalizations.delegate,
            // ignore: deprecated_member_use
            GlobalMaterialLocalizations.delegate,
          ],
          textScale: 1.2,
          builder: (c, child) => prism.ViewScope(
            size: MediaQuery.sizeOf(c),
            isMobile: true,
            child: child!,
          ),
          home: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ArmorPanel(data),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('50%'), findsOneWidget);
      await t.drag(
        find.byKey(const ValueKey('shield-test')),
        const Offset(-280, 0),
      );
      await t.pumpAndSettle();
      expect(find.text('0%'), findsOneWidget);
      expect(find.text(lang == 'en' ? 'Pass' : '可击穿'), findsNWidgets(2));
      await t.tap(find.text(lang == 'en' ? 'Add weapon' : '添加武器'));
      await t.pumpAndSettle();
      await t.tap(find.text('alternate CF-337 Panther Repeater').first);
      await t.pumpAndSettle();
      expect(find.text(lang == 'en' ? 'Pass' : '可击穿'), findsNWidgets(3));
      expect(find.text('0%'), findsOneWidget);
      final turrets = find.text(lang == 'en' ? 'Turrets' : '防御炮塔');
      await t.ensureVisible(turrets);
      await t.pumpAndSettle();
      await t.tap(turrets);
      await t.pumpAndSettle();
      expect(find.text('Attrition-4 × 2'), findsNWidgets(2));
      expect(
        find.text(lang == 'en' ? 'Station defense' : '空间站防御'),
        findsOneWidget,
      );
      expect(
        find.text(lang == 'en' ? 'Nyx I surface' : 'Nyx I 地面炮台'),
        findsOneWidget,
      );
      expect(find.text('满甲估算'), findsNothing);
      await t.tap(find.text('PTS-4R'));
      await t.pumpAndSettle();
      expect(find.text('PTS-4R  Attrition-4'), findsOneWidget);
      expect(find.textContaining('367.5'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      expect(find.text(lang == 'en' ? 'Pass' : '可击穿'), findsNWidgets(4));
      expect(t.takeException(), isNull);
    });
  }
}
