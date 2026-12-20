import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/ai/ai_server_settings.dart';
import '../data/local/german_lexicon_loader.dart';
import '../data/ai/cloud_ai_repository.dart';
import '../data/ai/cloud_ai_settings.dart';
import '../data/ai/http_ai_repository.dart';
import '../data/ai/hybrid_ai_repository.dart';
import '../data/on_device/model_manager.dart';
import '../data/on_device/on_device_ai_repository.dart';
import '../data/on_device/on_device_runtime.dart';
import '../data/study_time_store.dart';
import '../data/firestore/firestore_learning_repository.dart';
import '../domain/games/game_models.dart';
import '../domain/games/word_pool.dart';
import '../domain/games/dialogue_game.dart';
import '../domain/learning/achievements.dart';
import '../domain/learning/conversation_guard.dart';
import '../domain/learning/german_spelling.dart';
import '../domain/learning/adaptive_planner.dart';
import '../domain/learning/exam_readiness.dart';
import '../domain/learning/flashcard_deck.dart';
import '../domain/learning/flashcard_scheduler.dart';
import '../domain/learning/learner_insights.dart';
import '../domain/learning/exercise_evaluator.dart';
import '../domain/learning/learning_path.dart';
import '../domain/learning/progress_tracker.dart';
import '../domain/learning/study_time.dart';
import '../domain/learning/tutor_context_builder.dart';
import '../domain/models/curriculum.dart';
import '../domain/models/dialogue_models.dart';
import '../domain/models/learning_models.dart';
import '../domain/repositories/learning_repository.dart';
import '../features/auth/auth_view_model.dart';
import '../features/auth/guest_mode.dart';
import '../shared/input_rules.dart';

/// The signed-in learner's progress, in Firestore with a copy on the device.
final accountRepositoryProvider = Provider<LearningRepository>((ref) {
  return FirestoreLearningRepository();
});

/// Where progress is read and written right now: on this device for a guest,
/// in the account otherwise.
final learningRepositoryProvider = Provider<LearningRepository>((ref) {
  return ref.watch(guestModeProvider) == true
      ? ref.watch(guestRepositoryProvider)
      : ref.watch(accountRepositoryProvider);
});

/// Where the AI gateway is, remembered on this device.
final aiServerSettingsProvider = ChangeNotifierProvider<AiServerSettings>(
    (ref) => AiServerSettings()..load());

final onDeviceRuntimeProvider =
    Provider<OnDeviceRuntime>((ref) => createOnDeviceRuntime());

/// Models downloaded to this phone, and downloads in progress.
final modelManagerProvider = ChangeNotifierProvider<ModelManager>(
    (ref) => ModelManager(ref.watch(onDeviceRuntimeProvider)));

/// The learner's own AI provider, keys and models. Stored on this device only.
final cloudAISettingsProvider =
    ChangeNotifierProvider<CloudAISettings>((ref) => CloudAISettings()..load());

/// The tutor runs on the phone or on the learner's own AI account (Groq,
/// Gemini, OpenAI, Claude, Grok…), as they
/// choose (see [HybridAIRepository]). There is no Sprichst AI server in the
/// shipped path; the developer gateway is only used by debug builds and by
/// anyone who typed an address for it.
final Provider<AIRepository> aiRepositoryProvider =
    Provider<AIRepository>((ref) {
  final models = ref.read(modelManagerProvider);
  final cloudSettings = ref.read(cloudAISettingsProvider);
  return HybridAIRepository(
    onDevice: OnDeviceAIRepository(models),
    server: HttpAIRepository.dynamic(
      baseUrl: () => ref.read(aiServerSettingsProvider).url,
      authToken: () => ref.read(authRepositoryProvider).idToken(),
    ),
    cloud: CloudAIRepository(settings: cloudSettings),
    cloudAvailable: () => ref.read(cloudAISettingsProvider).isConfigured,
    cloudCanTranscribe: () =>
        ref.read(cloudAISettingsProvider).provider.canTranscribe,
    providerName: () => ref.read(cloudAISettingsProvider).provider.name,
    serverEnabled: () => HybridAIRepository.defaultServerEnabled(
        hasCustomAddress: ref.read(aiServerSettingsProvider).isCustom),
    models: models,
  );
});

