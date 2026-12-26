import 'dart:math' as math;

enum ArmorPreset {
  light(.80),
  medium(.70),
  heavy(.60);

  const ArmorPreset(this.multiplier);
  final double multiplier;
}

enum HitRegion {
  head(1.5),
  torso(1),
  limbs(.8);

  const HitRegion(this.multiplier);
  final double multiplier;
}

class FireResult {
  const FireResult(
    this.damage,
    this.shots,
    this.seconds, {
    this.transition = false,
  });
  final double damage;
  final int? shots;
  final double? seconds;
  final bool transition;
}

class FireMode {
  FireMode(Map<dynamic, dynamic> row)
    : alternate = row['alternate'] is Map
          ? FireMode(row['alternate'] as Map)
          : null,
      kind = row['kind'] as String,
      damage = (row['damage'] as num).toDouble(),
      reach = (row['reach'] as num? ?? 0).toDouble(),
      rate = (row['rpm'] as num? ?? 0).toDouble(),
      heat = (row['heat'] as num? ?? 0).toDouble(),
      heatCost = (row['heatCost'] as num? ?? 0).toDouble(),
      threshold = (row['threshold'] as num? ?? 0).toDouble(),
      count = (row['burst'] as num? ?? 1).toInt(),
      pellets = (row['pellets'] as num? ?? 1).toInt(),
      pause = (row['pause'] as num? ?? 0).toDouble(),
      charge = (row['charge'] as num? ?? 0).toDouble(),
      capacity = (row['capacity'] as num? ?? 0).toInt(),
      cost = (row['cost'] as num? ?? 1).toDouble(),
      switchAt = (row['switch'] as num? ?? 0).toInt(),
      curve = (row['curve'] as List? ?? [])
          .map((e) => (e as num).toDouble())
          .toList();
  final FireMode? alternate;
  final String kind;
  final double damage,
      reach,
      rate,
      threshold,
      heat,
      heatCost,
      pause,
      charge,
      cost;
  final int count, pellets, capacity, switchAt;
  final List<double> curve;
  bool get beam => kind == 'beam';
  bool get falloff => curve.length == 4 && curve[3] > curve[1] && curve[0] > 0;
  double get interval => rate > 0 ? 60 / rate : 0;
  double get dps =>
      beam ? damage : damage / (interval + pause / count + charge);
  double dpsAt(double meters) {
    final other = alternate;
    return other == null
        ? dps * at(meters) / damage
        : (at(meters) + other.at(meters)) / (2 * interval);
  }

  double at(double meters) {
    if (reach > 0 && meters > reach) return 0;
    if (!falloff) return damage;
    final f = ((meters - curve[1]) / (curve[3] - curve[1])).clamp(0.0, 1.0);
    return curve[0] + (curve[2] - curve[0]) * f;
  }

  // First impact is t=0. Apply torso resistance to each stage, including the beam.
  FireResult estimate(
    int health,
    double meters, {
    FireMode? next,
    ArmorPreset? armor,
    HitRegion region = HitRegion.torso,
  }) {
    final factor = (armor?.multiplier ?? 1) * region.multiplier;
    final hit = at(meters) * factor;
    if (hit <= 0 || health <= 0) return FireResult(hit, null, null);
    if (beam) {
      final duration = health / hit;
      return FireResult(
        hit,
        null,
        heat * duration <= 100 - threshold ? duration : null,
      );
    }
    final other = alternate;
    if (other != null) {
      final pair = hit + other.at(meters) * factor;
      final pairs = ((health - 1e-9) / pair).floor();
      final total = pairs * 2 + (pairs * pair + hit >= health - 1e-9 ? 1 : 2);
      final spent = ((total + 1) ~/ 2) * cost + (total ~/ 2) * other.cost;
      return FireResult(
        hit,
        total,
        rate <= 0 || capacity > 0 && spent > capacity
            ? null
            : (total - 1) * interval,
      );
    }
    final shots = math.max(1, (health / hit - 1e-9).ceil());
    if (rate <= 0 ||
        (capacity > 0 && cost * shots > capacity) ||
        heatCost * shots > 100 ||
        (shots - 1) * heat >= 100)
      return FireResult(hit, shots, null);
    if (switchAt > 0 && shots > switchAt) {
      if (next == null || !next.beam || next.at(meters) <= 0)
        return FireResult(hit, null, null);
      final beamSeconds =
          (health - switchAt * hit) / (next.at(meters) * factor);
      final time = switchAt * interval + beamSeconds;
      return FireResult(
        hit,
        switchAt,
        switchAt * heat + next.heat * beamSeconds <= 100 ? time : null,
        transition: true,
      );
    }
    final gaps = shots - 1;
    return FireResult(
      hit,
      shots,
      gaps * (interval + charge) + (gaps ~/ count) * pause,
    );
  }
}
