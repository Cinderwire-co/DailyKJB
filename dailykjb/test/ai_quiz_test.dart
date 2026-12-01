import 'package:daily_kjb/bible/kjb.dart';
import 'package:daily_kjb/services/ai_quiz.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await Kjb.load();
  });

  /// The excerpt of a chapter, or Genesis 4–5, that has this verse.
  Excerpt at(int chapter, int verse, {int book = 1}) =>
      Excerpt.of([
        if (book == 1) ...[const ChapterSpan(1, 4), const ChapterSpan(1, 5)],
        if (book != 1) ChapterSpan(book, chapter),
      ]).firstWhere(
        (e) => e.chapter == chapter && e.verses.any((v) => v.$1 == verse),
      );

  group('Excerpts', () {
    test('cover the reading once, a chapter at a time', () {
      final spans = [const ChapterSpan(1, 1), const ChapterSpan(1, 2, 1, 9)];
      final all = Excerpt.of(spans);
      expect(
        [for (final e in all) ...e.verses.map((v) => '${e.chapter}:${v.$1}')],
        [
          for (var v = 1; v <= 31; v++) '1:$v',
          for (var v = 1; v <= 9; v++) '2:$v',
        ],
      );
      for (final e in all) {
        expect(e.text.length, lessThan(1400));
      }
      expect(all.first.label, startsWith('Genesis 1:1–'));
    });

    test('are taken start, middle, then between', () {
      final all = Excerpt.of([for (var c = 1; c <= 3; c++) ChapterSpan(1, c)]);
      final order = Excerpt.spread(all).map((e) => e.order).toList();
      expect(order.first, 0);
      expect(order[1], all.length ~/ 2);
      expect(order.toSet().length, all.length);
    });
  });

  group('Numbers as the King James writes them', () {
    List<int> n(String s) => QuizCheck.numbers(s.toLowerCase().split(' '));

    test('read', () {
      expect(n('an hundred and thirty years'), [130]);
      expect(n('nine hundred sixty and nine years'), [969]);
      expect(n('an hundred eighty and two years'), [182]);
      expect(n('threescore and ten'), [70]);
      expect(n('four and twenty elders'), [24]);
      expect(n('two hundred thousand footmen'), [200000]);
      expect(n('a thousand two hundred and threescore days'), [1260]);
      expect(n('969 years'), [969]);
      expect(n('two wives: the name of the one was Adah'), [2, 1]);
    });
  });

  group('A question is asked only if it holds up', () {
    Checked? check(
      int chapter,
      int verse,
      String quote,
      String question,
      String answer,
      List<String> wrong, {
      int book = 1,
    }) => QuizCheck.check(
      Draft(quote, question, answer, wrong),
      at(chapter, verse, book: book),
    );

    test('who said Genesis 4:7: the LORD, not Seth', () {
      const q = "Who said, 'If thou doest well, shalt thou not be accepted?'";
      const quote = 'If thou doest well, shalt thou not be accepted?';
      expect(
        check(4, 7, quote, q, 'Seth', ['Cain', 'Abel', 'the LORD']),
        isNull,
      );
      final ok = check(4, 7, quote, q, 'the LORD', ['Cain', 'Abel', 'Seth']);
      expect(ok?.reference, 'Genesis 4:7');
    });

    test('the quote must be the verse, word for word', () {
      expect(
        check(
          5,
          22,
          'And Mahalaleel walked with God after he begat Methuselah',
          'Who walked with God after he begat Methuselah?',
          'Mahalaleel',
          ['Jared', 'Seth', 'Adam'],
        ),
        isNull,
      );
      // The reference is the verse quoted, whatever the model said
      expect(
        check(
          5,
          22,
          '22 And Enoch walked with God after he begat Methuselah',
          'Who walked with God three hundred years after he begat Methuselah?',
          'Enoch',
          ['Jared', 'Seth', 'Adam'],
        )?.reference,
        'Genesis 5:22',
      );
    });

    test('a number must be the verse\'s number', () {
      const quote = 'And Lamech lived an hundred eighty and two years';
      const q = 'How old was Lamech when he begat a son?';
      expect(
        check(5, 28, quote, q, 'Eighty and two years', [
          'Sixty years',
          'Ninety years',
          'Forty years',
        ]),
        isNull,
      );
      expect(
        check(5, 28, quote, q, 'An hundred eighty and two years', [
          'Sixty years',
          'Ninety years',
          'Forty years',
        ]),
        isNotNull,
      );
      expect(
        check(5, 28, quote, q, 'His son', [
          'His daughter',
          'His wife',
          'His brother',
        ]),
        isNull,
      );
    });

    test('only one choice may be right', () {
      const quote = 'And the LORD had respect unto Abel and to his offering';
      expect(
        check(
          4,
          4,
          quote,
          'What did the LORD have respect unto?',
          'Abel and his offering',
          ['Cain', 'the offering', 'the ground'],
        ),
        isNull,
      );
      expect(
        check(4, 4, quote, 'Unto whom did the LORD have respect?', 'Abel', [
          'Cain',
          'Seth',
          'Adam',
        ]),
        isNotNull,
      );
      // The LORD and God are the same
      expect(
        check(
          4,
          6,
          'Why art thou wroth?',
          'Who asked Cain, Why art thou wroth?',
          'the LORD',
          ['God', 'Abel', 'Adam'],
        ),
        isNull,
      );
    });

    test('in the Gospels: a group and its members, the twelve, Judas', () {
      // Mary and Martha are his sisters
      expect(
        check(
          11,
          3,
          'Therefore his sisters sent unto him',
          'Who sent unto Jesus to say that Lazarus was sick?',
          'his sisters',
          ['Mary', 'Martha', 'the Jews'],
          book: 43,
        ),
        isNull,
      );
      expect(
        check(
          26,
          18,
          'I will keep the passover at thy house with my disciples',
          'With whom did Jesus say he would keep the passover?',
          'his disciples',
          ['the twelve', 'the chief priests', 'the woman'],
          book: 40,
        ),
        isNull,
      );
      // He did go unto the chief priests, two verses before
      expect(
        check(
          26,
          16,
          'from that time he sought opportunity to betray him',
          'What did Judas do from that time?',
          'sought opportunity to betray him',
          [
            'went unto the chief priests',
            'gave thirty pieces of silver',
            'sold the ointment',
          ],
          book: 40,
        ),
        isNull,
      );
      // The same, with wrong ones that are wrong
      expect(
        check(
          11,
          3,
          'Therefore his sisters sent unto him',
          'Who sent unto Jesus to say that Lazarus was sick?',
          'his sisters',
          ['his disciples', 'the elders', 'the neighbours'],
          book: 43,
        ),
        isNotNull,
      );
      expect(
        check(
          26,
          18,
          'I will keep the passover at thy house with my disciples',
          'With whom did Jesus say he would keep the passover?',
          'his disciples',
          ['the elders', 'the chief priests', 'the woman'],
          book: 40,
        ),
        isNotNull,
      );
      expect(
        check(
          26,
          16,
          'from that time he sought opportunity to betray him',
          'What did Judas do from that time?',
          'sought opportunity to betray him',
          ['sold the ointment', 'fled into Egypt', 'washed their feet'],
          book: 40,
        ),
        isNotNull,
      );
      final thrice = check(
        26,
        34,
        'before the cock crow, thou shalt deny me thrice',
        'How many times did Jesus say Peter would deny him?',
        'thrice',
        ['once', 'twice', 'seven times'],
        book: 40,
      );
      expect(thrice?.reference, 'Matthew 26:34');
    });

    test('nor ask about words it doesn\'t give', () {
      const quote = 'Ye know nothing at all';
      expect(
        check(11, 49, quote, 'Who said these words?', 'Caiaphas', [
          'Pilate',
          'Peter',
          'Thomas',
        ], book: 43),
        isNull,
      );
      expect(
        check(
          11,
          49,
          quote,
          "Who said, 'Ye know nothing at all'?",
          'Caiaphas',
          ['Pilate', 'Peter', 'Thomas'],
          book: 43,
        ),
        isNotNull,
      );
    });

    test('nor give its answer away', () {
      expect(
        check(
          4,
          26,
          'he called his name Enos',
          'Who was born to Seth and called Enos?',
          'Enos',
          ['Seth', 'Adam', 'Lamech'],
        ),
        isNull,
      );
    });
  });
}
