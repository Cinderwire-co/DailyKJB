import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../bible/kjb.dart';
import '../models/reading.dart';
import '../providers/app_provider.dart';
import '../screenshots.dart';
import '../services/ai_service.dart';
import '../services/marks.dart';
import '../services/reading_clock.dart';
import '../ui/kit.dart';
import '../ui/theme.dart';
import '../widgets/reading_speed.dart';
import 'bible_screen.dart' show readingStyleSheet;
import 'quiz_screen.dart';
import 'reader.dart';

/// A day's reading: its chapters a page each, turned with a swipe; at the end,
/// marked read (after a little time, when Focus Mode is on), or a quiz.
class ReadingScreen extends StatefulWidget {
  const ReadingScreen({super.key, required this.reading});
  final DayReading reading;

  @override
  State<ReadingScreen> createState() => _ReadingScreenState();
}

class _ReadingScreenState extends State<ReadingScreen> with VerseActions {
  final _pages = PageController();
  final _endKey = GlobalKey();
  int _page = 0;
  int _need = 0; // the time Focus Mode asks for, at the reader's pace
  Timer? _timer;

  int get _day => widget.reading.planDay;

  // What's left of it: the clock keeps the day's time, here or not
  int get _remaining => _timer == null
      ? 0
      : (_need - ReadingClock.i.seconds(_day)).clamp(0, _need);

  List<ChapterSpan> get _spans => widget.reading.spans;
  ChapterSpan get _span => _spans[_page.clamp(0, _spans.length - 1)];

  @override
  int get pickBook => _span.book;
  @override
  int get pickChapter => _span.chapter;

  @override
  void initState() {
    super.initState();
    if (Screenshots.scene == 'reading') _toEnd();
    _lastPage();
    final prov = context.read<AppProvider>();
    if ((prov.userData?.appBlockingEnabled ?? false) &&
        !prov.isDayComplete(_day)) {
      _need = prov.minReadingSeconds(widget.reading);
      ReadingClock.i.load().then((_) {
        if (!mounted) return;
        // Counted while this is open, under a study or a cross reference too
        // (they open on top of it), and only with the app in front
        setState(
          () => _timer = Timer.periodic(const Duration(seconds: 1), (_) {
            if (!mounted ||
                WidgetsBinding.instance.lifecycleState !=
                    AppLifecycleState.resumed) {
              return;
            }
            ReadingClock.i.tick(_day);
            setState(() {});
          }),
        );
      });
    }
  }

