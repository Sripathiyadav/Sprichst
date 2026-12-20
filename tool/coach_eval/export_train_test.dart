/// Turns hand-written coach conversations into training rows, using the app's
/// own prompts (systemPrompt, chatPrompt, the scene's open questions, the
/// dictionary's notes), so the model is trained on exactly what the phone
/// sends. It also checks the tutor's side: a built-in scene's follow-up must be
/// one the app would offer, a formal scene never says "du", and every word of
/// the tutor's German must be in the dictionary.
///
/// Not part of `flutter test`. Run:
///   EXPORT_IN=finetune/v9/a.jsonl,finetune/v9/b.jsonl \
///   EXPORT_OUT=finetune/data/v9_convos.jsonl \
///   flutter test tool/coach_eval/export_train_test.dart
///
/// Input, one conversation per line:
///   {"level": "A2", "scene": "bakery" | {"setting": …, "role": …} | null,
///    "turns": [[message, corrected, explanation, reply, followUp,
///               followUpTranslation], …]}
/// corrected is "" when the message has no mistake; in a built-in scene the
/// translation may be "" (the app takes it from the scene).
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sprichst/data/on_device/on_device_ai_repository.dart';
import 'package:sprichst/domain/learning/conversation_guard.dart';
import 'package:sprichst/domain/learning/german_spelling.dart';
import 'package:sprichst/domain/models/learning_models.dart';

final _env = Platform.environment;

final _informalAddress = RegExp(r'\b(du|dich|dir|dein\w*)\b');
// "Sie" after a lower-case word or a comma is "you", not a sentence start.
final _formalAddress = RegExp(r'[a-zäöüß,]\s+(Sie|Ihnen|Ihre?[mnrs]?)\b');

void main() {
  test('export', () {
    final gz = File('assets/dictionary/de_words.txt.gz').readAsBytesSync();
    final speller = GermanSpellChecker(
        GermanLexicon(utf8.decode(const GZipDecoder().decodeBytes(gz))));
    const guard = ConversationGuard();
    final rows = <String>[];
    final problems = <String>[];
    var turnsTotal = 0;

    for (final path in _env['EXPORT_IN']!.split(',')) {
      final lines = File(path).readAsLinesSync();
      for (var ci = 0; ci < lines.length; ci++) {
        if (lines[ci].trim().isEmpty) continue;
        final where = '${path.split('/').last}:${ci + 1}';
        final convo = jsonDecode(lines[ci]) as Map<String, dynamic>;
        final level = convo['level'] as String;
        final spec = convo['scene'];
        final CoachScenario? scene = spec == null
            ? null
            : spec is String
                ? builtInScenarios.firstWhere((s) => s.id == spec)
                : CoachScenario.custom(spec['setting'] as String,
                    coachRole: spec['role'] as String?);
        final history = <ConversationTurn>[];
        final asked = <String>[];
        final said = <String>[];
        void remember(ConversationTurn t) {
          history.add(t);
          while (history.length > ConversationGuard.maxTurns) {
            history.removeAt(0);
          }
        }

        if (scene?.opener != null) {
          remember(ConversationTurn.tutor(scene!.opener!));
          asked.add(scene.opener!);
        }
        final turns = convo['turns'] as List;
        for (var ti = 0; ti < turns.length; ti++) {
          turnsTotal++;
          final t = (turns[ti] as List).cast<String>();
          final id = '$where turn ${ti + 1}';
          final [msg, corrected, explanation, reply, followUp, followUpEn] = t;
          final spelling = speller.check(msg);
          final context = TutorContext(
              level: level,
              conversation: List.of(history),
              scenario: scene,
              askedInScene: List.of(asked),
              saidInScene: List.of(said),
              spellingNotes: spelling.notes);
          final choices = sceneChoices(context, msg);

          // --- checks on the tutor's side --------------------------------
          if (!followUp.trim().endsWith('?')) {
            problems.add('$id: follow-up is not a question: $followUp');
          }
          if (reply.contains('?')) problems.add('$id: reply has a question');
          if (reply.trim().isEmpty) problems.add('$id: empty reply');
          if (corrected.isNotEmpty && explanation.isEmpty) {
            problems.add('$id: correction without explanation');
          }
          if (corrected.isEmpty && explanation.isNotEmpty) {
            problems.add('$id: explanation without correction');
          }
          if (corrected == msg) problems.add('$id: corrected equals message');
          if (choices != null) {
            if (!choices.contains(followUp)) {
              problems.add('$id: "$followUp" is not open; open: $choices');
            }
          } else {
            final before = guard.askedQuestions([
              ...history,
              for (final q in asked) ConversationTurn.tutor(q),
            ]);
            if (guard.repeats(followUp, before,
                nameKnown: guard.learnerGaveName(
                    [...history, ConversationTurn.learner(msg)]))) {
              problems.add('$id: follow-up repeats an earlier one: $followUp');
            }
            if (followUpEn.trim().isEmpty) {
              problems.add('$id: missing translation');
            }
          }
          final tutorText = '$reply $followUp';
          if (scene != null && scene.formal &&
              _informalAddress.hasMatch(tutorText)) {
            problems.add('$id: "du" in a formal scene: $tutorText');
          }
          if (scene != null && !scene.formal &&
              _formalAddress.hasMatch(tutorText)) {
            problems.add('$id: "Sie" in an informal scene? $tutorText');
          }
          for (final text in [reply, followUp, if (corrected.isNotEmpty) corrected]) {
            final r = speller.check(text);
            for (final f in r.fixes) {
              problems.add('$id: dictionary fix "${f.word}" → "${f.fixed}" in: $text');
            }
            for (final u in r.unsure) {
              problems.add('$id: unknown word "${u.word}" in: $text');
            }
          }

          // --- the training row ------------------------------------------
          final target = <String, String>{
            'corrected': corrected.isEmpty ? msg : corrected,
            'explanation': explanation,
            'reply': reply,
            'followUp': followUp,
            // The built-in scene schema has no translation: the app has it.
            if (choices == null) 'followUpTranslation': followUpEn,
          };
          rows.add(jsonEncode({
            'task': 'chat',
            'kind': '${scene == null ? 'v9chat' : scene.custom ? 'v9custom' : 'v9scene'}'
                '${explanation.isEmpty ? '' : '-mistake'}',
            'level': level,
            'messages': [
              {'role': 'system', 'content': systemPrompt(context)},
              {
                'role': 'user',
                'content': chatPrompt(msg, context.conversation,
                    context.spellingNotes, scene, context.askedInScene,
                    context.saidInScene)
              },
              {'role': 'assistant', 'content': jsonEncode(target)},
            ],
          }));

          remember(ConversationTurn.learner(msg));
          remember(ConversationTurn.tutor('$reply $followUp'.trim()));
          if (scene != null) {
            asked.add(followUp);
            said.add(msg);
          }
        }
      }
    }
    File(_env['EXPORT_OUT']!).writeAsStringSync('${rows.join('\n')}\n');
    // ignore: avoid_print
    print('turns $turnsTotal  rows ${rows.length}  problems ${problems.length}');
    for (final p in problems) {
      // ignore: avoid_print
      print('PROBLEM $p');
    }
  });
}