/// A screen asking the shell to open another tab (Home's "Talk" opens Coach).
/// The shell reads it, switches, and clears it.
final shellTabRequestProvider = StateProvider<int?>((ref) => null);

/// Where the minutes studied each day are kept: on this device, per learner.
final studyTimeStoreProvider =
    Provider<StudyTimeStore>((ref) => SharedPrefsStudyTimeStore(
        // A guest has no uid; nothing is recorded when nobody is learning.
        () => ref.read(authRepositoryProvider).currentUser?.uid ?? 'guest'));

/// Loads the German dictionary for the coach's spell check. Widget tests set
/// it to null: the background isolate does not run under the test clock.
final germanSpellerLoaderProvider =
    Provider<Future<GermanSpellChecker> Function()?>(
        (ref) => () async => GermanSpellChecker(await loadGermanLexicon()));

final appControllerProvider = ChangeNotifierProvider<AppController>((ref) {
  final ai = ref.watch(aiRepositoryProvider);
  final controller = AppController(
    learningRepository: ref.watch(learningRepositoryProvider),
    aiRepository: ai,
    studyTimeStore: ref.watch(studyTimeStoreProvider),
    loadSpeller: ref.watch(germanSpellerLoaderProvider),
  );
  // The repository follows the learner's setting. It is wired here, in one
  // direction only: reading the controller from inside the repository's own
  // provider is a circular dependency that fails every coach request.
  if (ai is HybridAIRepository) {
    ai.preference = () =>
        controller.profile?.aiProviderPreference ??
        AIProviderPreference.automatic;
  }
  return controller;
});

class AppController extends ChangeNotifier {
  AppController(
      {required LearningRepository learningRepository,
      required AIRepository aiRepository,
      StudyTimeStore? studyTimeStore,
      Future<GermanSpellChecker> Function()? loadSpeller})
      : _learningRepository = learningRepository,
        _aiRepository = aiRepository,
        _studyTimeStore = studyTimeStore ?? MemoryStudyTimeStore(),
        _loadSpeller = loadSpeller;

  /// Loads the German dictionary for the coach's spell check; null in tests
  /// that do not need it.
  final Future<GermanSpellChecker> Function()? _loadSpeller;
  Future<GermanSpellChecker?>? _speller;

  /// What the dictionary finds in [text]. Never fails the coach: without the
  /// word list the model corrects on its own, as before.
  Future<SpellReport> _spellCheck(String text) async {
    final load = _loadSpeller;
    if (load == null) return SpellReport.empty;
    _speller ??=
        load().then<GermanSpellChecker?>((c) => c, onError: (_) => null);
    final checker = await _speller;
    if (checker == null) return SpellReport.empty;
    try {
      return checker.check(text);
    } catch (_) {
      return SpellReport.empty;
    }
  }

  final LearningRepository _learningRepository;
  final AIRepository _aiRepository;
  final StudyTimeStore _studyTimeStore;
  final ProgressTracker _tracker = const ProgressTracker();
  final LearningPath _path = const LearningPath();
  final AdaptivePlanner _planner = const AdaptivePlanner();
  final TutorContextBuilder _contextBuilder = const TutorContextBuilder();
  final ConversationGuard _guard = const ConversationGuard();

  final FlashcardDeck _deck = const FlashcardDeck();

  /// Quests finished and badges earned by the most recent session, for the
  /// summary screen to celebrate. Replaced by the next session.
  GamificationResult? lastReward;

  bool isLoading = true;
  LearningProfile? profile;

  /// Minutes studied on each recent day, on this device only.
  StudyTime studyTime = const StudyTime();
  Curriculum curriculum = Curriculum(const []);
  List<Dialogue> dialogues = const [];
  String? error;

  bool get isOnboarded => profile != null;
  List<Lesson> get lessons => curriculum.lessons;
  int get dueReviews =>
      profile?.reviewItems.where((item) => item.isDue).length ?? 0;
  int get pendingMistakes =>
      profile?.reviewItems
          .where((item) => item.kind == ReviewItem.mistakeKind)
          .length ??
      0;
  List<String> get weakSkills {
    final current = profile;
    return current == null ? const [] : _tracker.weakSkills(current);
  }

