import 'dart:typed_data';

import '../models/learning_models.dart';

/// Every German word form Wiktionary knows (about 480,000), for checking the
/// learner's spelling on the phone with no model and no network.
///
/// Built by scripts/build_german_words.py. The list is kept as one string with
/// line offsets rather than a set of strings: half the memory on a phone.
/// Lines are sorted by their lowercase form, so all spellings of a word that
/// differ only in case ("essen", "Essen") sit next to each other.
class GermanLexicon {
  GermanLexicon(String sortedLines) : _text = sortedLines {
    var count = 1;
    for (var i = 0; i < _text.length; i++) {
      if (_text.codeUnitAt(i) == 10) count++;
    }
    _starts = Int32List(count + 1);
    var n = 0;
    _starts[n++] = 0;
    for (var i = 0; i < _text.length; i++) {
      if (_text.codeUnitAt(i) == 10) _starts[n++] = i + 1;
    }
    _starts[n] = _text.length + 1;
  }

  final String _text;
  late final Int32List _starts;

  int get length => _starts.length - 1;

  String _line(int i) => _text.substring(_starts[i], _starts[i + 1] - 1);

  /// The first line whose lowercase form is not below [lower].
  int _lowerBound(String lower) {
    var lo = 0, hi = length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_line(mid).toLowerCase().compareTo(lower) < 0) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// Every spelling of [word] that differs from it only in case.
  List<String> spellings(String word) {
    final lower = word.toLowerCase();
    final out = <String>[];
    for (var i = _lowerBound(lower); i < length; i++) {
      final line = _line(i);
      if (line.toLowerCase() != lower) break;
      out.add(line);
    }
    return out;
  }

  bool contains(String word) => spellings(word).contains(word);
}

/// A sure fix: the word, what it should be, and why.
class SpellFix {
  const SpellFix(this.word, this.fixed, this.kind);
  final String word;
  final String fixed;
  final SpellFixKind kind;

  String get note => switch (kind) {
        SpellFixKind.capital =>
          'Nouns and names start with a capital letter: "$word" → "$fixed".',
        SpellFixKind.spelling => 'Spelling: "$word" → "$fixed".',
        SpellFixKind.sentenceStart =>
          'A sentence starts with a capital letter: "$fixed".',
      };
}

enum SpellFixKind { capital, spelling, sentenceStart }

/// A word the dictionary does not know, with any close German words.
class UnsureWord {
  const UnsureWord(this.word, this.suggestions);
  final String word;
  final List<String> suggestions;
}

class SpellReport {
  const SpellReport(this.fixes, this.unsure);
  static const empty = SpellReport([], []);

  final List<SpellFix> fixes;
  final List<UnsureWord> unsure;

  bool get isEmpty => fixes.isEmpty && unsure.isEmpty;

  /// What the dictionary found, for the tutor's prompt: the sure fixes, and
  /// the words it does not know (an English word, or a misspelling it could
  /// not settle). The model makes the final correction.
  List<String> get notes => [
        for (final f in fixes) '"${f.word}" should be "${f.fixed}".',
        for (final u in unsure)
          u.suggestions.isEmpty
              ? '"${u.word}" is not a German word (maybe English, or misspelled).'
              : '"${u.word}" is not in the German dictionary; did they mean ${u.suggestions.map((s) => '"$s"').join(' or ')}?',
      ];
}

/// Checks a learner's sentence against [GermanLexicon].
///
/// It only changes what a dictionary can be sure of: a noun written in lower
/// case ("bus" → "Bus") and a missing umlaut or ß when exactly one German word
/// fits ("zwolf" → "zwölf", "heist" → "heißt"). Everything else it is unsure
/// about goes to the tutor model as a hint. On 454 real learner sentences
/// (MERLIN) 32 of its 33 fixes were right.
class GermanSpellChecker {
  const GermanSpellChecker(this.lexicon);

  final GermanLexicon lexicon;

  static final _token =
      RegExp(r"[A-Za-zÄÖÜäöüßéèàáâêîôûçñ]+(?:[-'][A-Za-zÄÖÜäöüß]+)*");

