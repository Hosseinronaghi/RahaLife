import 'cycle_log.dart';

class CycleContext {
  const CycleContext({this.mode = 0, this.since});
  final int mode;
  final DateTime? since;
  factory CycleContext.read(Map<String, dynamic> row) {
    final value = row['mode'];
    if (value is! int || value < 0 || value > 5) {
      throw const FormatException('Invalid tracking mode');
    }
    return CycleContext(
      mode: value,
      since: DateTime.parse(row['since'] as String),
    );
  }
  List<CycleLog> usable(Iterable<CycleLog> logs) => mode == 0
      ? logs
            .where((e) => since == null || !e.startDate.isBefore(since!))
            .toList()
      : [];
}
