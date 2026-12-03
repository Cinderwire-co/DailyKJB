import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bible/kjb.dart';
import '../services/marks.dart';
import '../ui/kit.dart';
import 'bible_screen.dart' show PageTurn, TurnFooter;
import 'reader.dart';

/// A passage opened from a study (a cross reference, a verse in Strong's or
/// Webster's): the Bible a chapter to a page, as in the Bible tab, but on top
/// of the study, so a swipe back returns to it. Study a verse here and its
/// references open on top again; however deep it goes, the way back to where
/// it began (the day's reading, say, whose time keeps counting) is one tap.
class PassageScreen extends StatefulWidget {
  const PassageScreen({
    super.key,
    required this.book,
    required this.chapter,
    this.verse,
    this.origin,
  });

  final int book, chapter;
  final int? verse;
  final StudyOrigin? origin;

  @override
  State<PassageScreen> createState() => _PassageScreenState();
}

class _PassageScreenState extends State<PassageScreen> with VerseActions {
  late final _pages = PageController(
    initialPage: Kjb.index(widget.book, widget.chapter),
  );
  late int _book = widget.book, _chap = widget.chapter;

  @override
  int get pickBook => _book;
  @override
  int get pickChapter => _chap;

  @override
  String get originLabel =>
      Kjb.describe([ChapterSpan(_book, _chap)], short: true);

  // A study from here goes back to where this one began
  @override
  StudyOrigin get studyOrigin => widget.origin ?? super.studyOrigin;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _turned(int i) {
    final (b, c) = Kjb.at(i);
    HapticFeedback.selectionClick();
    setState(() {
      _book = b;
      _chap = c;
      pick.clear();
    });
  }

  void _step(int by) => _pages.animateToPage(
    (Kjb.index(_book, _chap) + by).clamp(0, Kjb.total - 1),
    duration: const Duration(milliseconds: 320),
    curve: Curves.easeOutCubic,
  );

  @override
  Widget build(BuildContext context) {
    final sel = pick.isNotEmpty, origin = widget.origin;
    return Leaf(
      title: '${Kjb.name(_book)} $_chap',
      actions: [if (origin != null) BackToOrigin(origin)],
      body: Stack(
        children: [
          Positioned.fill(
            child: ListenableBuilder(
              listenable: Marks.i,
              builder: (context, _) => PageView.builder(
                controller: _pages,
                itemCount: Kjb.total,
                onPageChanged: _turned,
                itemBuilder: (context, i) {
                  final (b, c) = Kjb.at(i);
                  final here = b == _book && c == _chap;
                  final first = b == widget.book && c == widget.chapter;
                  return PageTurn(
                    controller: _pages,
                    index: i,
                    child: ChapterView(
                      span: ChapterSpan(b, c),
                      selected: here ? pick.verses : const {},
                      focus: first ? widget.verse : null,
                      onTapVerse: here ? tapVerse : (_) {},
                      onOpenNote: openNote,
                      bottomRoom: sel ? 190 : 40,
                      footer: TurnFooter(index: i, onStep: _step),
                    ),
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
    );
  }
}
