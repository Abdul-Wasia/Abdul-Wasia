import 'dart:typed_data';

import 'api_service.dart';

/// Authenticated online data only. This repository never opens the demo DB.
class LiveRepository {
  LiveRepository(this.api);
  final ApiService api;
  final Map<String, Map<String, dynamic>> _cache = {};
  int _generation = 0;
  static const prefix = '/api/mobile/v1';

  void clearCache() {
    _generation++;
    _cache.clear();
    api.invalidatePendingRequests();
  }

  Future<Map<String, dynamic>> catalog() => api.getJson('$prefix/modules');

  Future<Map<String, dynamic>> module(
    String id,
    Map<String, String> query,
  ) async {
    final generation = _generation;
    final entries = query.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final key = '$id?${Uri(queryParameters: Map.fromEntries(entries)).query}';
    try {
      final data = await api.getJson(
        '$prefix/modules/${Uri.encodeComponent(id)}',
        query: query,
      );
      final result = {...data, 'cached_at': DateTime.now().toIso8601String()};
      if (generation != _generation) {
        throw ApiException('Your workspace changed. Reload this screen.', 409);
      }
      _cache[key] = result;
      return result;
    } on ApiException catch (error) {
      if ((error.statusCode == 0 || error.statusCode == 408) &&
          _cache.containsKey(key)) {
        return {..._cache[key]!, 'read_only_cache': true};
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> act(
    String module,
    String action,
    Map<String, dynamic> values,
    Map<String, ({String name, Uint8List bytes})> files,
  ) async {
    final path =
        '$prefix/modules/${Uri.encodeComponent(module)}/actions/${Uri.encodeComponent(action)}';
    final result = files.isEmpty
        ? await api.postJson(path, values)
        : await api.upload(path, values, files);
    // All module reads may depend on this mutation (e.g. fees and dashboards).
    clearCache();
    return result;
  }

  Future<({Uint8List bytes, String? fileName})> file(
    String kind,
    Map<String, String> args,
  ) => api.download('$prefix/files/${Uri.encodeComponent(kind)}', args);
}
