import '../bible/kjb.dart';

/// A few verses of the day's reading, within one chapter: what the model
/// writes questions on, and what they're checked against. The on-device model
/// is small, and reads a few verses closely far better than a day's reading.
class Excerpt {
  final String book;
  final int chapter;
  final List<(int, String)> verses;
  final int order; // where it falls in the day's reading

  const Excerpt(this.book, this.chapter, this.verses, this.order);

  String get label {
    final a = verses.first.$1, b = verses.last.$1;
    return a == b ? '$book $chapter:$a' : '$book $chapter:$a–$b';
  }

  /// The verses, a line each, with their numbers.
  String get text => verses.map((v) => '${v.$1} ${v.$2}').join('\n');

  /// The day's reading in excerpts of about [size] characters. A chapter's
  /// last few verses join the excerpt before them rather than stand alone.
  static List<Excerpt> of(List<ChapterSpan> spans, {int size = 1000}) {
    final out = <Excerpt>[];
    for (final s in spans) {
      final book = Kjb.bookOf(s.book)?.singular ?? '';
      final parts = <List<(int, String)>>[];
      var part = <(int, String)>[];
      var length = 0;
      for (final v in s.verses()) {
        if (part.isNotEmpty && length + v.$2.length > size) {
          parts.add(part);
          part = [];
          length = 0;
        }
        part.add(v);
        length += v.$2.length;
      }
      if (part.isNotEmpty) {
        if (parts.isNotEmpty && length < size / 3) {
          parts.last.addAll(part);
        } else {
          parts.add(part);
        }
      }
      for (final p in parts) {
        out.add(Excerpt(book, s.chapter, p, out.length));
      }
    }
    return out;
  }

  /// The excerpts in the order to write questions on them: the start, the
  /// middle, the quarters, the eighths. However many it takes, the quiz covers
  /// the whole day.
  static List<Excerpt> spread(List<Excerpt> all) {
    final out = <Excerpt>[];
    final seen = <int>{};
    for (var d = 1; out.length < all.length && d <= 64; d *= 2) {
      for (var k = 0; k < d; k++) {
        if (d > 1 && k.isEven) continue;
        final i = (k * all.length / d).floor();
        if (seen.add(i)) out.add(all[i]);
      }
    }
    for (final (i, e) in all.indexed) {
      if (seen.add(i)) out.add(e);
    }
    return out;
  }
}

/// A question as the model wrote it, before it's checked.
class Draft {
  final String quote, question, answer;
  final List<String> wrong;

  const Draft(this.quote, this.question, this.answer, this.wrong);

  static List<Draft> listFrom(Object? json) => [
    if (json is Map)
      for (final q in (json['questions'] as List? ?? const []))
        if (q is Map)
          Draft(_s(q['quote']), _s(q['question']), _s(q['answer']), [
            for (final w in (q['wrong'] as List? ?? const []))
              if (_s(w).isNotEmpty) _s(w),
          ]),
  ];

  static String _s(Object? x) => x is String ? x.trim() : '';
}

/// A question that held up: the verse it quotes, which is its reference, and
/// where that is in the day's reading.
class Checked {
  final Draft draft;
  final String reference;
  final int order, verse;
  const Checked(this.draft, this.reference, this.order, this.verse);
}

