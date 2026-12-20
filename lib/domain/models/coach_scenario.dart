/// A role-play for the AI coach: the coach plays someone in an everyday scene
/// and the learner plays themselves.
///
/// Built-in scenes come with the questions the coach asks, written and checked
/// by hand, so in a scene the coach only chooses the next one instead of
/// writing its own (small models' own questions were the most common mistake).
/// A learner's own scene has no list; the coach writes its questions there.
class CoachScenario {
  const CoachScenario({
    required this.id,
    required this.title,
    required this.setting,
    required this.coachRole,
    this.opener,
    this.openerEnglish,
    this.questions = const [],
    this.formal = false,
    this.custom = false,
  });

  /// A scene the learner described in their own words.
  factory CoachScenario.custom(String description, {String? coachRole}) {
    final text = description.trim();
    final role = coachRole?.trim() ?? '';
    return CoachScenario(
      id: 'custom',
      title: text.length > 40 ? '${text.substring(0, 39)}…' : text,
      setting: text,
      coachRole: role.isEmpty ? 'the other person in this situation' : role,
      // Who the coach is decides; the setting only when no role is given
      // ("send a parcel to my family" is still said to a clerk).
      formal: !_informal.hasMatch(role.isEmpty ? text : role),
      custom: true,
    );
  }

  // Germans say "Sie" to anyone they do not know (a shop, an office, a
  // landlord), "du" to friends, family and people their own age at work.
  static final _informal = RegExp(
      r'\b(friends?|freund\w*|family|familie|mutter|vater|mum|mom|dad|'
      r'bruder|brother|schwester|sister|partner\w*|roommate|flatmate|'
      r'mitbewohner\w*|colleague|kolleg\w*|classmate|mitschüler\w*|'
      r'kid|child|kind|neighbou?r|nachbar\w*|du)\b',
      caseSensitive: false,
      unicode: true);

  final String id;

  /// Short English label for the chip, e.g. "At the café".
  final String title;

  /// What is happening, in English, for the prompt.
  final String setting;

  /// Who the coach plays, in English, e.g. "a waiter in a café in Berlin".
  final String coachRole;

  /// The coach's first line in German; null when the learner starts.
  final String? opener;
  final String? openerEnglish;

  /// The coach's questions for this scene, roughly in the order they come up.
  final List<ScenarioQuestion> questions;

  /// Whether people in this scene say "Sie" to each other (a doctor, a
  /// landlord, an interviewer) rather than "du".
  final bool formal;

  final bool custom;

  /// The question in [questions] with this German text, if any.
  ScenarioQuestion? questionFor(String german) {
    final key = _key(german);
    for (final q in questions) {
      if (_key(q.german) == key) return q;
    }
    return null;
  }

  static String _key(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();
}

class ScenarioQuestion {
  const ScenarioQuestion(this.german, this.english, [this.answeredBy]);
  final String german;
  final String english;

  /// A pattern for things the learner says that already answer this
  /// question ("dunkles Brot" answers "helles oder dunkles Brot?").
  final String? answeredBy;