  /// The lesson Sprichst recommends and why, in plain language.
  PathChoice? get recommendation {
    final current = profile;
    return current == null || curriculum.isEmpty
        ? null
        : _path.choose(current, curriculum);
  }

  Lesson? get currentLesson {
    final current = profile;
    if (current == null || curriculum.isEmpty) return null;
    return curriculum.lessonById(current.currentLessonId) ??
        curriculum.lessons.first;
  }

  /// Skills with something to practise: those of lessons already started.
  List<String> get practisableSkills {
    final current = profile;
    return current == null
        ? const []
        : _planner.practisableSkills(current, curriculum);
  }

  /// What the learner should do next, and why.
  DailyPlan? get plan {
    final current = profile;
    return current == null
        ? null
        : _planner.plan(current, curriculum, now: DateTime.now());
  }

  /// Insights drawn from how the learner answers (not from a "learning style").
  List<LearnerInsight> get insights {
    final current = profile;
    return current == null ? const [] : LearnerInsights.build(current);
  }

  ExamReadiness? get examReadiness {
    final current = profile;
    return current == null || !current.goal.isExam
        ? null
        : ExamReadiness.of(current);
  }

  MockExam? buildMockExam() {
    final current = profile;
    return current == null ? null : MockExam.build(current, curriculum);
  }

  DeckSummary get flashcardSummary {
    final current = _requireProfile();
    return _deck.summary(current, curriculum, DateTime.now());
  }

  List<DeckCard> flashcardSession(
      {int limit = FlashcardDeck.defaultSessionLimit}) {
    final current = _requireProfile();
    return _deck.session(current, curriculum, DateTime.now(), limit: limit);
  }

  /// Words for the games: the learner's own first, topped up from a core list.
  List<VocabItem> gameNouns() => WordPool.nouns(_requireProfile(), curriculum);
  List<VocabItem> gameWords() => WordPool.words(_requireProfile(), curriculum);

  List<Dialogue> dialoguesForLearner() {
    final current = _requireProfile();
    return dialoguesFor(
      dialogues,
      current.currentLevel,
      {...current.preferredTopics, ...current.goal.topics},
    );
  }

  /// The learning state the AI tutor is given.
  TutorContext get tutorContext {
    final current = _requireProfile();
    return _contextBuilder.build(current, curriculum,
        currentLesson: currentLesson);
  }

  /// Connects ahead of time to the learner's own AI provider, when they chose
  /// it, so the first online message has no wait. Safe to call any time.
  void warmUpCloud() {
    final ai = _aiRepository;
    if (ai is HybridAIRepository) unawaited(ai.warmUp());
  }

  Future<void> initialize() async {
    isLoading = true;
    error = null;
    profile = null;
    _conversation.clear();
    _scenario = null;
    _sceneAsked.clear();
    _sceneSaid.clear();
    notifyListeners();

    try {
      curriculum = Curriculum(await _learningRepository.loadLessons());
      dialogues = await _learningRepository.loadDialogues();
      profile = await _learningRepository.loadProfile();
      await _loadStudyTime();
    } catch (_) {
      error = 'We could not restore your saved learning state.';
    } finally {
      isLoading = false;
      notifyListeners();
    }
    warmUpCloud();
    // Load the word list now so the first coach message does not wait for it.
    if (_loadSpeller != null) unawaited(_spellCheck(''));
  }

