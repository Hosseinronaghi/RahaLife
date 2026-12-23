import '../native/core.dart';
import 'dart:convert';

enum ClockOrder { equal, before, after, concurrent }

Map<String, int> decodeClock(String raw, String device, int version) {
  final values = Map<String, dynamic>.from(jsonDecode(raw) as Map);
  if (values.isEmpty) return {device: version};
  return values.map((key, value) => MapEntry(key, (value as num).toInt()));
}

ClockOrder compareClocks(Map<String, int> a, Map<String, int> b) {
  var mask = 0;
  for (final key in {...a.keys, ...b.keys}) {
    final left = a[key] ?? 0, right = b[key] ?? 0;
    mask = evaluate(5, mask, left, right) ??
        (mask | (left < right ? 1 : left > right ? 2 : 0));
    if (mask == 3) return ClockOrder.concurrent;
  }
  return switch (mask) {
    0 => ClockOrder.equal,
    1 => ClockOrder.before,
    2 => ClockOrder.after,
    _ => throw StateError('Unknown clock result'),
  };
}

Map<String, int> joinClocks(Map<String, int> a, Map<String, int> b) => {
  for (final key in {...a.keys, ...b.keys})
    key: (a[key] ?? 0) > (b[key] ?? 0) ? a[key]! : (b[key] ?? 0),
};