/// Checks a question against the verses it was written on, as far as can be
/// done without the model. It is kept only if:
/// - the quote is in one of the verses, word for word (so the reference is
///   the verse's, not the model's);
/// - the answer's words are in that verse or the few around it, and any
///   number in it is a number they give, read as the King James writes them
///   ("an hundred eighty and two" is 182); a "how many" has a number;
/// - no wrong choice could also be right: the same words or number as the
///   answer, the same person by another name (the LORD and God; the twelve
///   and the disciples), words of the verses themselves, or someone they name
///   when the answer names no one (Mary, for "his sisters");
/// - the question doesn't give the answer away, and doesn't ask about words
///   it doesn't give ("Who said these words?").
class QuizCheck {
  static Checked? check(Draft d, Excerpt e) {
    if (d.question.isEmpty || d.question.length > 220) return null;
    if (d.answer.isEmpty || d.answer.length > 90) return null;
    if (d.wrong.length < 2 || d.wrong.any((w) => w.length > 90)) return null;

    // The verse it quotes
    final pieces = [
      for (final p in d.quote.split(RegExp(r'\.\.\.+|…')))
        _plain(p).replaceFirst(RegExp(r'^\d+ '), ''),
    ].where((p) => p.contains(' ')).toList();
    if (pieces.fold(0, (n, p) => n + p.split(' ').length) < 3) return null;
    final at = e.verses.indexWhere((v) {
      final t = ' ${_plain(v.$2)} ';
      return pieces.every((p) => t.contains(' $p '));
    });
    if (at < 0) return null;

    // Its answer, in the verses around it
    final near = e.verses.sublist(
      (at - 4).clamp(0, at),
      (at + 3).clamp(at, e.verses.length),
    );
    final nearWords = _Words(near.map((v) => v.$2).join(' '));
    final answer = _Words(d.answer);
    if (answer.content.isEmpty && answer.numbers.isEmpty) return null;
    if (!nearWords.numbers.containsAll(answer.numbers)) return null;
    final found = answer.content.where(nearWords.has);
    if (found.length * 2 < answer.content.length) return null;
    if (RegExp(r'\bhow (many|old|long|much|far)\b')
            .hasMatch(_plain(d.question)) &&
        answer.numbers.isEmpty) {
      return null;
    }

    // Nothing given away, and nothing missing ("Who said these words?")
    if (_Words(d.question).holds(answer)) return null;
    if (!RegExp('[:\'"‘“]').hasMatch(d.question) &&
        RegExp(
          r'\b(these|those|such) (words|things|sayings)\b|\b(this|that|so)$',
        ).hasMatch(_plain(d.question))) {
      return null;
    }

    // Only one right answer
    final verse = _Words(e.verses[at].$2);
    final named = _named(near.map((v) => v.$2).join(' '));
    final seen = {_plain(d.answer)};
    for (final w in d.wrong.map(_Words.new)) {
      if (!seen.add(w.plain)) return null;
      if (answer.holds(w) || w.holds(answer)) return null;
      if (w.names.contains('god') && answer.names.contains('god')) return null;
      // The verse's own words, or the verses' (Judas "went unto the chief priests")
      if (w.content.length >= 2 && verse.holds(w)) return null;
      if (w.content.length >= 3 && nearWords.holds(w)) return null;
      // "His sisters", and Mary as a wrong one
      if (w.content.isNotEmpty &&
          w.content.every(named.contains) &&
          !answer.content.any(named.contains)) {
        return null;
      }
    }

    final v = e.verses[at].$1;
    return Checked(d, '${e.book} ${e.chapter}:$v', e.order, v);
  }

  /// The words the verses only ever give capitalised: names (Mary, Bethany,
  /// the Jews), not "And" or "Behold" at the start of a sentence.
  static Set<String> _named(String text) {
    final upper = <String>{}, lower = <String>{};
    for (final m in RegExp(r"[A-Za-z]+").allMatches(text)) {
      final w = m[0]!;
      (w[0] == w[0].toUpperCase() ? upper : lower).add(w.toLowerCase());
    }
    return upper.difference(lower).difference(_Words._little);
  }