  /// Pull-to-refresh: sends anything not yet saved, then reads the learner's
  /// profile again. Returns false, changing nothing, when that fails (offline).
  Future<bool> refresh() async {
    if (profile == null) return false;
    try {
      await flushPendingChanges();
      final latest = await _learningRepository.loadProfile();
      if (latest != null) profile = latest;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  void clearSession() {
    isLoading = true;
    profile = null;
    studyTime = const StudyTime();
    curriculum = Curriculum(const []);
    error = null;
    notifyListeners();
  }

  /// Starts the learner at the first lesson of the level they chose, so
  /// choosing A1 does not begin with A0 greetings.
  Future<void> completeOnboarding({
    String language = 'English', // lessons explain in English only, for now
    required CefrLevel level,
    LearningGoal goal = LearningGoal.everyday,
  }) {
    final learner = LearningProfile.newLearner(
            nativeLanguage: language, currentLevel: level)
        .copyWith(goal: goal);
    return _commit(_withNextLesson(learner));
  }

  Future<void> updateProfile(LearningProfile updated) {
    // Moving the level moves the recommended lesson with it.
    final replan = updated.currentLevel != profile?.currentLevel ||
        updated.goal != profile?.goal ||
        !listEquals(updated.preferredTopics, profile?.preferredTopics);
    return _commit(replan ? _withNextLesson(updated) : updated);
  }

  Future<void> resetLearningProgress() async {
    _conversation.clear();
    _scenario = null;
    _sceneAsked.clear();
    _sceneSaid.clear();
    final current = profile;
    if (current == null) return;
    await _commit(_withNextLesson(current.resetLearningProgress()));
    studyTime = const StudyTime();
    await _clearStudyTime();
    notifyListeners();
  }

  LearningProfile _withNextLesson(LearningProfile learner) => learner.copyWith(
        currentLessonId: _path.nextLesson(learner, curriculum)?.id,
      );

  Future<void> deleteLearningData() async {
    await _learningRepository.deleteLearningData();
    await _clearStudyTime();
    studyTime = const StudyTime();
    profile = null;
    curriculum = Curriculum(const []);
    notifyListeners();
  }

  /// Records that the learner opened [lesson]. Best effort: a failed save must
  /// never stop someone from studying.
  Future<void> startLesson(Lesson lesson) async {
    final before = profile;
    if (before == null) return;
    final started = _tracker.startLesson(before, lesson);
    if (identical(started, before)) return;
    try {
      await _commit(started);
    } catch (_) {}
  }

  /// Applies a finished lesson. [spent] is how long the learner worked on it;
  /// it goes into the week's minutes.
  Future<SessionOutcome> completeLesson(
      Lesson lesson, List<ExerciseResult> results,
      {Duration spent = Duration.zero}) async {
    final before = _requireProfile();
    final now = DateTime.now();
    final update =
        _tracker.completeLesson(before, lesson, curriculum, results, now: now);
    final scored = results.where((r) => !r.isRetry);
    await _commitWithRewards(
      update.profile,
      QuestEvent(lessons: 1, correctIds: _correctIds(scored)),
      now,
      spent: spent,
    );
    return (xpEarned: update.xpEarned, leveledUpTo: update.leveledUpTo);
  }

  /// Applies a practice or review session.
  Future<SessionOutcome> completePractice(List<ExerciseResult> results,
      {Duration spent = Duration.zero}) async {
    final before = _requireProfile();
    final now = DateTime.now();
    final update =
        _tracker.completePractice(before, curriculum, results, now: now);
    final scored = results.where((r) => !r.isRetry);
    await _commitWithRewards(
      update.profile,
      QuestEvent(correctIds: _correctIds(scored)),
      now,
      spent: spent,
    );
    return (xpEarned: update.xpEarned, leveledUpTo: null);
  }

  static List<String> _correctIds(Iterable<ExerciseResult> results) => [
        for (final r in results)
          if (r.isCorrect) r.exercise.id
      ];

  /// Applies a finished flashcard session.
  Future<SessionOutcome> completeFlashcards(List<CardReview> reviews,
      {Duration spent = Duration.zero}) async {
    final before = _requireProfile();
    final now = DateTime.now();
    final update = _tracker.completeFlashcards(before, reviews, now: now);
    await _commitWithRewards(
      update.profile,
      QuestEvent(
        cards: reviews.length,
        correct: reviews.where((r) => r.rating.recalled).length,
        // A session shorter than the cap means nothing else was due or new.
        clearedCards: reviews.length < FlashcardDeck.defaultSessionLimit,
      ),
      now,
      spent: spent,
    );
    return (xpEarned: update.xpEarned, leveledUpTo: null);
  }

  /// Applies a finished mini-game.
  Future<SessionOutcome> completeGame(GameOutcome outcome,
      {Duration spent = Duration.zero}) async {
    final before = _requireProfile();
    final now = DateTime.now();
    final update = _tracker.completeGame(before, outcome, now: now);
    await _commitWithRewards(
      update.profile,
      QuestEvent(games: 1, correct: outcome.correct),
      now,
      spent: spent,
    );
    return (xpEarned: update.xpEarned, leveledUpTo: null);
  }

  /// Saves [next] together with quest progress and any badges it has earned,
  /// and adds [spent] to today's minutes.
  Future<void> _commitWithRewards(
    LearningProfile next,
    QuestEvent event,
    DateTime now, {
    Duration spent = Duration.zero,
  }) async {
    final reward = Achievements.apply(next, event, now);
    await _commit(reward.profile);
    lastReward = reward.hasNews ? reward : null;
    await recordStudyTime(spent, now: now);
    notifyListeners();
  }

  /// Adds [spent] to the minutes studied today, for time that is not a scored
  /// session (a coach conversation, writing practice). Best effort: the chart
  /// is a nicety and must never stop anyone from studying.
  Future<void> recordStudyTime(Duration spent, {DateTime? now}) async {
    if (spent <= Duration.zero || profile == null) return;
    studyTime = studyTime.add(spent, now ?? DateTime.now());
    notifyListeners();
    try {
      await _studyTimeStore.save(studyTime);
    } catch (_) {}
  }

  /// Reads the week's minutes. A failure leaves the chart empty; it never
  /// stops the app from opening.
  Future<void> _loadStudyTime() async {
    try {
      studyTime = await _studyTimeStore.load();
    } catch (_) {
      studyTime = const StudyTime();
    }
  }

  Future<void> _clearStudyTime() async {
    try {
      await _studyTimeStore.clear();
    } catch (_) {}
  }

  /// A practice session chosen from the learner's history, optionally limited
  /// to [skillIds]. Empty until the learner has started a lesson.
  List<Exercise> practiceExercises(
      {Iterable<String>? skillIds, int limit = 6}) {
    final current = profile;
    if (current == null) return const [];
    return _planner.buildSession(current, curriculum,
        now: DateTime.now(), skillIds: skillIds, limit: limit);
  }

  /// Speaks [text] with the learner's chosen voice and speed. [voice] overrides
  /// the saved voice (used to preview voices in settings).
  Future<SpeechAudio> speak(String text, {String? voice}) {
    final current = _requireProfile();
    final clean = sanitizeText(text);
    if (clean.isEmpty) throw ArgumentError('There is nothing to say.');
    return _aiRepository.synthesizeSpeech(
      clean,
      tutorContext,
      voice: voice ?? current.voice,
      speechRate: current.speechRate,
    );
  }

  /// The voices the gateway offers, or the built-in list when it is offline.
  Future<VoiceList> loadVoices() async {
    try {
      return await _aiRepository.listVoices();
    } catch (_) {
      return VoiceList.offline;
    }
  }

  /// Transcribes a recorded clip.
  Future<String> transcribe(AudioCapture audio) async =>
      (await _aiRepository.transcribeAudio(audio, tutorContext)).text;

  Future<CoachReply> correctGerman(String text) async {
    final clean = _nonEmpty(text);
    final spelling = await _spellCheck(clean);
    final reply = await _aiRepository.correctGerman(
        clean, tutorContext.copyWith(spellingNotes: spelling.notes));
    return coachWithSpelling(reply, spelling);
  }

  /// Sends profile changes that are still waiting to the cloud (they are
  /// gathered for a few seconds to save writes). Never throws: whatever cannot
  /// be sent stays on the device and is pushed next time.
  Future<void> flushPendingChanges() async {
    try {
      await _learningRepository.flush();
    } catch (_) {}
  }

  /// The recent turns of the coach conversation, shared by text and voice
  /// mode, so the tutor builds on what was said instead of starting over.
  final List<ConversationTurn> _conversation = [];

  List<ConversationTurn> get conversation => List.unmodifiable(_conversation);

  /// Runs [action] with every AI request answered on the phone. Offered to the
  /// learner after the cloud could not answer; never done on its own.
  Future<T> onThePhone<T>(Future<T> Function() action) => runOnPhone(action);

  /// Forgets the conversation so far; the next message starts a new one,
  /// outside any scene.
  void startNewConversation() {
    _conversation.clear();
    _scenario = null;
    _sceneAsked.clear();
    _sceneSaid.clear();
  }

  CoachScenario? _scenario;

  /// The questions the coach has asked in the current scene.
  final List<String> _sceneAsked = [];

  /// What the learner has said in the current scene.
  final List<String> _sceneSaid = [];

  /// The role-play the coach is in, if any.
  CoachScenario? get scenario => _scenario;

  /// Starts a role-play: a new conversation in which the coach plays its part.
  /// A built-in scene's opening line counts as the coach's first turn, so its
  /// question is not asked again.
  void startScenario(CoachScenario scenario) {
    _conversation.clear();
    _scenario = scenario;
    _sceneAsked.clear();
    _sceneSaid.clear();
    final opener = scenario.opener;
    if (opener != null) {
      _remember(ConversationTurn.tutor(opener));
      _sceneAsked.add(opener);
    }
    notifyListeners();
  }

  /// Leaves the scene; the coach goes back to ordinary conversation.
  void endScenario() {
    _conversation.clear();
    _scenario = null;
    _sceneAsked.clear();
    _sceneSaid.clear();
    notifyListeners();
  }

  /// Translates a pasted or typed text. It needs no profile: translating is a
  /// tool, not a lesson.
  Future<String> translate(String text, TranslationDirection direction) {
    final clean = sanitizeText(text, maxLength: InputLimits.translation);
    if (clean.isEmpty) throw ArgumentError('Write or paste a text first.');
    return _aiRepository.translate(clean, direction);
  }

  Future<TutorReply> chat(String message) async {
    final text = _nonEmpty(message);
    final scene = _scenario;
    final context = tutorContext;
    final earlier = List<ConversationTurn>.of(_conversation);
    final spelling = await _spellCheck(text);
    final raw = await _aiRepository.chat(
      text,
      context.copyWith(
          conversation: earlier,
          scenario: scene,
          askedInScene: List.of(_sceneAsked),
          saidInScene: List.of(_sceneSaid),
          spellingNotes: spelling.notes),
    );
    // What the learner just said counts too: if it answers the question the
    // model is about to ask (their name, say), asking it would be silly.
    final checker = await _speller;
    final checked =
        checker == null ? raw : withoutBadCorrection(raw, text, checker);
    final reply = _guard.freshen(withSpelling(checked, text, spelling),
        [...earlier, ConversationTurn.learner(text)],
        level: context.level,
        scenario: scene,
        askedInScene: _sceneAsked,
        saidInScene: _sceneSaid);
    if (scene != null) {
      _sceneAsked.add(reply.followUp);
      _sceneSaid.add(text);
    }
    _remember(ConversationTurn.learner(text));
    _remember(ConversationTurn.tutor(
        [reply.reply, reply.followUp].where((p) => p.isNotEmpty).join(' ')));
    return reply;
  }

  void _remember(ConversationTurn turn) {
    _conversation.add(turn);
    while (_conversation.length > ConversationGuard.maxTurns) {
      _conversation.removeAt(0);
    }
  }

  /// Text for the tutor, cleaned and within the server's limit.
  String _nonEmpty(String text) {
    final clean = sanitizeText(text);
    if (clean.isEmpty) throw ArgumentError('Write something first.');
    return clean;
  }

  LearningProfile _requireProfile() {
    final current = profile;
    if (current == null) {
      throw StateError('Complete onboarding before chatting with the coach.');
    }
    return current;
  }

  /// Shows [next] immediately, then saves it. A failed save rolls the screen
  /// back to the last saved state so the UI never claims what is not stored.
  Future<void> _commit(LearningProfile next) async {
    final previous = profile;
    profile = next;
    notifyListeners();

    try {
      await _learningRepository.saveProfile(next);
    } catch (_) {
      profile = previous;
      error = 'We could not save your changes. Please try again.';
      notifyListeners();
      rethrow;
    }
  }
}
