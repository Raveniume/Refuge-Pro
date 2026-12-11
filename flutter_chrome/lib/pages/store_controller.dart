import '../catalog_query.dart';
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
  StoreController({this.onSessionExpired});
  final VoidCallback? onSessionExpired;
  bool throttled = false;
  List<StoreRow> products = [], visible = [];
  Map<String, int> visibleIndex = {};
  List<String> categories = ['舰船', '涂装', '装备', '游戏包', '载具', '组合包', '订阅'];
  String category = '舰船', search = '', order = '默认', band = '全部';
  bool warbondOnly = false, loading = true, closed = false;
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
    if (this.order != '默认') {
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
    loading = true;
    error = null;
    notifyListeners();
    bool active() => !closed && revision == id;
    void accept(StoreRow data) {
      categories = (data['categories'] as List).cast<String>();
      products = storeRows(data['products']);
      if (_useTranslated case final translated?) {
        useItemNames(translated);
      } else {
        filter();
      }
    }

    try {
      if (products.isEmpty) {
        final cached = await appMap('store.products', {'mode': 'cache'});
        if (!active()) return;
        if (storeRows(cached['products']).isNotEmpty) accept(cached);
      }
      final data = await appMap('store.products', {'mode': 'refresh'});
      if (active()) {
        throttled = false;
        accept(data);
      }
    } catch (e) {
      if (active()) {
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

  Future<void> loadDiscounts() async {
    try {
      final data = await appMap('store.discountCount');
      if (!closed) {
        discounts = data['count'] as int;
        notifyListeners();
      }
    } catch (_) {
      /* The main catalog stays available independently. */
    }
  }

  @override
  void dispose() {
    closed = true;
    super.dispose();
  }
}