  /// The numbers in some words, as the King James writes them (an hundred
  /// and thirty; threescore and ten; four and twenty; two hundred thousand)
  /// or in figures.
  static List<int> numbers(List<String> words) {
    final out = <int>[];
    var total = 0, group = 0;
    var any = false;
    void end() {
      if (any) out.add(total + group);
      total = group = 0;
      any = false;
    }

    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      final next = i + 1 < words.length ? words[i + 1] : '';
      final figure = int.tryParse(w);
      if (figure != null) {
        end();
        out.add(figure);
      } else if (_values[w] case final v?) {
        group += v;
        any = true;
      } else if (w == 'score') {
        group = (group == 0 ? 1 : group) * 20;
        any = true;
      } else if (w == 'hundred' || w == 'hundredth') {
        group = (group == 0 ? 1 : group) * 100;
        any = true;
      } else if (w == 'thousand' || w == 'thousands' || w == 'thousandth') {
        total = (total + group == 0 ? 1 : total + group) * 1000;
        group = 0;
        any = true;
      } else if (w == 'and' && any && _isNumber(next)) {
        // four and twenty
      } else if ((w == 'an' || w == 'a') &&
          (next == 'hundred' || next == 'thousand' || next == 'score')) {
        // an hundred
      } else {
        end();
      }
    }
    end();
    return out;
  }

  static bool _isNumber(String w) =>
      _values.containsKey(w) ||
      int.tryParse(w) != null ||
      const {'score', 'hundred', 'thousand', 'an', 'a'}.contains(w);

  static final Map<String, int> _values = {
    for (final (i, w) in _list(_ones).indexed) w: i + 1,
    for (final (i, w) in _list(_tens).indexed) w: (i + 2) * 10,
    for (final (i, w) in _list(_firsts).indexed) w: i + 1,
    for (final (i, w) in _list(_tenths).indexed) w: (i + 2) * 10,
    'twoscore': 40,
    'threescore': 60,
    'fourscore': 80,
    'once': 1,
    'twice': 2,
    'thrice': 3,
  };
  static const _ones =
      'one two three four five six seven eight nine ten eleven twelve thirteen '
      'fourteen fifteen sixteen seventeen eighteen nineteen';
  static const _tens = 'twenty thirty forty fifty sixty seventy eighty ninety';
  static const _firsts =
      'first second third fourth fifth sixth seventh eighth ninth tenth '
      'eleventh twelfth thirteenth fourteenth fifteenth sixteenth seventeenth '
      'eighteenth nineteenth';
  static const _tenths = 'twentieth thirtieth fortieth fiftieth';
  static List<String> _list(String s) => s.split(' ');

  static String _plain(String s) => s
      .toLowerCase()
      .replaceAllMapped(RegExp(r'(\d),(\d)'), (m) => '${m[1]}${m[2]}')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();
}

/// Some words as the checks see them: plain (no case, no punctuation), the
/// words that carry the meaning, and the numbers.
class _Words {
  _Words(String s) : plain = QuizCheck._plain(s) {
    final all = plain.split(' ').where((w) => w.isNotEmpty).toList();
    numbers = QuizCheck.numbers(all).toSet();
    content = [
      for (final w in all)
        if (!_little.contains(w) && !QuizCheck._isNumber(w)) w,
    ];
    names = {
      for (final w in content) _aliases[w] ?? w,
      if (plain.contains('the twelve')) 'disciples',
    };
  }

  final String plain;
  late final Set<int> numbers;
  late final List<String> content;
  late final Set<String> names; // one name for people called by two

  /// The word is here, or the same word with an ending (offering, offerings),
  /// or another name for the same person.
  bool has(String w) {
    final name = _aliases[w] ?? w;
    return names.contains(name) || content.any((c) => _like(w, c));
  }

  /// Everything [other] says is said here too.
  bool holds(_Words other) =>
      (other.content.isNotEmpty || other.numbers.isNotEmpty) &&
      other.content.every(has) &&
      numbers.containsAll(other.numbers);

  /// The same word, or with an ending the King James puts on it.
  static bool _like(String a, String b) {
    if (a == b) return true;
    final (s, l) = a.length <= b.length ? (a, b) : (b, a);
    return s.length >= 3 &&
        l.startsWith(s) &&
        _endings.contains(l.substring(s.length));
  }

  static final _endings = QuizCheck._list(
    's es d ed th eth st est ing ings n en er ers ly fold ite ites',
  ).toSet();

  static const _aliases = {
    'lord': 'god',
    'jehovah': 'god',
    'almighty': 'god',
    'jesus': 'god',
    'christ': 'god',
    'abram': 'abraham',
    'sarai': 'sarah',
    'israel': 'jacob',
    'simon': 'peter',
    'cephas': 'peter',
    'apostles': 'disciples',
  };

  static final _little = QuizCheck._list(
    'a an and the of to in on at by for from with unto upon into out up his '
    'her hers its their him them he she it they i me my mine we us our ye '
    'you your thou thee thy thine was were is are be been am did do does had '
    'has have hath that this these those which who whom what not no s as so '
    'but or then there when where how all said saith shall will should would',
  ).toSet();
}
