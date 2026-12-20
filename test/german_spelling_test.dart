import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sprichst/domain/learning/german_spelling.dart';
import 'package:sprichst/domain/models/learning_models.dart';

void main() {
  group('changesOnlyStyle', () {
    test('accepted spelling variants are not mistakes', () {
      expect(changesOnlyStyle('Ich spiele Saxofon.', 'Ich spiele Saxophon.'),
          isTrue);
      expect(changesOnlyStyle('Das Foto ist schön.', 'Das Photo ist schön.'),
          isTrue);
    });
    test('polite Sie turned into du is not a mistake', () {
      expect(
          changesOnlyStyle('Können Sie mir die Haare schneiden?',
              'Kannst du mir die Haare schneiden?'),
          isTrue);
      expect(
          changesOnlyStyle(
              'Ja, bitte schneiden Sie es.', 'Ja, bitte schneide es.'),
          isTrue);
    });
    test('real corrections stay', () {
      expect(changesOnlyStyle('Ich habe ein Hund.', 'Ich habe einen Hund.'),
          isFalse);
      expect(changesOnlyStyle('Er schlaft viel.', 'Er schläft viel.'), isFalse);
      expect(
          changesOnlyStyle('Sie kommt morgen.', 'Sie kommt morgen.'), isFalse);
      expect(changesOnlyStyle('Kannst du kommen?', 'Kannst du bitte kommen?'),
          isFalse);
    });
  });

  late GermanSpellChecker checker;

  setUpAll(() {
    final gz = File('assets/dictionary/de_words.txt.gz').readAsBytesSync();
    checker = GermanSpellChecker(
        GermanLexicon(utf8.decode(const GZipDecoder().decodeBytes(gz))));
  });

  Map<String, String> fixes(String s) =>
      {for (final f in checker.check(s).fixes) f.word: f.fixed};

  test('knows ordinary German, with any case at the start', () {
    for (final s in [
      'Ich arbeite in einem Krankenhaus in Hamburg.',
      'Am Abend koche ich Pasta.',
      'Der Weg ist zwölf Kilometer lang und dauert ungefähr vierzig Minuten.',
      'Ich habe einen Hamsterkäfig und eine Kommunikationsfähigkeit.',
      'Mein Lieblingsessen ist Schnitzel.',
      'Ich heiße Ravi. Ich komme aus Indien.',
    ]) {
      expect(checker.check(s).isEmpty, isTrue, reason: s);
    }
  });

  test('fixes missing capitals, umlauts and ß', () {
    expect(fixes('Ich mag pizza.'), {'pizza': 'Pizza'});
    expect(fixes('ich wohne in koln.'), {'ich': 'Ich', 'koln': 'Köln'});
    expect(fixes('Meine Schwester heist Lea.'), {'heist': 'heißt'});
    expect(fixes('Sie ist zwolf Jahre alt.'), {'zwolf': 'zwölf'});
    expect(fixes('Ich fahre mit dem bus zur schule.'),
        {'bus': 'Bus', 'schule': 'Schule'});
  });

  test('leaves pre-1996 spellings out of the dictionary', () {
    expect(checker.lexicon.contains('muß'), isFalse);
    expect(checker.lexicon.contains('muss'), isTrue);
    expect(checker.lexicon.contains('März'), isTrue);
  });

  test('passes English words and unsure cases to the tutor, unchanged', () {
    final r = checker.check('Ich arbeite als nurse in einem Krankenhaus.');
    expect(r.fixes, isEmpty);
    expect(r.unsure.single.word, 'nurse');
    expect(r.notes.single, contains('not'));
  });

  test('skips an English question and quoted words', () {
    expect(checker.check("What is the past tense of 'gehen'?").isEmpty, isTrue);
    expect(checker.check("Was bedeutet 'Stau'?").isEmpty, isTrue);
  });

  test("the dictionary explains its own fixes, not the model", () {
    const raw = TutorReply(
        reply: 'Köln ist schön.',
        correction: 'Ich wohne in Köln.',
        explanation: 'Write Köln with a capital letter.',
        followUp: 'Wohnst du gern dort?');
    final out = withSpelling(
        raw, 'ich wohne in koln.', checker.check('ich wohne in koln.'));
    expect(out.correction, 'Ich wohne in Köln.');
    expect(out.explanation, isNot(contains('Write Köln with a capital')));
    expect(out.explanation, contains('Köln'));
  });

  test('adds what the model missed to its correction', () {
    final report = checker.check('Sie ist zwolf Jahre alt.');
    final reply = withSpelling(
        const TutorReply(reply: 'Schön.', followUp: 'Und du?'),
        'Sie ist zwolf Jahre alt.',
        report);
    expect(reply.correction, 'Sie ist zwölf Jahre alt.');
    expect(reply.explanation, contains('zwölf'));

    // Already fixed by the model: the same correction, in the dictionary's
    // words.
    const done = TutorReply(
        reply: 'Schön.',
        correction: 'Sie ist zwölf Jahre alt.',
        explanation: 'Spelling.',
        followUp: 'Und du?');
    final kept = withSpelling(done, 'Sie ist zwolf Jahre alt.', report);
    expect(kept.correction, done.correction);
    expect(kept.explanation, contains('zwölf'));
  });
}