  // A question to the tutor in English is not checked as German.
  static const _english = {
    'the',
    'a',
    'an',
    'is',
    'are',
    'was',
    'what',
    'why',
    'how',
    'do',
    'does',
    'you',
    'i',
    'my',
    'your',
    'of',
    'with',
    'and',
    'or',
    'not',
    'to',
    'in',
    'it',
    'this',
    'that',
    'say',
    'said',
    'mean',
    'means',
    'word',
    'past',
    'tense',
    'can',
    'please',
    'when',
    'which',
    'should',
  };

  // Contracted prepositions: a noun (or a superlative after "am") follows.
  // Plain articles are left out; "das" and "die" are often pronouns
  // ("das macht Spaß").
  static const _determiners = {
    'zum',
    'zur',
    'im',
    'am',
    'beim',
    'vom',
    'ins',
    'ans',
  };

  static const _letters = 'abcdefghijklmnopqrstuvwxyzäöüß';

  SpellReport check(String sentence) {
    final tokens = _token.allMatches(sentence).toList();
    final lower = [for (final t in tokens) t[0]!.toLowerCase()];
    final english = lower.where(_english.contains).length;
    if (english >= 2 && english * 3 >= lower.length) return SpellReport.empty;

    final fixes = <SpellFix>[];
    final unsure = <UnsureWord>[];
    final start = sentence.trimLeft();
    if (tokens.isNotEmpty &&
        start.startsWith(tokens.first[0]!) &&
        _isLower(tokens.first[0]!)) {
      final word = tokens.first[0]!;
      final fixed =
          lexicon.contains(_capitalise(word)) || lexicon.contains(word)
              ? _capitalise(word)
              : null;
      if (fixed != null) {
        fixes.add(SpellFix(word, fixed, SpellFixKind.sentenceStart));
      }
    }
    for (final m in tokens) {
      final word = m[0]!;
      if (word.length < 2) continue;
      // A word in quotes is one the learner asks about, not one they use.
      if (m.start > 0 && "'\"‘’“„".contains(sentence[m.start - 1])) continue;
      final before = sentence.substring(0, m.start).trimRight();
      final first =
          before.isEmpty || '.!?:'.contains(before[before.length - 1]);

      final spellings = lexicon.spellings(word);
      if (spellings.contains(word)) {
        // "zur schule": a word that is a noun after "zur" is the noun,
        // unless a noun follows ("zur neuen Stelle").
        final capital = _capitalise(word);
        final i = tokens.indexOf(m);
        if (_isLower(word) &&
            i > 0 &&
            _determiners.contains(lower[i - 1]) &&
            spellings.contains(capital) &&
            !(lower[i - 1] == 'am' && word.endsWith('sten')) &&
            (i + 1 >= tokens.length || _isLower(tokens[i + 1][0]!))) {
          fixes.add(SpellFix(word, capital, SpellFixKind.capital));
        }
        continue;
      }
      if (first && spellings.contains(word.toLowerCase())) continue;
      final capital = _capitalise(word);

      if (_isLower(word) && spellings.contains(capital)) {
        // "höhe" could be "Höhe", or "hohe" with a stray umlaut: not sure.
        final plain = _withoutUmlauts(word);
        if (plain != word && lexicon.contains(plain)) {
          unsure.add(UnsureWord(word, [capital, plain]));
        } else {
          fixes.add(SpellFix(word, capital, SpellFixKind.capital));
        }
        continue;
      }

      final variants = _umlautVariants(word);
      if (!_isLower(word) && !first) {
        // Capitalised mid-sentence: a noun, or most likely a name.
        final hits = {
          for (final v in variants)
            if (lexicon.contains(v)) v
        };
        if (hits.length == 1) {
          fixes.add(SpellFix(word, hits.single, SpellFixKind.spelling));
        }
        continue;
      }

      final same = {
        for (final v in variants)
          if (lexicon.contains(v)) v
      };
      final hits = same.isNotEmpty
          ? same
          : {
              for (final v in variants)
                if (lexicon.contains(_capitalise(v))) _capitalise(v)
            };
      if (hits.length == 1) {
        fixes.add(SpellFix(word, hits.single, SpellFixKind.spelling));
        continue;
      }
      if (_isCompound(word)) continue;
      final near = _nearby(word);
      unsure.add(UnsureWord(word, near.length <= 2 ? near : const []));
    }
    return SpellReport(fixes, unsure);
  }

