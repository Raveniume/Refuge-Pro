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
    if (revalidate && generation == _generation)
      await _fetch(refresh: true, append: false, automatic: true);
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
    bool automatic = false,
  }) async {
    final generation = ++_generation;
    busy = true;
    error = null;
    refreshed = false;
    notifyListeners();
    try {
      void checkPage(
        RecordMap source,
        List<RecordMap> previous,
        List<RecordMap> page,
      ) {
        if (source['pageToken'] == null) return;
        final ids = previous.map((entry) => entry['id']).toSet();
        if (page.any((entry) => entry['id'] == null || !ids.add(entry['id']))) {
          throw StateError('蓝图列表已变更，请重试');
        }
      }

      final result = await appMap(method, {
        ..._args,
        if (automatic) 'automatic': true,
        if (append && metadata['pageToken'] != null)
          'pageToken': metadata['pageToken'],
        'offset': append ? rows.length : 0,
        'limit': 40,
        'refresh': refresh,
      });
      if (generation != _generation) return;
      final page = records(result['rows']);
      if (append && metadata['pageToken'] != result['pageToken']) {
        throw StateError('蓝图列表已变更，请重试');
      }
      checkPage(result, append ? rows : const [], page);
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
            if (result['pageToken'] != null) 'pageToken': result['pageToken'],
            'offset': refreshedRows.length,
            'limit': 40,
            'refresh': false,
          });
          if (generation != _generation) return;
          if (tail['pageToken'] != result['pageToken']) {
            throw StateError('蓝图列表已变更，请重试');
          }
          final next = records(tail['rows']);
          checkPage(tail, refreshedRows, next);
          if (next.isEmpty) throw StateError('列表已变更，请重试');
          refreshedRows.addAll(next);
        }
        rows = refreshedRows;
      } else {
        rows = append ? [...rows, ...page] : page;
      }
      metadata = result;
      refreshed = refresh && !automatic;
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
