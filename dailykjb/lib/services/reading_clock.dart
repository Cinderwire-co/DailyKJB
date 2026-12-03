import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The time spent with a day's reading, by plan day. It runs while the day's
/// reading is open, and while anything opened from it is (a study, a cross
/// reference, a passage), and is kept when the reading is closed: coming back
/// goes on from there, not from the start. Focus Mode's "Keep reading" counts
/// down what's left of the time it asks for.
class ReadingClock {
  ReadingClock._();
  static final i = ReadingClock._();

  static const _key = 'reading_clock';
  final _seconds = <int, int>{};
  Future<void>? _loading;

  Future<void> load() => _loading ??= () async {
    try {
      final s = (await SharedPreferences.getInstance()).getString(_key);
      if (s == null) return;
      (jsonDecode(s) as Map).forEach((k, v) {
        final day = int.tryParse('$k');
        if (day != null && v is num) _seconds[day] = v.toInt();
      });
    } catch (_) {}
  }();

  int seconds(int day) => _seconds[day] ?? 0;

  /// A second more with the day's reading; kept every ten.
  void tick(int day) {
    final n = _seconds[day] = seconds(day) + 1;
    if (n % 10 == 0) save();
  }

  /// Kept: the ten latest days of the plan, plenty for catching up.
  Future<void> save() async {
    final days = _seconds.keys.toList()..sort();
    for (final d in days.take(days.length > 10 ? days.length - 10 : 0)) {
      _seconds.remove(d);
    }
    try {
      await (await SharedPreferences.getInstance()).setString(
        _key,
        jsonEncode({for (final e in _seconds.entries) '${e.key}': e.value}),
      );
    } catch (_) {}
  }
}