  /// Whether [learnerText] (what the learner said in the scene) answers it.
  bool answeredIn(String learnerText) =>
      answeredBy != null &&
      RegExp(answeredBy!, caseSensitive: false, unicode: true)
          .hasMatch(learnerText);
}

const builtInScenarios = <CoachScenario>[
  CoachScenario(
    id: 'cafe',
    title: 'At the café',
    setting: 'The learner is a guest in a café in Berlin and orders.',
    coachRole: 'a friendly waiter in the café',
    opener: 'Hallo, herzlich willkommen! Was möchtest du trinken?',
    openerEnglish: 'Hello, welcome! What would you like to drink?',
    questions: [
      ScenarioQuestion('Möchtest du den Kaffee mit Milch oder schwarz?',
          'Would you like the coffee with milk or black?', r'milch|schwarz'),
      ScenarioQuestion(
          'Groß oder klein?', 'Large or small?', r'\bgroß|\bklein'),
      ScenarioQuestion(
          'Möchtest du auch etwas essen?',
          'Would you like something to eat as well?',
          r'kuchen|croissant|\bessen\b|hunger|brötchen'),
      ScenarioQuestion(
          'Wir haben heute Apfelkuchen und Croissants. Was nimmst du?',
          'We have apple cake and croissants today. What will you have?',
          r'kuchen|croissant'),
      ScenarioQuestion(
          'Isst du hier oder nimmst du es mit?',
          'Are you eating here or taking it with you?',
          r'esse (es )?hier|hier essen|mitnehmen|nehme es mit'),
      ScenarioQuestion('Sonst noch etwas?', 'Anything else?',
          r'das (ist|wär|wäre) (alles|es)|sonst nichts|nichts mehr'),
      ScenarioQuestion(
          'Zahlst du bar oder mit Karte?',
          'Are you paying in cash or by card?',
          r'\bbar\b|mit (der )?karte|kreditkarte|ec-karte|karte zahlen'),
      ScenarioQuestion('Möchtest du eine Quittung?',
          'Would you like a receipt?', r'quittung|beleg|kassenbon|rechnung'),
    ],
  ),
  CoachScenario(
    id: 'bakery',
    title: 'At the bakery',
    setting: 'The learner buys bread and rolls at a bakery in the morning.',
    coachRole: 'the baker behind the counter',
    opener: 'Guten Morgen! Was darf es sein?',
    openerEnglish: 'Good morning! What can I get you?',
    questions: [
      ScenarioQuestion('Wie viele Brötchen möchtest du?',
          'How many rolls would you like?', r'brötchen'),
      ScenarioQuestion(
          'Möchtest du helles oder dunkles Brot?',
          'Would you like white or dark bread?',
          r'\bhell|dunkl|dunkel|vollkorn|roggen'),
      ScenarioQuestion('Soll ich das Brot schneiden?',
          'Shall I slice the bread?', r'schneid|geschnitten'),
      ScenarioQuestion(
          'Möchtest du auch etwas Süßes?',
          'Would you like something sweet too?',
          r'süß|kuchen|croissant|berliner|das (ist|wär|wäre) (alles|es)'),
      ScenarioQuestion('Brauchst du eine Tüte?', 'Do you need a bag?', r'tüte'),
      ScenarioQuestion('Sonst noch etwas?', 'Anything else?',
          r'das (ist|wär|wäre) (alles|es)|sonst nichts|nichts mehr'),
      ScenarioQuestion(
          'Zahlst du bar oder mit Karte?',
          'Are you paying in cash or by card?',
          r'\bbar\b|mit (der )?karte|kreditkarte|ec-karte|karte zahlen'),
    ],
  ),
  CoachScenario(
    id: 'introduce',
    title: 'Meet a new colleague',
    setting:
        'It is the learner\'s first day at a new job; a colleague says hello in the kitchen.',
    coachRole: 'a friendly new colleague',
    opener: 'Hallo! Du bist neu hier, oder? Ich bin Jonas. Wie heißt du?',
    openerEnglish:
        'Hi! You\'re new here, aren\'t you? I\'m Jonas. What\'s your name?',
    questions: [
      ScenarioQuestion('Woher kommst du?', 'Where are you from?',
          r'komme aus|bin aus|stamme'),
      ScenarioQuestion('Seit wann wohnst du hier?',
          'How long have you lived here?', r'wohne'),
      ScenarioQuestion(
          'In welcher Abteilung arbeitest du?',
          'Which department do you work in?',
          r'abteilung|arbeite (in|im|bei|als)'),
      ScenarioQuestion('Was hast du vorher gemacht?', 'What did you do before?',
          r'vorher|früher|studiert|gearbeitet'),
      ScenarioQuestion('Wie kommst du zur Arbeit?', 'How do you get to work?',
          r'zu fuß|fahrrad|\bbus\b|bahn|\bauto\b|\bzug\b'),
      ScenarioQuestion('Was machst du gern in deiner Freizeit?',
          'What do you like doing in your free time?', r'freizeit|hobby'),
      ScenarioQuestion('Wollen wir zusammen in der Kantine essen?',
          'Shall we eat together in the canteen?', r'kantine|mittag'),
    ],
  ),
  CoachScenario(
    id: 'doctor',
    title: 'At the doctor’s',
    setting: 'The learner sees a family doctor because they feel ill.',
    coachRole: 'the doctor',
    formal: true,
    opener: 'Guten Tag, bitte setzen Sie sich. Was fehlt Ihnen denn?',
    openerEnglish: 'Hello, please sit down. What seems to be the problem?',
    questions: [
      ScenarioQuestion(
          'Seit wann haben Sie die Beschwerden?',
          'How long have you had the symptoms?',
          r'seit|gestern|vorgestern|\btage|woche'),
      ScenarioQuestion('Haben Sie Fieber?', 'Do you have a temperature?',
          r'fieber|grad|temperatur'),
      ScenarioQuestion('Wo genau tut es weh?', 'Where exactly does it hurt?',
          r'schmerz|tut .*weh|\bweh\b'),
      ScenarioQuestion(
          'Nehmen Sie im Moment Medikamente?',
          'Are you taking any medication at the moment?',
          r'medikament|tablette'),
      ScenarioQuestion(
          'Haben Sie Allergien?', 'Do you have any allergies?', r'allergi'),
      ScenarioQuestion(
          'Brauchen Sie eine Krankmeldung für die Arbeit?',
          'Do you need a sick note for work?',
          r'krankmeldung|krankschreib|attest'),
      ScenarioQuestion(
          'Haben Sie noch Fragen?', 'Do you have any more questions?'),
    ],
  ),
  CoachScenario(
    id: 'train',
    title: 'Train tickets',
    setting: 'The learner buys a train ticket at the counter of a station.',
    coachRole: 'the ticket clerk at the station',
    formal: true,
    opener: 'Guten Tag! Wohin möchten Sie fahren?',
    openerEnglish: 'Hello! Where would you like to travel to?',
    questions: [
      ScenarioQuestion(
          'Wann möchten Sie fahren?',
          'When would you like to travel?',
          r'morgen|heute|\buhr\b|montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag|übermorgen|\bam \d'),
      ScenarioQuestion('Einfach oder hin und zurück?', 'Single or return?',
          r'einfach|hin und zurück|rückfahrt'),
      ScenarioQuestion(
          'Erste oder zweite Klasse?', 'First or second class?', r'klasse'),
      ScenarioQuestion(
          'Möchten Sie einen Sitzplatz reservieren?',
          'Would you like to reserve a seat?',
          r'platz|reserv|fenster|\bgang\b'),
      ScenarioQuestion(
          'Haben Sie eine BahnCard?', 'Do you have a BahnCard?', r'bahncard'),
      ScenarioQuestion(
          'Zahlen Sie bar oder mit Karte?',
          'Are you paying in cash or by card?',
          r'\bbar\b|mit (der )?karte|kreditkarte|ec-karte|karte zahlen'),
      ScenarioQuestion(
          'Brauchen Sie sonst noch etwas?',
          'Do you need anything else?',
          r'das (ist|wär|wäre) (alles|es)|sonst nichts|nichts mehr'),
    ],
  ),
  CoachScenario(
    id: 'flat',
    title: 'Flat viewing',
    setting: 'The learner views a flat to rent; the landlady shows them round.',
    coachRole: 'the landlady',
    formal: true,
    opener:
        'Guten Tag, kommen Sie herein! Das ist die Wohnung. Wie gefällt sie Ihnen?',
    openerEnglish: 'Hello, come in! This is the flat. How do you like it?',
    questions: [
      ScenarioQuestion(
          'Wie viele Personen würden hier wohnen?',
          'How many people would live here?',
          r'allein|personen|mit meine[rm]|partner|familie|kinder'),
      ScenarioQuestion('Was machen Sie beruflich?',
          'What do you do for a living?', r'arbeite|beruf|student|studier'),
      ScenarioQuestion(
          'Haben Sie Haustiere?', 'Do you have pets?', r'haustier|hund|katze'),
      ScenarioQuestion(
          'Ab wann brauchen Sie die Wohnung?',
          'From when do you need the flat?',
          r'ab (dem )?\d|ab (januar|februar|märz|april|mai|juni|juli|august|september|oktober|november|dezember|sofort|nächste)|einziehen|sofort'),
      ScenarioQuestion(
          'Haben Sie Fragen zur Miete?',
          'Do you have questions about the rent?',
          r'miete|nebenkosten|kaution'),
      ScenarioQuestion('Möchten Sie auch den Keller sehen?',
          'Would you like to see the cellar too?', r'keller'),
      ScenarioQuestion('Können Sie mir Ihre Unterlagen schicken?',
          'Can you send me your documents?'),
    ],
  ),
  CoachScenario(
    id: 'weekend',
    title: 'Weekend plans',
    setting: 'Two friends talk about their plans for the weekend.',
    coachRole: 'a good friend',
    opener: 'Hey! Hast du am Wochenende schon etwas vor?',
    openerEnglish: 'Hey! Do you have any plans for the weekend yet?',
    questions: [
      ScenarioQuestion('Was machst du am Samstag?',
          'What are you doing on Saturday?', r'samstag'),
      ScenarioQuestion('Und am Sonntag?', 'And on Sunday?', r'sonntag'),
      ScenarioQuestion('Mit wem triffst du dich?', 'Who are you meeting?',
          r'mit meine|mit freunde|treffe'),
      ScenarioQuestion('Wollen wir zusammen etwas machen?',
          'Shall we do something together?'),
      ScenarioQuestion(
          'Hast du Lust auf Kino oder lieber auf einen Spaziergang?',
          'Do you fancy the cinema or rather a walk?',
          r'kino|spazier'),
      ScenarioQuestion(
          'Um wie viel Uhr passt es dir?', 'What time suits you?', r'\buhr\b'),
      ScenarioQuestion('Wo treffen wir uns?', 'Where shall we meet?',
          r'treffen uns (am|an|vor|im|in|beim)|\bvor dem\b|\bvor der\b'),
    ],
  ),
  CoachScenario(
    id: 'interview',
    title: 'Job interview',
    setting: 'The learner has a job interview at a company in Germany.',
    coachRole: 'the interviewer from the company',
    formal: true,
    opener:
        'Guten Tag, schön, dass Sie da sind. Erzählen Sie doch bitte etwas über sich.',
    openerEnglish:
        'Hello, nice that you are here. Please tell me something about yourself.',
    questions: [
      ScenarioQuestion(
          'Warum interessieren Sie sich für diese Stelle?',
          'Why are you interested in this position?',
          r'interessiere mich|weil'),
      ScenarioQuestion(
          'Welche Erfahrung haben Sie in diesem Bereich?',
          'What experience do you have in this field?',
          r'erfahrung|seit .*jahr'),
      ScenarioQuestion(
          'Was sind Ihre Stärken?', 'What are your strengths?', r'stärke'),
      ScenarioQuestion('Arbeiten Sie lieber allein oder im Team?',
          'Do you prefer working alone or in a team?', r'team|allein'),
      ScenarioQuestion('Wo sehen Sie sich in fünf Jahren?',
          'Where do you see yourself in five years?'),
      ScenarioQuestion('Ab wann könnten Sie anfangen?', 'When could you start?',
          r'anfangen|beginnen|kündigungsfrist'),
      ScenarioQuestion(
          'Haben Sie noch Fragen an uns?', 'Do you have any questions for us?'),
    ],
  ),
];
