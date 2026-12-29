import '../catalog_query.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../app_api.dart';

typedef StoreRow = Map<String, dynamic>;
List<StoreRow> storeRows(dynamic value) =>
    (value as List? ?? const []).cast<StoreRow>();
String storeMoney(int cents, [String currency = 'USD']) =>
    '${currency == 'USD' ? r'$' : '$currency '}${(cents / 100).toStringAsFixed(cents % 100 == 0 ? 0 : 2)}';
String storeError(Object error) =>
    error is PlatformException ? error.message ?? '暂时无法读取数据' : error.toString();

class StoreController extends ChangeNotifier {
  StoreController({this.onSessionExpired}) {
    _scopeEvents = _publicCatalog.stream.listen(_loadPublicCache);
  }
  static final _publicCatalog = StreamController<String>.broadcast();
  static void restrictToPublic(String owner) => _publicCatalog.add(owner);
  late final StreamSubscription<String> _scopeEvents;
  bool resolvingPublicAccess = false;
  Future<void> _loadPublicCache(String owner) async {
    if (closed || audience != owner) return;
    ++_namesRevision;
    // Hide the old rows immediately while the anonymous snapshot hydrates.
    _details.clear();
    audience = 'public';
    resolvingPublicAccess = true;
    products = [];
    filter();
    try {
      final cached = await appMap('store.products', {'mode': 'cache'});
      if (closed ||
          cached['audience'] != 'public' ||
          audience != 'public' ||
          products.isNotEmpty)
        return;
      products = storeRows(cached['products']);
      if (_useTranslated case final translated?) {
        useItemNames(translated);
      } else {
        filter();
      }
    } on PlatformException {
      // The public network read can still populate the list.
    } finally {
      if (!closed && resolvingPublicAccess) {
        resolvingPublicAccess = false;
        notifyListeners();
      }
    }
  }

  final VoidCallback? onSessionExpired;
  bool throttled = false;
  String? audience;
  // Keep the richer copy with the current catalogue, scoped by audience,
  // language, dictionary and exact SKU. Never reuse purchase information.
  final _details = <(String?, String, Object), StoreRow>{};
  StoreRow cachedDetail(String id, Object language) =>
      _details[(audience, id, language)] ?? const {};
  void rememberDetail(String id, Object language, StoreRow detail) {
    if (closed || resolvingPublicAccess || !products.any((p) => p['id'] == id))
      return;
    _details[(audience, id, language)] = {
      for (final key in [
        'manufacturer',
        'details',
        'description',
        'descriptionHeading',
        'originalOffer',
        'images',
        'wikiShips',
      ])
        if (detail.containsKey(key)) key: detail[key],
    };
    final maker = detail['manufacturer'];
    if (maker is! String || maker.isEmpty) return;
    final row = products.firstWhere((r) => r['id'] == id);
    if (row['manufacturer'] == maker) return;
    products = [
      for (final p in products)
        if (p['id'] == id) {...p, 'manufacturer': maker} else p,
    ];
    filter();
  }

  List<StoreRow> products = [], visible = [];
  Map<String, int> visibleIndex = {};
  List<String> categories = ['舰船', '涂装', '装备', '游戏包', '载具', '组合包', '订阅'];
  String category = '舰船', search = '', order = '默认', band = '全部';
  bool warbondOnly = false, loading = true, closed = false;
  bool manualFailed = false;
  int discounts = 0, revision = 0;
  String? error;

  void filter({
    String? category,
    String? query,
    String? order,
    String? band,
    bool? warbond,
  }) {
    this.category = category ?? this.category;
    search = query ?? search;
    this.order = order ?? this.order;
    this.band = band ?? this.band;
    warbondOnly = warbond ?? warbondOnly;
    final q = CatalogQuery(search);
    visible = products.where((p) {
      final price = p['price'] as int;
      return p['category'] == this.category &&
          (!warbondOnly || p['warbond'] == true) &&
          q.matches([
            p['name'],
            p['alias'],
            p['title'],
            p['metadata'],
            p['manufacturer'] ?? '',
            p['description'],
            p['originalMetadata'],
            p['translatedMetadata'],
            p['id'],
          ]) &&
          (this.band == '全部' ||
              (this.band == '0–100' && price <= 10000) ||
              (this.band == '100–500' && price > 10000 && price <= 50000) ||
              (this.band == '500+' && price > 50000));
    }).toList();
    if (this.order == '默认' && q.isNotEmpty) {
      // RSI excerpts often use "galaxy" as a common noun. Keep the official
      // order within each group and put actual name hits before prose hits.
      final names = <StoreRow>[], other = <StoreRow>[];
      for (final p in visible) {
        final titleHit = q.matches([p['name'], p['alias'], p['title']]);
        (titleHit ? names : other).add(p);
      }
      visible = names..addAll(other);
    } else if (this.order != '默认') {
      visible.sort((a, b) {
        final price = (a['price'] as int).compareTo(b['price'] as int);
        return price == 0
            ? (a['title'] as String).compareTo(b['title'])
            : this.order == '价格从高到低'
            ? -price
            : price;
      });
    }
    visibleIndex = {
      for (var i = 0; i < visible.length; i++) visible[i]['id'] as String: i,
    };
    notifyListeners();
  }

