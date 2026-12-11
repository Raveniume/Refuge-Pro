import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../app_api.dart';

typedef RecordMap = Map<String, dynamic>;
List<RecordMap> records(dynamic value) => value is List
    ? value.whereType<RecordMap>().toList(growable: false)
    : const [];
String field(RecordMap row, String key, [String otherwise = '']) {
  final value = row[key]?.toString().trim();
  return value == null || value.isEmpty ? otherwise : value;
}

String errorText(Object error) {
  if (error is PlatformException) return error.message ?? '读取失败，请重试';
  return error.toString();
}

/// Latest selection wins even when a previous repository request finishes later.
/// A failed manual refresh leaves a successful snapshot on screen.
class CatalogPageState extends ChangeNotifier {
  CatalogPageState(this.method);
  final String method;
  List<RecordMap> rows = [];
  RecordMap metadata = {};
  RecordMap _args = {};
  int _generation = 0;
  bool busy = false, refreshed = false;
  String? error;
  int get total => metadata['total'] as int? ?? rows.length;
  bool get hasMore => rows.length < total;

  Future<void> select(RecordMap args, {bool revalidate = false}) async {
    _args = args;
    rows = [];
    metadata = {};
    final generation = _generation + 1;
    await _fetch(refresh: false, append: false);
    if (revalidate && generation == _generation) await refresh();
  }

  Future<void> relabel() =>
      _fetch(refresh: false, append: false, keepPageCount: true);

  Future<void> refresh() async {
    if (!busy) await _fetch(refresh: true, append: false);
  }

  Future<void> next() async {
    if (hasMore && !busy) await _fetch(refresh: false, append: true);
  }

  Future<void> _fetch({
    required bool refresh,
    required bool append,
    bool keepPageCount = false,
  }) async {
    final generation = ++_generation;
    busy = true;
    error = null;
    refreshed = false;
    notifyListeners();
    try {
      final result = await appMap(method, {
        ..._args,
        'offset': append ? rows.length : 0,
        'limit': 40,
        'refresh': refresh,
      });
      if (generation != _generation) return;
      final page = records(result['rows']);
      if (append && page.isEmpty && rows.length < (result['total'] ?? 0)) {
        throw StateError('来源没有返回下一页，请刷新后重试');
      }
      if (refresh || keepPageCount) {
        final size = result['total'] as int? ?? page.length;
        final refreshedRows = [...page];
        while (refreshedRows.length < rows.length &&
            refreshedRows.length < size) {
          final tail = await appMap(method, {
            ..._args,
            'offset': refreshedRows.length,
            'limit': 40,
            'refresh': false,
          });
          if (generation != _generation) return;
          final next = records(tail['rows']);
          if (next.isEmpty) throw StateError('列表已变更，请重试');
          refreshedRows.addAll(next);
        }
        rows = refreshedRows;
      } else {
        rows = append ? [...rows, ...page] : page;
      }
      metadata = result;
      refreshed = refresh;
    } catch (e) {
      if (generation == _generation) error = errorText(e);
    } finally {
      if (generation == _generation) {
        busy = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    ++_generation;
    super.dispose();
  }
}
