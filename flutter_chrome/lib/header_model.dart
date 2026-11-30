import 'dart:ui';

typedef WireMap = Map<dynamic, dynamic>;

double _number(Object? value, [double fallback = 0]) =>
    value is num ? value.toDouble() : fallback;

class HeaderItem {
  HeaderItem.fromWire(WireMap item)
    : id = item['id'] as String,
      label = item['label'] as String,
      icon = item['icon'] as String?,
      checked = item['checked'] as bool?,
      enabled = item['enabled'] != false,
      badge = (item['badge'] as num?)?.toInt() ?? 0,
      children = (item['children'] as List? ?? const [])
          .whereType<WireMap>()
          .map(HeaderItem.fromWire)
          .toList();
  final String id;
  final String label;
  final String? icon;
  final bool? checked;
  final bool enabled;
  final int badge;
  final List<HeaderItem> children;
}

class HeaderModel {
  HeaderModel.fromWire(WireMap map)
    : id = map['id'] as String,
      challenge = map['kind'] == 'inputField'
          ? ChallengeModel.fromWire(map)
          : null,
      bounds = Rect.fromLTWH(
        _number(map['x']),
        _number(map['y']),
        _number(map['width']),
        _number(map['height']),
      ),
      clipTop = _number(map['clipTop'], double.negativeInfinity),
      clipBottom = _number(map['clipBottom'], double.infinity),
      anchorLeft = _number(map['anchorLeft'], _number(map['x'])),
      expanded = map['expanded'] == true,
      query = map['query'] as String? ?? '',
      searchLabel = map['searchLabel'] as String?,
      moreLabel = map['moreLabel'] as String? ?? '更多操作',
      actions = (map['actions'] as List? ?? const [])
          .whereType<WireMap>()
          .map(HeaderItem.fromWire)
          .toList(),
      menu = (map['menu'] as List? ?? const [])
          .whereType<WireMap>()
          .map(HeaderItem.fromWire)
          .toList();
  final String id;
  final ChallengeModel? challenge;
  final Rect bounds;
  final double clipTop;
  final double clipBottom;
  final double anchorLeft;
  final bool expanded;
  final String query;
  final String? searchLabel;
  final String moreLabel;
  final List<HeaderItem> actions;
  final List<HeaderItem> menu;
}

class ChallengeModel {
  ChallengeModel.fromWire(WireMap map)
    : value = map['value'] as String? ?? '',
      label = map['label'] as String? ?? '验证码',
      placeholder = map['placeholder'] as String? ?? '',
      credentials = map['credentials'] == true,
      oneTimeCode = map['oneTimeCode'] == true || map['numeric'] == true,
      enabled = map['enabled'] != false,
      autofocus = map['autofocus'] == true,
      reset = (map['reset'] as num?)?.toInt() ?? 0;
  final String value, label, placeholder;
  final bool credentials, oneTimeCode, enabled, autofocus;
  final int reset;
}
