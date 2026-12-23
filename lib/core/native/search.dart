import 'core.dart';

final _variants = RegExp(r'[ـكى-٩۰-۹‌]');
final _spaces = RegExp(r'\s+');
final _cache = <int, String>{};

/// Normalize only a temporary search key. Never modify stored titles or bodies.
String searchKey(String text) => text.toLowerCase().replaceAllMapped(_variants, (match) {
  final code = match[0]!.codeUnitAt(0);
  return _cache.putIfAbsent(code, () {
    final value = evaluate(7, code, 0) ?? switch (code) {
      0x064a || 0x0649 => 0x06cc,
      0x0643 => 0x06a9,
      >= 0x0660 && <= 0x0669 => code - 0x0660 + 48,
      >= 0x06f0 && <= 0x06f9 => code - 0x06f0 + 48,
      0x200c => 32,
      0x0640 || >= 0x064b && <= 0x065f => 0,
      _ => code,
    };
    return value == 0 ? '' : String.fromCharCode(value);
  });
}).replaceAll(_spaces, ' ').trim();