  /// [sentence] with each fix applied once, as a whole word.
  static String apply(String sentence, List<SpellFix> fixes) {
    var out = sentence;
    for (final f in fixes) {
      final re = RegExp('(?<![\\p{L}])${RegExp.escape(f.word)}(?![\\p{L}])',
          unicode: true);
      out = out.replaceFirst(re, f.fixed);
    }
    // A sentence starts with a capital letter.
    if (out.isNotEmpty && _isLower(out[0])) out = _capitalise(out);
    return out;
  }

  static bool _isLower(String s) => s[0] != s[0].toUpperCase();

  static String _capitalise(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  static String _withoutUmlauts(String s) =>
      s.replaceAll('ä', 'a').replaceAll('ö', 'o').replaceAll('ü', 'u');

  static const _swaps = [
    ('ae', 'ä'),
    ('oe', 'ö'),
    ('ue', 'ü'),
    ('a', 'ä'),
    ('o', 'ö'),
    ('u', 'ü'),
    ('ss', 'ß'),
    ('s', 'ß'),
  ];

  /// [word] with any missing umlauts or ß put in, one or more at a time.
  static Set<String> _umlautVariants(String word) {
    final out = {word};
    for (final (from, to) in _swaps) {
      for (final v in out.toList()) {
        var i = v.indexOf(from);
        while (i >= 0) {
          out.add(v.substring(0, i) + to + v.substring(i + from.length));
          i = v.indexOf(from, i + 1);
        }
      }
      if (out.length > 64) break; // a long word with many vowels
    }
    out.remove(word);
    return out;
  }

  /// A compound of known words, e.g. Hamster+käfig or Kommunikation+s+fähigkeit.
  bool _isCompound(String word, [int depth = 0]) {
    final w = word.toLowerCase();
    for (var i = w.length - 3; i >= 3; i--) {
      final head = w.substring(i);
      if (!lexicon.spellings(head).any((s) => !_isLower(s))) continue;
      final mod = w.substring(0, i);
      for (final joint in const ['', 's', 'es', 'n', 'en', 'e', 'er']) {
        if (joint.isNotEmpty && !mod.endsWith(joint)) continue;
        final m = mod.substring(0, mod.length - joint.length);
        if (m.length < 3) continue;
        if (lexicon.spellings(m).isNotEmpty ||
            (depth == 0 && _isCompound(m, 1))) {
          return true;
        }
      }
    }
    return false;
  }

  /// Known words one typing slip away from [word].
  List<String> _nearby(String word) {
    final w = word.toLowerCase();
    final seen = <String>{};
    for (var i = 0; i <= w.length; i++) {
      final a = w.substring(0, i), b = w.substring(i);
      if (b.isNotEmpty) seen.add(a + b.substring(1));
      if (b.length > 1) seen.add(a + b[1] + b[0] + b.substring(2));
      for (final c in _letters.split('')) {
        if (b.isNotEmpty) seen.add(a + c + b.substring(1));
        seen.add(a + c + b);
      }
    }
    seen.remove(w);
    final out = <String>{};
    for (final s in seen) {
      out.addAll(lexicon.spellings(s));
      if (out.length > 3) break;
    }
    return out.toList()..sort();
  }
}

/// Whether the model's [corrected] sentence brings in a word that is not
/// German and was not in the learner's [original] ("kaputt" → "kaput"). Such a
/// correction is a mistake of the model's, not the learner's.
bool introducesUnknownWord(
    GermanSpellChecker checker, String original, String corrected) {
  final before = {
    for (final m in GermanSpellChecker._token.allMatches(original))
      m[0]!.toLowerCase()
  };
  for (final m in GermanSpellChecker._token.allMatches(corrected)) {
    final word = m[0]!;
    if (before.contains(word.toLowerCase())) continue;
    if (checker.lexicon.spellings(word).isEmpty && !checker._isCompound(word)) {
      return true;
    }
  }
  return false;
}

final _word = RegExp(r'[\p{L}]+', unicode: true);

/// Whether [corrected] only swaps the learner's words for other accepted
/// spellings ("Saxofon" → "Saxophon", "Foto" → "Photo") or turns the polite
/// Sie into du. Neither is a mistake of the learner's.
bool changesOnlyStyle(String original, String corrected) {
  final a = [for (final m in _word.allMatches(original)) m[0]!];
  final b = [for (final m in _word.allMatches(corrected)) m[0]!];
  if (a.length != b.length) return _politeToDu(original, corrected);
  String plain(String w) => w
      .toLowerCase()
      .replaceAll('ph', 'f')
      .replaceAll('th', 't')
      .replaceAll(RegExp('c(?=[aou])'), 'k')
      .replaceAll(RegExp('c(?=[ei])'), 'z');
  var changed = false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] == b[i]) continue;
    if (plain(a[i]) != plain(b[i])) return _politeToDu(original, corrected);
    changed = true;
  }
  return changed;
}

