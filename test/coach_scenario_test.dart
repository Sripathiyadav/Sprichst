import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sprichst/app/app_controller.dart';
import 'package:sprichst/data/on_device/on_device_ai_repository.dart';
import 'package:sprichst/domain/learning/conversation_guard.dart';
import 'package:sprichst/domain/learning/german_spelling.dart';
import 'package:sprichst/domain/models/learning_models.dart';

import 'support/fakes.dart';
import 'support/mock_ai_repository.dart';

const _guard = ConversationGuard();
final _cafe = builtInScenarios.firstWhere((s) => s.id == 'cafe');

void main() {
  group('built-in scenes', () {
    test('every scene has a role, an opener and translated questions', () {
      final ids = <String>{};
      for (final s in builtInScenarios) {
        expect(ids.add(s.id), isTrue, reason: s.id);
        expect(s.opener, isNotEmpty, reason: s.id);
        expect(s.openerEnglish, isNotEmpty, reason: s.id);
        expect(s.questions.length, greaterThanOrEqualTo(5), reason: s.id);
        for (final q in s.questions) {
          expect(q.german, endsWith('?'), reason: q.german);
          expect(q.english, endsWith('?'), reason: q.german);
          // Formal scenes say Sie, informal ones du, never mixed.
          final formal = RegExp(r'\b(Sie|Ihnen|Ihre?)\b').hasMatch(q.german);
          final informal = RegExp(r'\b(du|dich|dir|dein\w*)\b').hasMatch(q.german);
          expect(formal && !s.formal, isFalse, reason: q.german);
          expect(informal && s.formal, isFalse, reason: q.german);
        }
      }
    });

    test('the model may only pick a scene question that is still open', () {
      final asked = [
        const ConversationTurn.tutor('Was möchtest du trinken?'),
        const ConversationTurn.learner('Einen Kaffee, bitte.'),
        const ConversationTurn.tutor(
            'Gern. Möchtest du den Kaffee mit Milch oder schwarz?'),
        const ConversationTurn.learner('Mit Milch.'),
      ];
      final choices = sceneChoices(TutorContext(
          level: 'A1', scenario: _cafe, conversation: asked))!;
      expect(choices, isNot(contains(_cafe.questions.first.german)));
      expect(choices, contains('Groß oder klein?'));
      final schema = chatSchemaFor(choices);
      expect(
          ((schema['properties'] as Map)['followUp'] as Map)['enum'], choices);
      expect(chatSchemaFor(null), same(chatSchema));
    });

    test('an off-list or repeated question becomes the next open one', () {
      final fresh = _guard.freshen(
        const TutorReply(
            reply: 'Sehr gern.', followUp: 'Wie heißt du eigentlich?'),
        const [ConversationTurn.tutor('Was möchtest du trinken?')],
        level: 'A1',
        scenario: _cafe,
      );
      expect(fresh.followUp, _cafe.questions.first.german);
      expect(fresh.followUpTranslation, _cafe.questions.first.english);

      final picked = _guard.freshen(
        const TutorReply(reply: 'Gut.', followUp: 'Sonst noch etwas?'),
        const [],
        level: 'A1',
        scenario: _cafe,
      );
      expect(picked.followUp, 'Sonst noch etwas?');
      expect(picked.followUpTranslation, 'Anything else?');
    });

    test('a question asked earlier in the scene is never offered again', () {
      // Long ago: no longer in the last turns, but asked in this scene.
      final open = _guard.openQuestions(_cafe, const [],
          ['Was möchtest du trinken?', 'Groß oder klein?']);
      expect(open.map((q) => q.german), isNot(contains('Groß oder klein?')));
      final fresh = _guard.freshen(
        const TutorReply(reply: 'Gut.', followUp: 'Groß oder klein?'),
        const [],
        level: 'A1',
        scenario: _cafe,
        askedInScene: const ['Groß oder klein?'],
      );
      expect(fresh.followUp, isNot('Groß oder klein?'));
    });

    test('the prompt puts the coach in its role and lists the questions', () {
      final system =
          systemPrompt(TutorContext(level: 'A1', scenario: _cafe));
      expect(system, contains('You play a friendly waiter in the café'));
      expect(system, contains('"du"'));
      final prompt = chatPrompt('Einen Kaffee, bitte.', const [], const [],
          _cafe);
      expect(prompt, contains('- Groß oder klein?'));
      final doctor = builtInScenarios.firstWhere((s) => s.id == 'doctor');
      expect(systemPrompt(TutorContext(level: 'A2', scenario: doctor)),
          contains('"Sie"'));
    });

    test('a question the learner already answered is not asked', () {
      final bakery = builtInScenarios.firstWhere((s) => s.id == 'bakery');
      // What the learner is writing now counts as well.
      final choices = sceneChoices(
          TutorContext(level: 'A1', scenario: bakery),
          'Vier Brötchen und ein dunkles Brot, bitte.')!;
      expect(choices, isNot(contains('Wie viele Brötchen möchtest du?')));
      expect(choices, isNot(contains('Möchtest du helles oder dunkles Brot?')));
      expect(choices, contains('Soll ich das Brot schneiden?'));
      expect(
          chatPrompt('Vier Brötchen und ein dunkles Brot, bitte.', const [],
              const [], bakery),
          isNot(contains('- Wie viele Brötchen')));
      // A ticket ("Fahrkarte") is not paying by card.
      final train = builtInScenarios.firstWhere((s) => s.id == 'train');
      expect(
          _guard
              .openQuestions(train, const [
                ConversationTurn.learner('Ich möchte eine Fahrkarte kaufen.')
              ])
              .map((q) => q.german),
          contains('Zahlen Sie bar oder mit Karte?'));
    });

    test('a scene question like the opener is still its own question', () {
      // "Wann möchten Sie fahren?" shares most words with the opener
      // "Wohin möchten Sie fahren?" but asks something else.
      final train = builtInScenarios.firstWhere((s) => s.id == 'train');
      expect(
          _guard.openQuestions(train, [ConversationTurn.tutor(train.opener!)],
              [train.opener!]).map((q) => q.german),
          contains('Wann möchten Sie fahren?'));
    });

    test('when the scene has nothing left to ask, the coach closes it', () {
      final asked = [for (final q in _cafe.questions) q.german];
      final fresh = _guard.freshen(
        const TutorReply(reply: 'Gern.', followUp: 'Groß oder klein?'),
        const [],
        level: 'A1',
        scenario: _cafe,
        askedInScene: asked,
      );
      expect(fresh.followUp, 'Und sonst, was gibt es Neues?');
      expect(fresh.followUpTranslation, isNotEmpty);
    });

    test('a learner\'s own scene never jumps to an everyday question', () {
      final own = CoachScenario.custom('I return a broken phone to a shop',
          coachRole: 'the shop assistant');
      final fresh = _guard.freshen(
        const TutorReply(reply: 'Ich verstehe.', followUp: 'Was ist passiert?'),
        const [ConversationTurn.tutor('Guten Tag. Was ist passiert?')],
        level: 'A2',
        scenario: own,
      );
      expect(fresh.followUp, 'Kann ich sonst noch etwas für Sie tun?');
    });

    test('a learner\'s own scene is formal unless it is among friends', () {
      expect(CoachScenario.custom('I return a broken phone to a shop').formal,
          isTrue);
      expect(
          CoachScenario.custom(
                  'Ich rufe bei der Hausverwaltung an, weil die Heizung kaputt ist')
              .formal,
          isTrue);
      expect(CoachScenario.custom('Planning a trip with my friend').formal,
          isFalse);
      expect(
          CoachScenario.custom('Dinner', coachRole: 'my flatmate').formal,
          isFalse);
      expect(
          CoachScenario.custom('I send a parcel to my family',
                  coachRole: 'the clerk')
              .formal,
          isTrue);
    });

    test('a learner\'s own scene lets the coach write its questions', () {
      final own = CoachScenario.custom('I return a broken phone to a shop',
          coachRole: 'the shop assistant');
      expect(own.custom, isTrue);
      expect(sceneChoices(TutorContext(level: 'B1', scenario: own)), isNull);
      final prompt = chatPrompt('Hallo, mein Handy ist kaputt.', const [],
          const [], own);
      expect(prompt, contains('that the shop assistant would ask next'));
      expect(systemPrompt(TutorContext(level: 'B1', scenario: own)),
          contains('I return a broken phone to a shop'));
      expect(CoachScenario.custom('At the post office').coachRole,
          isNotEmpty);
    });
  });

  test('a made-up form of address is dropped', () {
    String clean(String s) => ConversationGuard.withoutPlaceholderName(s);
    expect(clean('Das ist schön, Sprichst!'), 'Das ist schön!');
    expect(clean("Das ist gut, [learner's name]. Toll!"), 'Das ist gut. Toll!');
    expect(clean('Das tut mir leid, Sprichst. Ich hoffe es.'),
        'Das tut mir leid. Ich hoffe es.');
    // The verb stays.
    expect(clean('Sprichst du Deutsch?'), 'Sprichst du Deutsch?');
  });

  group('the controller', () {
    late _Recorder ai;
    late AppController app;

    setUp(() async {
      ai = _Recorder();
      final gz = File('assets/dictionary/de_words.txt.gz').readAsBytesSync();
      final lexicon =
          GermanLexicon(utf8.decode(const GZipDecoder().decodeBytes(gz)));
      app = AppController(
        learningRepository: InMemoryLearningRepository(
          LearningProfile.newLearner(
              nativeLanguage: 'English', currentLevel: CefrLevel.a1),
        ),
        aiRepository: ai,
        loadSpeller: () async => GermanSpellChecker(lexicon),
      );
      await app.initialize();
    });

    test('sends the scene and remembers its opener as asked', () async {
      app.startScenario(_cafe);
      final reply = await app.chat('Einen Kaffee, bitte.');
      expect(ai.contexts.single.scenario, same(_cafe));
      expect(ai.contexts.single.conversation.single.text, _cafe.opener);
      expect(_cafe.questionFor(reply.followUp), isNotNull);
      app.endScenario();
      expect(app.scenario, isNull);
      expect(app.conversation, isEmpty);
    });

    test('the dictionary\'s fixes reach the model and the correction',
        () async {
      final reply = await app.chat('Sie ist zwolf Jahre alt.');
      expect(ai.contexts.single.spellingNotes.single, contains('zwölf'));
      expect(reply.correction, 'Sie ist zwölf Jahre alt.');
      expect(reply.explanation, contains('zwölf'));
    });

    test('a correction that brings in a non-word is dropped', () async {
      ai.next = const TutorReply(
          reply: 'Oh.',
          correction: 'Die Heizung in meiner Wohnung ist kaput.',
          explanation: 'Dative.',
          followUp: 'Seit wann?');
      final reply = await app.chat('Die Heizung in meine Wohnung ist kaputt.');
      expect(reply.correction, isNull);
    });

    test('the scene remembers every question it asked', () async {
      app.startScenario(_cafe);
      final asked = <String>[];
      for (var i = 0; i < 6; i++) {
        asked.add((await app.chat('Ja, gern.')).followUp);
      }
      expect(asked.toSet().length, asked.length, reason: asked.join('\n'));
      expect(ai.contexts.last.askedInScene, contains(_cafe.opener));
    });

    test('an answer from early in the scene still counts', () async {
      final bakery = builtInScenarios.firstWhere((s) => s.id == 'bakery');
      app.startScenario(bakery);
      for (final m in [
        'Ich möchte vier Brötchen.',
        'Ja.', 'Nein.', 'Ja, gern.', 'Nein, danke.', 'Gut.',
      ]) {
        await app.chat(m);
      }
      final last = ai.contexts.last;
      // Long out of the recent turns, but said in this scene.
      expect(last.conversation.map((t) => t.text),
          isNot(contains('Ich möchte vier Brötchen.')));
      expect(last.saidInScene, contains('Ich möchte vier Brötchen.'));
      expect(sceneChoices(last) ?? const <String>[],
          isNot(contains('Wie viele Brötchen möchtest du?')));
    });

    test('a new conversation leaves the scene', () {
      app.startScenario(_cafe);
      app.startNewConversation();
      expect(app.scenario, isNull);
    });
  });
}

/// Records what it is sent and answers with no correction.
class _Recorder extends MockAIRepository {
  final contexts = <TutorContext>[];
  TutorReply next = const TutorReply(reply: 'Gern.', followUp: 'Was noch?');

  @override
  Future<TutorReply> chat(String message, TutorContext context) async {
    contexts.add(context);
    return next;
  }
}