  bool? _useTranslated;
  int _namesRevision = 0;

  void useItemNames(bool translated) {
    _useTranslated = translated;
    products = [
      for (final product in products)
        {
          ...product,
          'title': product[translated ? 'alias' : 'name'] ?? product['title'],
          'metadata':
              product[translated ? 'translatedMetadata' : 'originalMetadata'] ??
              product['metadata'],
        },
    ];
    filter();
  }

  Future<void> relabel(bool translated) async {
    final token = ++_namesRevision;
    useItemNames(translated);
    try {
      final data = await appMap('store.products', {'mode': 'cache'});
      if (closed || token != _namesRevision) return;
      final scope = data['audience'] as String?;
      if (scope != audience) {
        _details.clear();
        audience = scope;
        products = storeRows(data['products']);
        useItemNames(translated);
        return;
      }
      final current = {
        for (final row in storeRows(data['products'])) row['id']: row,
      };
      products = [
        for (final row in products)
          {
            ...row,
            if (current[row['id']] case final cached?) ...{
              'alias': cached['alias'],
              'translatedMetadata': cached['translatedMetadata'],
            },
          },
      ];
      useItemNames(translated);
    } on Exception {
      // Names from the previous snapshot remain usable.
    }
  }

  Future<void> load({bool refresh = false}) async {
    final id = ++revision;
    unawaited(loadDiscounts(automatic: !refresh));
    manualFailed = false;
    loading = true;
    error = null;
    notifyListeners();
    bool active() => !closed && revision == id;
    void accept(StoreRow data) {
      resolvingPublicAccess = false;
      if (audience != data['audience']) _details.clear();
      audience = data['audience'] as String?;
      categories = (data['categories'] as List).cast<String>();
      products = storeRows(data['products']);
      if (_useTranslated case final translated?) {
        useItemNames(translated);
      } else {
        filter();
      }
    }

    try {
      {
        final cached = await appMap('store.products', {'mode': 'cache'});
        if (!active()) return;
        if (cached['audience'] != audience ||
            products.isEmpty && storeRows(cached['products']).isNotEmpty) {
          accept(cached);
        }
        // A return visit may reuse the last complete directory. A pull or
        // hourly check always reaches the online read.
        if (!refresh &&
            cached['recentlyChecked'] == true &&
            products.isNotEmpty) {
          throttled = false;
          return;
        }
      }
      final data = await appMap('store.products', {'mode': 'refresh'});
      if (active()) {
        throttled = false;
        manualFailed = refresh && data['online'] == false;
        if (!manualFailed || products.isEmpty || audience != data['audience'])
          accept(data);
      }
    } catch (e) {
      if (active()) {
        manualFailed = refresh;
        throttled = e is PlatformException && e.code == 'rsi_store_throttled';
        error = storeError(e);
        if (e is PlatformException && e.code == 'rsi_session_expired')
          onSessionExpired?.call();
      }
    } finally {
      if (active()) {
        loading = false;
        notifyListeners();
      }
    }
  }

  int _discountRequest = 0;

  Future<void> loadDiscounts({
    bool refresh = true,
    bool automatic = false,
  }) async {
    final ticket = ++_discountRequest;
    for (final live in [false, if (refresh) true]) {
      try {
        final data = await appMap('store.discountCount', {
          'refresh': live,
          if (automatic && live) 'automatic': true,
        });
        if (closed || ticket != _discountRequest) return;
        final count = data['count'];
        if (count is int && count != discounts) {
          discounts = count;
          notifyListeners();
        }
      } on PlatformException {
        // A catalog timeout does not mean that there are zero discounted ships.
        if (closed || ticket != _discountRequest) return;
      }
    }
  }

  @override
  void dispose() {
    closed = true;
    _scopeEvents.cancel();
    super.dispose();
  }
}
