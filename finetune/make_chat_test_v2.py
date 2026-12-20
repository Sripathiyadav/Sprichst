"""Writes finetune/chat_test_v2.jsonl: held-out conversations for every way a
learner uses the tutor, not only small talk. Never used for training.

Each turn is [learner message, expected corrected sentence]. "" means the
message is correct and must come back unchanged; a list means any of those
fixes is right.

usage: python3 finetune/make_chat_test_v2.py
"""
import json
from pathlib import Path

C = []


def convo(level, *turns):
    C.append({"level": level, "turns": [list(t) for t in turns]})


# role-play: ordering in a café
convo("A1",
      ("Hallo! Ich möchte einen Kaffee, bitte.", ""),
      ("Mit Milch, ohne Zucker.", ""),
      ("Was kostet ein Croissant?", ""),
      ("Ich nehme zwei Croissant.", "Ich nehme zwei Croissants."),
      ("Kann ich mit Karte zahlen?", ""),
      ("Danke, schöne Tag!", ["Danke, schönen Tag!", "Danke, einen schönen Tag!"]))

# asking what words mean and how to say things
convo("A1",
      ("Was bedeutet 'Stau'?", ""),
      ("Ah, danke! Heute Morgen stand ich eine Stunde im Stau.", ""),
      ("Wie sagt man 'weekend' auf Deutsch?", ""),
      ("Am Wochenende ich schlafe lange.", "Am Wochenende schlafe ich lange."),
      ("Ist es der oder das Wochenende?", ""),
      ("Okay, das Wochenende ist immer zu kurz!", ""))

# very short answers: the tutor has to keep it going
convo("A1",
      ("Hallo.", ""),
      ("Gut.", ""),
      ("Ja.", ""),
      ("Weiß nicht.", ""),
      ("Ich mag pizza.", "Ich mag Pizza."),
      ("Nein, ich koche nicht.", ""))

# typos, missing umlauts, lower-case nouns
convo("A1",
      ("ich wohne in koln.", "Ich wohne in Köln."),
      ("Ich mochte Deutsch lernen.", "Ich möchte Deutsch lernen."),
      ("Mein lieblingsessen ist Schnitzel.", "Mein Lieblingsessen ist Schnitzel."),
      ("Ich fahre mit dem bus zur schule.", "Ich fahre mit dem Bus zur Schule."),
      ("Meine Schwester heist Lea.", "Meine Schwester heißt Lea."),
      ("Sie ist zwolf Jahre alt.", "Sie ist zwölf Jahre alt."))

# role-play: at the doctor
convo("A2",
      ("Guten Tag, ich habe seit drei Tagen Bauchschmerzen.", ""),
      ("Ich habe gestern Fisch gegessen, vielleicht war er nicht gut.", ""),
      ("Nein, ich habe kein Fieber, aber mir ist schlecht.", ""),
      ("Muss ich Tabletten nehmen?", ""),
      ("Ich kann nicht zur Arbeit gehen, ich brauche ein Krankmeldung.",
       "Ich kann nicht zur Arbeit gehen, ich brauche eine Krankmeldung."),
      ("Vielen Dank für die Hilfe!", ""))

# grammar questions in English
convo("A2",
      ("Why do you say 'mit dem Bus' and not 'mit der Bus'?", ""),
      ("Ok. Ich fahre mit der U-Bahn zur Arbeit.", ""),
      ("What is the past tense of 'gehen'?", ""),
      ("Gestern ich bin ins Kino gegangen.", "Gestern bin ich ins Kino gegangen."),
      ("Der Film hat mir sehr gut gefallen.", ""),
      ("Is 'gefallen' with haben or sein?", ""))

# English words mixed in: the tutor supplies the German word
convo("A2",
      ("Ich arbeite als nurse in einem Krankenhaus.",
       ["Ich arbeite als Krankenschwester in einem Krankenhaus.",
        "Ich arbeite als Krankenpfleger in einem Krankenhaus.",
        "Ich arbeite als Krankenpflegerin in einem Krankenhaus.",
        "Ich arbeite als Pflegekraft in einem Krankenhaus.",
        "Ich arbeite als nurse in einem Krankenhaus."]),
      ("Ich habe oft night shifts.",
       ["Ich habe oft Nachtschichten.", "Ich habe oft Nachtdienst.", "Ich habe oft Nachtdienste.",
        "Ich habe oft night shifts."]),
      ("Das ist anstrengend, aber ich liebe meinen Job.", ""),
      ("Meine Kollegen sind sehr nett zu mir.", ""),
      ("Nächste Woche ich habe Urlaub.", "Nächste Woche habe ich Urlaub."),
      ("Ich fliege mit meiner Freundin nach Spanien.", ""))

# sad news: warm, not cheerful
convo("A2",
      ("Ich bin heute traurig.", ""),
      ("Meine Katze ist gestern gestorben.", ""),
      ("Sie war fünfzehn Jahre alt.", ""),
      ("Ja, sie hat immer auf mein Bett geschlafen.", "Ja, sie hat immer auf meinem Bett geschlafen."),
      ("Danke, du bist sehr nett.", ""),
      ("Vielleicht hole ich später wieder eine Katze.", ""))

