import 'package:flutter/foundation.dart';
import 'package:malssi/core/services/local_store.dart';

typedef HistoryRow = Map<String, Object?>;

/// 씨앗과 열매가 각각 독립적으로 복구·저장한다 (#275).
class HistoryStore<T> {
  HistoryStore(this.store, this.key, this.decode, this.id);

  final LocalStore store;
  final String key;
  final T Function(HistoryRow) decode;
  final String Function(T) id;
  Future<void> _pending = Future.value();
  bool _writable = false;
  bool _recovering = false;
  String get _recovery => '${key}RecoveryV1';
  String get _backup => '${key}Backup';

  Map<String, T> _parse(List<HistoryRow> rows) {
    final parsed = <String, T>{};
    for (final row in rows) {
      try {
        final value = decode(row);
        final name = id(value);
        if (name.isNotEmpty) parsed[name] = value;
      } catch (_) {
        // 잘못된 항목 하나가 다른 날짜의 복원을 막지 않는다.
      }
    }
    return parsed;
  }

  Future<List<T>?> load() async {
    await _pending;
    _writable = false;
    final prefs = store is PrefsLocalStore ? store as PrefsLocalStore : null;
    if (prefs != null && prefs.historySchema != 1) {
      debugPrint('Unsupported history schema: $key');
      return null;
    }
    // 손상 원본은 보존한다. 복구 이후 편집한 기록이 원본보다 우선한다.
    _recovering = prefs?.contains(_recovery) ?? false;
    final source = _recovering ? _recovery : key;
    Map<String, T> valid = {};
    try {
      final rows = await store.readList(source);
      valid = _parse(rows);
      if (valid.length == rows.length && (prefs?.contains(source) ?? true)) {
        _writable = true;
        return valid.values.toList();
      }
      if (prefs != null &&
          !prefs.contains(source) &&
          !prefs.contains(_backup)) {
        _writable = true;
        return [];
      }
    } catch (_) {
      // 원본을 덮어쓰지 않고 백업을 검사한다.
    }
    debugPrint('History restore: $key, checking backup');
    try {
      final rows = await store.readList(_backup);
      final backup = _parse(rows);
      // 정상 복원된 최신 레코드가 우선한다.
      valid = {...backup, ...valid};
      if (valid.isNotEmpty && backup.length == rows.length) {
        _recovering = true;
        _writable = true;
      }
    } catch (_) {
      debugPrint('History backup unavailable: $key');
    }
    return valid.isEmpty ? null : valid.values.toList();
  }

  Future<void> save(List<HistoryRow> snapshot) {
    final write = _pending.then((_) async {
      if (!_writable) return;
      if (store case final PrefsLocalStore prefs) {
        await prefs.markHistorySchema();
      }
      await store.writeList(_recovering ? _recovery : key, snapshot);
      await store.writeList(_backup, snapshot);
    });
    _pending = write.catchError((Object _) {
      debugPrint('History write failed: $key');
    });
    return write;
  }
}