  // Screenshots: the end of the day's reading, where it's marked read
  Future<void> _toEnd() async {
    await Future.delayed(const Duration(milliseconds: 1500));
    if (!mounted || _spans.length < 2) return;
    _pages.jumpToPage(_spans.length - 1);
    await Future.delayed(const Duration(milliseconds: 700));
    final ctx = _endKey.currentContext;
    if (ctx != null && ctx.mounted) {
      await Scrollable.ensureVisible(ctx, alignment: .55);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    ReadingClock.i.save();
    _pages.dispose();
    super.dispose();
  }

  @override
  String get originLabel => 'Day $_day';

  void _turned(int i) {
    HapticFeedback.selectionClick();
    setState(() {
      _page = i;
      pick.clear();
    });
    _lastPage();
  }

  // On the day's last chapter, the quiz starts being written, so it's there
  // (or nearly) by the end of the reading
  void _lastPage() {
    if (_page == _spans.length - 1 &&
        AiService.i.ready &&
        !context.read<AppProvider>().isDayComplete(widget.reading.planDay)) {
      AiService.i.quiz(_spans).ignore();
    }
  }

  void _step(int by) => _pages.animateToPage(
    (_page + by).clamp(0, _spans.length - 1),
    duration: const Duration(milliseconds: 320),
    curve: Curves.easeOutCubic,
  );

  Future<void> _complete() async {
    HapticFeedback.mediumImpact();
    await context.read<AppProvider>().markReadingCompleteAndUnblock(
      widget.reading,
    );
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  // Read faster (or slower) than the time asked: measured again, it's worked
  // out again
  Future<void> _measure() async {
    await measureReadingSpeed(context, dayWords: widget.reading.wordCount);
    if (!mounted) return;
    setState(
      () =>
          _need = context.read<AppProvider>().minReadingSeconds(widget.reading),
    );
  }

  Future<void> _quiz() async {
    final passed = await push<bool>(
      context,
      QuizScreen(reading: widget.reading),
    );
    if (passed == true && mounted) Navigator.pop(context, true);
  }

  String _time(int s) =>
      '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final p = context.parch;
    final prov = context.watch<AppProvider>();
    final day = widget.reading.planDay;
    final catchUp = day < prov.getCurrentPlanDay();
    final done = prov.isDayComplete(day);
    final sel = pick.isNotEmpty;
    return Leaf(
      titleWidget: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('DAY $day', style: p.title(15).copyWith(letterSpacing: 2.4)),
          Text(
            catchUp
                ? 'Catching up · ${DateFormat('MMM d').format(prov.getDateForPlanDay(day))}'
                : DateFormat('EEEE, MMMM d')
                      .format(prov.getDateForPlanDay(day)),
            style: p.small.copyWith(
              fontSize: 12.5,
              color: catchUp ? p.warning : p.faded,
            ),
          ),
        ],
      ),
      title: 'Day $day',
      actions: [
        Tap(
          onTap: () => readingStyleSheet(context),
          padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
          semantics: 'Type and size',
          child: Icon(
            CupertinoIcons.textformat_size,
            color: p.inkStrong,
            size: 22,
          ),
        ),
      ],
      body: Column(
        children: [
          // Where in the day's reading: a segment for each chapter
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                for (var i = 0; i < _spans.length; i++)
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      height: 3,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        color: i <= _page ? p.accent : p.deep,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: Marks.i,
                    builder: (context, _) => PageView.builder(
                      controller: _pages,
                      itemCount: _spans.length,
                      onPageChanged: _turned,
                      itemBuilder: (context, i) {
                        final here = i == _page;
                        final last = i == _spans.length - 1;
                        final extra = i >= widget.reading.units.length;
                        return ChapterView(
                          span: _spans[i],
                          heading:
                              '${extra ? 'Also today' : 'Day $day'} · ${i + 1} of ${_spans.length}',
                          selected: here ? pick.verses : const {},
                          onTapVerse: here ? tapVerse : (_) {},
                          onOpenNote: openNote,
                          bottomRoom: sel ? 190 : 40,
                          footer: last ? _end(done) : _next(i),
                        );
                      },
                    ),
                  ),
                ),
                SelectionPanel(
                  visible: sel,
                  reference: sel ? pickReference : '',
                  onHighlight: highlightPick,
                  onStudy: studyPick,
                  onNote: notePick,
                  onCopy: copyPick,
                  onShare: sharePick,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _next(int i) {
    final p = context.parch;
    return Padding(
      padding: const EdgeInsets.only(top: 26),
      child: Tap(
        onTap: () => _step(1),
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Label('Next · ${_spans[i + 1].label}', color: p.accent),
            const SizedBox(width: 4),
            Icon(CupertinoIcons.chevron_right, size: 15, color: p.accent),
          ],
        ),
      ),
    );
  }

  Widget _end(bool done) {
    final p = context.parch;
    final prov = context.read<AppProvider>();
    final waiting = _remaining > 0;
    return Padding(
      key: _endKey,
      padding: const EdgeInsets.only(top: 34, left: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Ornament(width: 140),
          const SizedBox(height: 16),
          Center(
            child: Text(
              done ? 'Read' : 'The end of today\'s reading',
              style: p.title(17),
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: Text(
              Kjb.describe(widget.reading.spans),
              textAlign: TextAlign.center,
              style: p.small,
            ),
          ),
          const SizedBox(height: 18),
          if (!done) ...[
            ParchButton(
              waiting ? 'Keep reading · ${_time(_remaining)}' : 'Mark as read',
              kind: Btn.solid,
              expand: true,
              icon: waiting
                  ? CupertinoIcons.hourglass
                  : CupertinoIcons.checkmark_alt,
              onTap: waiting ? null : _complete,
            ),
            if (waiting) ...[
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Focus Mode asks for the time this takes at ${prov.readingWpm} words a minute. Time spent studying counts.',
                  textAlign: TextAlign.center,
                  style: p.small.copyWith(fontSize: 13),
                ),
              ),
              Center(
                child: Tap(
                  onTap: _measure,
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    prov.readingWpmMeasured
                        ? 'Measure your reading speed again'
                        : 'Measure your reading speed',
                    style: p.small.copyWith(
                      fontSize: 13,
                      color: p.accent,
                      decoration: TextDecoration.underline,
                      decorationColor: p.accent,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            ParchButton(
              'Take the quiz',
              expand: true,
              icon: CupertinoIcons.question_circle,
              onTap: waiting ? null : _quiz,
            ),
            const SizedBox(height: 6),
            Text(
              'Pass it and the day is marked read.',
              textAlign: TextAlign.center,
              style: p.small.copyWith(fontSize: 13),
            ),
          ] else
            ParchButton(
              'Back',
              expand: true,
              onTap: () => Navigator.pop(context),
            ),
        ],
      ),
    );
  }
}
