/// Runs the coach exactly as the app does (its prompts, JSON schema, parsing,
/// spell check and question guard) against a model in llama-server, over
/// whole conversations, and writes a transcript to grade by hand.
///
/// Not part of `flutter test` (it lives outside test/). Run with
/// tool/coach_eval/run.sh model.gguf test.jsonl transcript.txt [port]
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
final _port = int.parse(_env['EVAL_PORT'] ?? '8299');

Future<String> _ask(
    List<Map<String, String>> messages, Map<String, dynamic> schema) async {
  final client = HttpClient();
  try {
    final req = await client
        .postUrl(Uri.parse('http://127.0.0.1:$_port/v1/chat/completions'));
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(jsonEncode({
      'messages': messages,
      'temperature': 0.2,
      'max_tokens': 320,
      'seed': 7,
      'chat_template_kwargs': {'enable_thinking': false},
      'response_format': {
        'type': 'json_schema',
        'json_schema': {'schema': schema},
      },
    })));
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    return ((jsonDecode(body) as Map)['choices'] as List).first['message']
        ['content'] as String;
  } finally {
    client.close();
  }
}

String _norm(String s) =>
    s.trim().replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'[.!?]+$'), '');

void main() {
  test('coach eval', () async {
    final gz = File('assets/dictionary/de_words.txt.gz').readAsBytesSync();
    final speller = GermanSpellChecker(
        GermanLexicon(utf8.decode(const GZipDecoder().decodeBytes(gz))));
    const guard = ConversationGuard();
    final lines = <String>[];
    var total = 0, auto = 0;
    final convos = File(_env['EVAL_TEST']!).readAsLinesSync();
    for (var ci = 0; ci < convos.length; ci++) {
      final convo = jsonDecode(convos[ci]) as Map<String, dynamic>;
      final level = convo['level'] as String;
      final sceneSpec = convo['scene'];
      final CoachScenario? scene = sceneSpec == null
          ? null
          : sceneSpec is String
              ? builtInScenarios.firstWhere((s) => s.id == sceneSpec)
              : CoachScenario.custom(sceneSpec['setting'] as String,
                  coachRole: sceneSpec['role'] as String?);
      final history = <ConversationTurn>[];
      final sceneAsked = <String>[];
      final sceneSaid = <String>[];
      void remember(ConversationTurn t) {
        history.add(t);
        while (history.length > ConversationGuard.maxTurns) {
          history.removeAt(0);
        }
      }

      lines.add('\n===== ${ci + 1}: $level'
          '${scene == null ? '' : ' · scene: ${scene.title} (coach: ${scene.coachRole})'} =====');
      if (scene?.opener != null) {
        remember(ConversationTurn.tutor(scene!.opener!));
        sceneAsked.add(scene.opener!);
        lines.add('       T0: ${scene.opener}');
      }
      final turns = convo['turns'] as List;
      for (var ti = 0; ti < turns.length; ti++) {
        final msg = turns[ti][0] as String;
        final want = turns[ti][1];
        final id = '${ci + 1}.${ti + 1}';
        total++;
        final spelling = speller.check(msg);
        final context = TutorContext(
            level: level,
            conversation: List.of(history),
            scenario: scene,
            askedInScene: List.of(sceneAsked),
            saidInScene: List.of(sceneSaid),
            spellingNotes: spelling.notes);
        final why = <String>[];
        TutorReply reply;
        try {
          final raw = await _ask([
            {'role': 'system', 'content': systemPrompt(context)},
            {
              'role': 'user',
              'content': chatPrompt(
                  msg,
                  context.conversation,
                  context.spellingNotes,
                  scene,
                  context.askedInScene,
                  context.saidInScene)
            },
          ], chatSchemaFor(sceneChoices(context, msg)));
          reply = guard.freshen(
              withSpelling(
                  withoutBadCorrection(parseTutorReply(raw, msg), msg, speller),
                  msg,
                  spelling),
              [...history, ConversationTurn.learner(msg)],
              level: level,
              scenario: scene,
              askedInScene: sceneAsked,
              saidInScene: sceneSaid);
          if (scene != null) {
            sceneAsked.add(reply.followUp);
            sceneSaid.add(msg);
          }
        } catch (e) {
          why.add('error $e');
          reply = const TutorReply(reply: '', followUp: '');
        }
        final got = reply.correction ?? msg;
        final wants = want is List
            ? want.cast<String>()
            : [(want as String).isEmpty ? msg : want];
        if (!wants.map(_norm).contains(_norm(got))) why.add('correction');
        if (reply.reply.trim().isEmpty ||
            reply.reply.contains('?') ||
            '?'.allMatches(reply.followUp).length != 1) {
          why.add('shape');
        }
        if (why.isNotEmpty) auto++;
        lines.add('[$id] L: $msg');
        if (spelling.notes.isNotEmpty) {
          lines.add('       dict: ${spelling.notes.join(' ')}');
        }
        if (_norm(got) != _norm(msg)) {
          lines.add('       fix: $got  (${reply.explanation ?? ''})');
        }
        lines.add('       T: ${reply.reply}  ||  ${reply.followUp}  '
            '[${reply.followUpTranslation}]'
            '${why.isEmpty ? '' : '   <-- ${why.join(', ')}'}');
        remember(ConversationTurn.learner(msg));
        remember(ConversationTurn.tutor([reply.reply, reply.followUp]
            .where((p) => p.isNotEmpty)
            .join(' ')));
      }
    }
    final head = [
      'Model: ${_env['EVAL_MODEL'] ?? '?'}',
      'turns $total   automatic fails $auto   '
          'AUTO ${(100 * (total - auto) / total).toStringAsFixed(1)}%',
    ];
    File(_env['EVAL_OUT']!)
        .writeAsStringSync('${[...head, ...lines].join('\n')}\n');
    // ignore: avoid_print
    print(head.join('\n'));
  }, timeout: Timeout.none);
}
