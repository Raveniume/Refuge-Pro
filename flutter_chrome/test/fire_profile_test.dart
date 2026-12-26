import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_chrome/pages/fire_profile.dart';

void main() {
  const dir = '../app/src/main/assets/armory';
  Map read(String name) =>
      jsonDecode(File('$dir/$name.json').readAsStringSync()) as Map;
  final index = read('index');
  final weapons = read('modes')['weapons'] as Map;
  final photos = read('photos');
  List<FireMode> modes(String cls) {
    final id = index.entries.singleWhere((e) => e.value['class'] == cls).key;
    return (weapons[id] as List).map((v) => FireMode(v)).toList();
  }

  test('Region damage, armor and distance feed the same TTK', () {
    final p = modes('volt_rifle_energy_01').first;
    for (final region in HitRegion.values) {
      final mid = p.estimate(100, 0, armor: ArmorPreset.medium, region: region);
      expect(mid.damage, closeTo([13.65, 9.1, 7.28][region.index], .001));
      expect(
        mid.damage,
        greaterThan(
          p.estimate(100, 0, armor: ArmorPreset.heavy, region: region).damage,
        ),
      );
    }
    expect(
      p
          .estimate(100, 0, armor: ArmorPreset.light, region: HitRegion.head)
          .shots,
      7,
    );
  });

  test('Torso armor, switching and alternating rounds', () {
    final parallax = modes('volt_rifle_energy_01');
    FireResult fire(ArmorPreset armor) =>
        parallax.first.estimate(100, 0, armor: armor, next: parallax.last);
    expect(fire(ArmorPreset.light).shots, 10);
    expect(fire(ArmorPreset.medium).seconds, closeTo(1, 1e-6));
    expect(fire(ArmorPreset.heavy).seconds, closeTo(1.2 + 6.4 / 126, 1e-6));
    final killshot = modes('none_rifle_multi_01').first;
    expect(killshot.estimate(100, 0, armor: ArmorPreset.medium).shots, 7);
    expect(killshot.estimate(100, 300, armor: ArmorPreset.medium).shots, 10);
    expect(
      killshot.estimate(100, 300, armor: ArmorPreset.medium).seconds,
      closeTo(540 / 535, 1e-6),
    );
  });

  test('K2 class, photos, damage range and charged cost', () {
    final k2 = index.entries.where(
      (e) => e.value['family'] == 'asad_rifle_energy_01',
    );
    expect(k2.length, greaterThanOrEqualTo(9));
    expect(
      k2.map((e) => photos[e.key]).whereType<String>().toSet(),
      hasLength(k2.length),
    );
    final data = modes('asad_rifle_energy_01');
    expect(data.first.estimate(100, 0).shots, 7);
    expect(data.first.at(105), closeTo(13.25, .001));
    expect(data.first.estimate(100, 40).seconds, closeTo(6 * 60 / 560, .0001));
    expect(data.last.estimate(200, 0).seconds, isNull);
  });

  test('Parallax switches after twelve pulses, beam is range limited', () {
    final data = modes('volt_rifle_energy_01');
    expect(data.last.beam, isTrue);
    expect(data.last.damage, 210);
    expect(
      data.first.estimate(100, 0, next: data.last).seconds,
      closeTo(.7, .0001),
    );
    final chain = data.first.estimate(200, 50, next: data.last);
    expect(chain.transition, isTrue);
    expect(chain.seconds, closeTo(1.2 + 44 / 210, .0001));
    expect(data.first.estimate(200, 66, next: data.last).seconds, isNull);
    expect(data.last.at(65), 210);
    expect(data.last.at(66), 0);
  });

  test(
    'First impact is instant and cooldown only follows completed bursts',
    () {
      final gun = FireMode({
        'kind': 'burst',
        'damage': 25,
        'rpm': 600,
        'burst': 3,
        'pause': .25,
        'capacity': 6,
      });
      expect(gun.estimate(25, 0).seconds, 0);
      expect(gun.estimate(75, 0).seconds, closeTo(.2, .0001));
      expect(gun.estimate(100, 0).seconds, closeTo(.55, .0001));
      expect(gun.estimate(200, 0).seconds, isNull);
    },
  );
  test('Every packaged mode and thumbnail is usable', () {
    for (final shot in weapons.values) {
      for (final m in shot) {
        final profile = FireMode(m);
        expect(profile.dps.isFinite && profile.damage > 0, isTrue);
        for (final d in [0.0, 40.0, 200.0, 1200.0]) {
          final r = profile.estimate(100, d);
          expect(
            r.seconds == null || (r.seconds!.isFinite && r.seconds! >= 0),
            isTrue,
          );
        }
      }
    }
    for (final value in photos.values) {
      expect(File('assets/inventory/$value.webp').existsSync(), isTrue);
    }
  });
}