// The learner addressed someone with Sie (capital, not first word) and the
// "correction" uses du instead, or drops the Sie ("schneiden Sie es" →
// "schneide es").
bool _politeToDu(String original, String corrected) {
  final polite = RegExp(r'(?<!^)(?<![.!?]\s)\b(Sie|Ihnen|Ihr\w*)\b');
  final du = RegExp(r'\b(du|dich|dir|dein\w*)\b', caseSensitive: false);
  return polite.hasMatch(original) &&
      !du.hasMatch(original) &&
      (du.hasMatch(corrected) ||
          // Sie → sie (she/they) is a real fix.
          (!polite.hasMatch(corrected) &&
              !RegExp(r'\bsie\b').hasMatch(corrected)));
}

/// [reply] without its correction when [introducesUnknownWord] or
/// [changesOnlyStyle]; the dictionary's own fixes are added afterwards by
/// [withSpelling].
TutorReply withoutBadCorrection(
    TutorReply reply, String message, GermanSpellChecker checker) {
  final corrected = reply.correction;
  if (corrected == null ||
      !(introducesUnknownWord(checker, message, corrected) ||
          changesOnlyStyle(message, corrected))) {
    return reply;
  }
  return TutorReply(
    reply: reply.reply,
    followUp: reply.followUp,
    followUpTranslation: reply.followUpTranslation,
  );
}

/// [reply] with the dictionary's sure fixes added to its correction, when the
/// model missed them. The model's own correction stays; the explanation says
/// what the dictionary changed.
TutorReply withSpelling(TutorReply reply, String message, SpellReport report) {
  if (report.fixes.isEmpty) return reply;
  // The model made exactly the dictionary's fixes: the dictionary's own words
  // say why, and are always right ("koln" needs an umlaut, not a capital).
  final all = GermanSpellChecker.apply(message, report.fixes);
  if (reply.correction != null && reply.correction!.trim() == all.trim()) {
    return TutorReply(
      reply: reply.reply,
      correction: reply.correction,
      explanation: report.fixes.map((f) => f.note).join(' '),
      followUp: reply.followUp,
      followUpTranslation: reply.followUpTranslation,
    );
  }
  final base = reply.correction ?? message;
  final missed = [
    for (final f in report.fixes)
      if (RegExp('(?<![\\p{L}])${RegExp.escape(f.word)}(?![\\p{L}])',
              unicode: true)
          .hasMatch(base))
        f,
  ];
  if (missed.isEmpty) return reply;
  final fixed = GermanSpellChecker.apply(base, missed);
  final notes = missed.map((f) => f.note).join(' ');
  final earlier = reply.correction == null ? '' : (reply.explanation ?? '');
  return TutorReply(
    reply: reply.reply,
    correction: fixed,
    explanation: [earlier, notes].where((s) => s.trim().isNotEmpty).join(' '),
    followUp: reply.followUp,
    followUpTranslation: reply.followUpTranslation,
  );
}

/// The same for the correction tool: the dictionary's fixes on top of the
/// model's.
CoachReply coachWithSpelling(CoachReply reply, SpellReport report) {
  if (report.fixes.isEmpty) return reply;
  final missed = [
    for (final f in report.fixes)
      if (RegExp('(?<![\\p{L}])${RegExp.escape(f.word)}(?![\\p{L}])',
              unicode: true)
          .hasMatch(reply.corrected))
        f,
  ];
  if (missed.isEmpty) return reply;
  final notes = missed.map((f) => f.note).join(' ');
  return CoachReply(
    original: reply.original,
    corrected: GermanSpellChecker.apply(reply.corrected, missed),
    explanation: reply.wasCorrect ? notes : '${reply.explanation} $notes',
    followUp: reply.followUp,
    followUpTranslation: reply.followUpTranslation,
    wasCorrect: false,
  );
}