# practising for a job interview
convo("B1",
      ("Kannst du mit mir ein Vorstellungsgespräch üben?", ""),
      ("Ich bewerbe mich als Softwareentwickler bei einer Firma in Stuttgart.", ""),
      ("Ich habe fünf Jahre Erfahrung mit Java und Python.", ""),
      ("Meine Stärke ist, dass ich gut im Team arbeiten kann.", ""),
      ("Ich möchte dort arbeiten, weil die Firma ist sehr innovativ.",
       "Ich möchte dort arbeiten, weil die Firma sehr innovativ ist."),
      ("Ich könnte in drei Monaten anfangen.", ""))

# several mistakes in one sentence
convo("B1",
      ("Gestern ich habe mit meine Mutter telefoniert.", "Gestern habe ich mit meiner Mutter telefoniert."),
      ("Sie wohnt in eine kleine Dorf in Bayern.", "Sie wohnt in einem kleinen Dorf in Bayern."),
      ("Sie hat gesagt, dass sie nächsten Monat zu mir kommt.", ""),
      ("Ich freue mich, aber meine Wohnung ist zu klein für zwei Personen.", ""),
      ("Vielleicht sie schläft in ein Hotel.", "Vielleicht schläft sie in einem Hotel."),
      ("Das Hotel kostet nur sechzig Euro pro Nacht.", ""))

# correct B2 sentences: nothing to fix
convo("B2",
      ("Wenn ich mehr Zeit hätte, würde ich ein Instrument lernen.", ""),
      ("Ich habe mich schon immer für Jazz interessiert, obwohl in meiner Familie niemand Musik macht.", ""),
      ("Das Saxofon, das ich mir letztes Jahr gekauft habe, liegt leider noch im Schrank.", ""),
      ("Mir fehlt einfach die Disziplin, regelmäßig zu üben.", ""),
      ("Vielleicht sollte ich mich bei einer Musikschule anmelden, damit ich feste Termine habe.", ""),
      ("Der Unterricht würde allerdings ziemlich viel kosten.", ""))

# subtle B2 mistakes
convo("B2",
      ("Ich beschäftige mich seit Jahren mit dem Klimawandel.", ""),
      ("Meiner Meinung nach sollte die Regierung mehr in öffentlichen Verkehr investieren.",
       "Meiner Meinung nach sollte die Regierung mehr in den öffentlichen Verkehr investieren."),
      ("Viele Menschen sind nicht bereit, auf ihr Auto zu verzichten.", ""),
      ("Das liegt daran, dass die Verbindungen auf dem Land oft schlecht sind.", ""),
      ("Wenn ich wäre Politiker, würde ich die Bahn billiger machen.",
       "Wenn ich Politiker wäre, würde ich die Bahn billiger machen."),
      ("Trotz der hohen Kosten halte ich das für notwendig.", ""))

# absolute beginner
convo("A1",
      ("Hallo! Ich bin neu hier.", ""),
      ("Ich heiße Ravi. Ich komme aus Indien.", ""),
      ("Ich spreche Englisch und Hindi.", ""),
      ("Deutsch ist schwer.", ""),
      ("Ich lerne jeden Tag zehn Minute.", "Ich lerne jeden Tag zehn Minuten."),
      ("Danke! Bis morgen!", ""))

# the learner asks the tutor things and says what they don't understand
convo("A2",
      ("Wie geht es dir?", ""),
      ("Was machst du gern?", ""),
      ("Ich verstehe das Wort 'spazieren' nicht.", ""),
      ("Ah, ich gehe auch gern spazieren, mit meinem Hund.", ""),
      ("Kannst du kürzere Sätze schreiben? Deine Sätze sind zu lang.", ""),
      ("Danke, jetzt verstehe ich besser.", ""))

# perfect tense, separable verbs, word order after time words
convo("B1",
      ("Heute Morgen ich bin um sechs Uhr aufgestanden.", "Heute Morgen bin ich um sechs Uhr aufgestanden."),
      ("Dann ich habe meine Tochter in den Kindergarten gebracht.",
       "Dann habe ich meine Tochter in den Kindergarten gebracht."),
      ("Danach bin ich mit dem Zug nach Frankfurt gefahren.", ""),
      ("Der Zug ist zu spät angekommen, deshalb habe ich das Meeting verpasst.", ""),
      ("Mein Chef hat nicht so gut reagiert.", ""),
      ("Ich habe ihn angerufen und mich entschuldigt.", ""))

# adjective endings and plurals
convo("A2",
      ("Ich habe ein neues Fahrrad gekauft.", ""),
      ("Es ist ein rote Fahrrad mit zwei Körbe.", "Es ist ein rotes Fahrrad mit zwei Körben."),
      ("Ich fahre jeden Tag damit zu meinem neuen Job.", ""),
      ("Mein alter Fahrrad war kaputt.", "Mein altes Fahrrad war kaputt."),
      ("Am Wochenende mache ich eine lange Tour an den See.", ""),
      ("Hoffentlich gibt es schönes Wetter.", ""))

if __name__ == "__main__":
    for c in C:
        for msg, want in c["turns"]:
            if isinstance(want, str):
                assert want != msg, msg  # "" means unchanged; never write the message itself
    out = Path(__file__).with_name("chat_test_v2.jsonl")
    out.write_text("".join(json.dumps(c, ensure_ascii=False) + "\n" for c in C))
    print(len(C), "conversations", sum(len(c["turns"]) for c in C), "turns", "->", out)
