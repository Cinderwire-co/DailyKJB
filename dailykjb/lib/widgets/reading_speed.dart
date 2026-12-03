import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../bible/kjb.dart';
import '../providers/app_provider.dart';
import '../ui/kit.dart';
import '../ui/theme.dart';

/// How quickly someone reads, measured on Psalm 1: Start, read it at an
/// everyday pace, Done. It sets each day's "about N minutes" and the time
/// Focus Mode asks for with the reading. The psalm stays veiled until Start,
/// so it can't be read ahead.
class ReadingSpeedTest extends StatefulWidget {
  const ReadingSpeedTest({
    super.key,
    required this.onMeasured,
    this.dayWords,
    this.onDone,
  });

  final ValueChanged<int> onMeasured;
  final int? dayWords; // a day's reading, to say how long it would take
  final VoidCallback? onDone; // in a sheet: closes it

  /// Words a minute, 100 to 450: a Done tapped at once can't make the time
  /// Focus Mode asks for nothing, nor a pause make it an hour.
  static int wpmFor(int words, Duration took) {
    final minutes = took.inMilliseconds / 60000;
    if (minutes <= 0) return 450;
    return (words / minutes).round().clamp(100, 450);
  }

  @override
  State<ReadingSpeedTest> createState() => _ReadingSpeedTestState();
}

class _ReadingSpeedTestState extends State<ReadingSpeedTest> {
  final _watch = Stopwatch();
  bool _reading = false, _quick = false;
  int? _wpm;

  List<String> get _psalm => Kjb.verses(19, 1);
  int get _words => _psalm.fold(0, (n, v) => n + v.split(' ').length);

  void _start() {
    HapticFeedback.selectionClick();
    _watch
      ..reset()
      ..start();
    setState(() {
      _reading = true;
      _quick = false;
      _wpm = null;
    });
  }

  void _done() {
    // Six verses can't be read in a few seconds: likely a slip
    if (_watch.elapsed < const Duration(seconds: 6)) {
      setState(() => _quick = true);
      return;
    }
    _watch.stop();
    HapticFeedback.mediumImpact();
    final wpm = ReadingSpeedTest.wpmFor(_words, _watch.elapsed);
    setState(() {
      _reading = false;
      _wpm = wpm;
    });
    widget.onMeasured(wpm);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.parch;
    return FutureBuilder(
      future: Kjb.load(),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox(height: 200, child: Waiting());
        }
        final veiled = !_reading && _wpm == null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Label('Psalm 1', color: p.accent),
                  const SizedBox(height: 10),
                  ImageFiltered(
                    enabled: veiled,
                    imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          for (final (i, v) in _psalm.indexed) ...[
                            TextSpan(
                              text: '${i + 1} ',
                              style: TextStyle(
                                fontFamily: Parchment.caps,
                                fontSize: 11,
                                color: p.accent,
                              ),
                            ),
                            TextSpan(text: '$v '),
                          ],
                        ],
                      ),
                      style: TextStyle(
                        fontFamily: Parchment.serif,
                        fontSize: 18,
                        height: 1.5,
                        color: p.inkStrong,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (_wpm case final wpm?) ...[
              Center(
                child: Text('About $wpm words a minute', style: p.title(21)),
              ),
              if (widget.dayWords case final words? when words > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'A day of ${NumberFormat.decimalPattern().format(words)} words: about ${(words / wpm).ceil()} minutes.',
                    textAlign: TextAlign.center,
                    style: p.small,
                  ),
                ),
              const SizedBox(height: 14),
              if (widget.onDone != null) ...[
                ParchButton(
                  'Done',
                  kind: Btn.solid,
                  expand: true,
                  onTap: widget.onDone,
                ),
                const SizedBox(height: 8),
              ],
              ParchButton(
                'Measure again',
                kind: Btn.quiet,
                expand: true,
                icon: CupertinoIcons.arrow_counterclockwise,
                onTap: _start,
              ),
            ] else if (_reading) ...[
              ParchButton(
                'Done',
                kind: Btn.solid,
                expand: true,
                icon: CupertinoIcons.checkmark_alt,
                onTap: _done,
              ),
              const SizedBox(height: 6),
              Text(
                _quick
                    ? 'That was quick. Read it through, then tap Done.'
                    : 'Tap Done at the end of verse 6.',
                textAlign: TextAlign.center,
                style: p.small.copyWith(
                  fontSize: 13,
                  color: _quick ? p.danger : null,
                ),
              ),
            ] else ...[
              ParchButton(
                'Start',
                kind: Btn.solid,
                expand: true,
                icon: CupertinoIcons.play_arrow_solid,
                onTap: _start,
              ),
              const SizedBox(height: 6),
              Text(
                'Then read it as you usually would, and tap Done.',
                textAlign: TextAlign.center,
                style: p.small.copyWith(fontSize: 13),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// The test in a sheet, from Settings or the day's reading. The speed is kept
/// as soon as it's measured.
Future<void> measureReadingSpeed(BuildContext context, {int? dayWords}) {
  final prov = context.read<AppProvider>();
  return sheet(
    context,
    title: 'Reading speed',
    body: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Read Psalm 1 at your everyday pace. Each day\'s reading time, and the time Focus Mode asks for, are worked out from it.',
          style: ctx.parch.small,
        ),
        const SizedBox(height: 14),
        ReadingSpeedTest(
          dayWords: dayWords,
          onMeasured: prov.setReadingWpm,
          onDone: () => Navigator.pop(ctx),
        ),
      ],
    ),
  );
}
