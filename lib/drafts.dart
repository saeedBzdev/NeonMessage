/// Per-conversation composer drafts (unsent text), iOS-style.
///
/// Pure Dart so it is unit tested (test/drafts_test.dart). Persistence is
/// injected: the app wires [DraftStore.onPersist] to SettingsBridge (key
/// `drafts`, JSON) and mirrors each draft into Android's own SMS provider
/// draft through the "saveDraft" channel method (best effort).
library;

import 'dart:convert';

class Draft {
  final String text;

  /// Epoch millis of the last edit.
  final int at;
  const Draft(this.text, this.at);
}

class DraftStore {
  DraftStore({this.onPersist, int Function()? clock})
      : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  /// Called with the encoded JSON after every change.
  void Function(String json)? onPersist;
  final int Function() _clock;
  final Map<String, Draft> _drafts = {};

  /// Stable key for a conversation: digits of the first address, last 9
  /// (so +98912…, 0912… and 912… are the same thread), otherwise the
  /// lower-cased address (short codes / alphanumeric senders).
  static String keyFor(String address) {
    final first = address.split(',').first.trim();
    final digits = first.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return first.toLowerCase();
    return digits.length > 9 ? digits.substring(digits.length - 9) : digits;
  }

  bool get isEmpty => _drafts.isEmpty;
  int get length => _drafts.length;

  Draft? of(String address) =>
      address.trim().isEmpty ? null : _drafts[keyFor(address)];

  String textOf(String address) => of(address)?.text ?? '';

  /// Saves [text] for [address]; whitespace-only text clears the draft.
  /// Returns true when something changed.
  bool save(String address, String text) {
    if (address.trim().isEmpty) return false;
    final key = keyFor(address);
    if (text.trim().isEmpty) return clear(address);
    final old = _drafts[key];
    if (old != null && old.text == text) return false;
    _drafts[key] = Draft(text, _clock());
    _persist();
    return true;
  }

  bool clear(String address) {
    if (address.trim().isEmpty) return false;
    final removed = _drafts.remove(keyFor(address)) != null;
    if (removed) _persist();
    return removed;
  }

  void _persist() => onPersist?.call(encode());

  String encode() => jsonEncode({
        for (final e in _drafts.entries) e.key: {'t': e.value.text, 'at': e.value.at},
      });

  /// Replaces the store with [raw] (as produced by [encode]); bad input
  /// leaves an empty store instead of throwing.
  void loadFrom(Object? raw) {
    _drafts.clear();
    if (raw is! String || raw.isEmpty) return;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return;
      m.forEach((k, v) {
        if (v is Map && v['t'] is String && (v['t'] as String).trim().isNotEmpty) {
          _drafts['$k'] =
              Draft(v['t'] as String, (v['at'] as num?)?.toInt() ?? 0);
        }
      });
    } catch (_) {
      _drafts.clear();
    }
  }

  /// One-line preview: newlines folded, trimmed, capped at [max] chars.
  static String preview(String text, {int max = 120}) {
    final one = text.replaceAll(RegExp(r'\s*\n\s*'), ' ').trim();
    return one.length <= max ? one : '${one.substring(0, max)}…';
  }
}
