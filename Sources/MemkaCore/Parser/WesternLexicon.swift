import Foundation

/// Словарь одного языка. Всё — строчными и без диакритики: так нормализуются и слова фразы.
struct WesternLexicon: @unchecked Sendable {   // NSRegularExpression потокобезопасен
    let language: Language
    let personPrepositions: Set<String>
    var beforeName: Set<String> = []
    let personVerbs: Set<String>
    let blocking: Set<String>
    let conjunctions: Set<String>
    let speechVerbs: Set<String>
    let notNames: Set<String>
    var asksWhy: Set<String> = []
    let reason: NSRegularExpression
    let reminder: NSRegularExpression
    /// Частые слова: по ним узнаётся язык; именами не бывают.
    let common: Set<String>
    let due: DuePatterns

    private static func words(_ s: String) -> Set<String> { Set(s.split(whereSeparator: \.isWhitespace).map(String.init)) }
    private static func regex(_ s: String) -> NSRegularExpression { try! NSRegularExpression(pattern: s, options: [.caseInsensitive]) }

    static let all = [english, italian, spanish, portuguese, german, french]

    // MARK: English

    private static let english = WesternLexicon(
        language: .en,
        personPrepositions: words("to with for from"),
        beforeName: words("mr mrs ms dr"),
        personVerbs: words("remind call ask tell write email mail text message send forward give return reply answer show thank congratulate meet pay invite help contact ping phone ring inform update buy visit"),
        blocking: words("at on in by about of into over under without via through and or"),
        conjunctions: words("and or"),
        speechVerbs: words("say tell ask want remind request write"),
        notNames: words("i me my we us our you your he she it they them his her their the a an ok hi hello thanks please god new"),
        reason: regex(#"(?:,\s*)?(?<!\p{L})(because|'cause|cuz)(?!\p{L})"#),
        reminder: regex(#"^\s*(?:please\s+)?(?:remind\s+me|reminder|don['’]?t\s+forget)(?:\s+(?:to|that|about))?(?!\p{L})"#),
        common: words("the a an is are need should must what when this that buy check pay book milk bread meeting report contract get make do finish review prepare order"),
        due: DuePatterns(.init(
            before: "on|by|until|till|before|for|this|the|due",
            offsets: [(#"(?:the\s+)?day\s+after\s+tomorrow"#, 2), ("tomorrow", 1), ("today", 0)],
            keptOffsets: [("tonight", 0)],
            weekdays: ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"],
            nextBefore: "next", nextSkipsWeek: true,
            months: ["january|jan", "february|feb", "march|mar", "april|apr", "may", "june|jun", "july|jul", "august|aug", "september|sept|sep", "october|oct", "november|nov", "december|dec"],
            inWord: "in", dayUnit: "days?", weekUnit: "weeks?", monthUnit: "months?",
            numbers: ["a": 1, "an": 1, "one": 1, "two": 2, "a couple of": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10],
            nextWeek: #"next\s+week"#, weekend: #"(?:(?:on|at|over|this)\s+)(?:the\s+)?weekend"#,
            ordinal: "st|nd|rd|th", link: #"of\s+"#, monthFirst: true)))

    // MARK: Italiano

    private static let italian = WesternLexicon(
        language: .it,
        personPrepositions: words("a ad con da per al allo alla all dal dalla dall col"),
        beforeName: words("il la lo l signor signora sig dott dottor dottoressa"),
        personVerbs: words("ricordare chiamare telefonare chiedere dire scrivere mandare inviare inoltrare dare restituire rispondere mostrare ringraziare incontrare pagare invitare aiutare contattare avvisare comprare sentire vedere"),
        blocking: words("in su di del della dei sul sulla nel nella senza tra fra via e o"),
        conjunctions: words("e o"),
        speechVerbs: words("dire chiedere volere ricordare scrivere"),
        notNames: words("io mi me noi ci tu ti voi vi lui lei loro il lo la le gli un una ok ciao grazie dio nuovo"),
        asksWhy: words("chiedere sapere capire spiegare"),
        reason: regex(#"(?:,\s*)?(?<!\p{L})(perch[eéè]|poich[eéè]|siccome|dato\s+che|visto\s+che)(?!\p{L})"#),
        reminder: regex(#"^\s*(?:ricordami|ricordarmi|ricordati|promemoria)(?:\s+(?:di|che))?(?!\p{L})"#),
        common: words("comprare fare pagare prenotare pane latte riunione contratto rapporto che devo bisogna serve controllare preparare finire ordinare"),
        due: DuePatterns(.init(
            before: "di|per|entro|questo|questa|il|lo|la|fino a|prima di|da",
            offsets: ["dopodomani": 2, "domani": 1, "oggi": 0].sorted { $0.value > $1.value }.map { ($0.key, $0.value) },
            keptOffsets: [("stasera|stanotte", 0)],
            weekdays: ["domenica", "lunedi", "martedi", "mercoledi", "giovedi", "venerdi", "sabato"],
            nextBefore: "prossimo|prossima", nextAfter: "prossimo|prossima",
            months: ["gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno", "luglio", "agosto", "settembre", "ottobre", "novembre", "dicembre"],
            inWord: "tra|fra", dayUnit: "giorn[oi]", weekUnit: "settiman[ae]", monthUnit: "mes[ei]",
            numbers: ["un": 1, "una": 1, "due": 2, "tre": 3, "quattro": 4, "cinque": 5, "sei": 6, "sette": 7, "otto": 8, "nove": 9, "dieci": 10],
            nextWeek: #"settimana\s+prossima|prossima\s+settimana"#, weekend: #"(?:nel|questo|il)\s+(?:weekend|fine\s+settimana)"#,
            ordinal: "°|º", link: #"di\s+"#)))

    // MARK: Español

    private static let spanish = WesternLexicon(
        language: .es,
        personPrepositions: words("a con para al"),
        beforeName: words("el la senor senora sr sra don dona"),
        personVerbs: words("recordar llamar preguntar pedir decir escribir mandar enviar reenviar dar devolver responder contestar mostrar agradecer felicitar ver quedar pagar invitar ayudar contactar avisar comprar hablar"),
        blocking: words("en de del sobre por sin via y o e"),
        conjunctions: words("y o e"),
        speechVerbs: words("decir pedir preguntar querer recordar escribir"),
        notNames: words("yo me mi nosotros nos tu te usted el ella ellos le les lo la los las un una ok hola gracias dios nuevo"),
        reason: regex(#"(?:,\s*)?(?<!\p{L})(porque|ya\s+que|puesto\s+que|dado\s+que)(?!\p{L})"#),
        reminder: regex(#"^\s*(?:recu[eé]rdame|recordarme|recordatorio|acu[eé]rdame|no\s+olvidar)(?:\s+(?:de|que))?(?!\p{L})"#),
        common: words("comprar hacer pagar reservar pan leche reunion contrato informe que tengo hay revisar preparar terminar pedir los las una unos"),
        due: DuePatterns(.init(
            before: "el|para|este|esta|antes del|hasta el|hasta|al|del",
            offsets: [(#"pasado\s+manana"#, 2), ("(?<!la )(?<!esta )(?<!por )manana", 1), ("hoy", 0)],
            keptOffsets: [(#"esta\s+noche|esta\s+tarde"#, 0)],
            weekdays: ["domingo", "lunes", "martes", "miercoles", "jueves", "viernes", "sabado"],
            nextBefore: "proximo", nextAfter: #"proximo|que\s+viene"#,
            months: ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre|setiembre", "octubre", "noviembre", "diciembre"],
            inWord: "en|dentro de", dayUnit: "dias?", weekUnit: "semanas?", monthUnit: "mes(?:es)?",
            numbers: ["un": 1, "una": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7, "ocho": 8, "nueve": 9, "diez": 10],
            nextWeek: #"(?:la\s+)?(?:semana\s+que\s+viene|proxima\s+semana|semana\s+proxima)"#, weekend: #"(?:el|este)\s+(?:fin\s+de\s+semana|finde)"#,
            ordinal: "º", link: #"de\s+|del\s+"#)))

    // MARK: Português

    private static let portuguese = WesternLexicon(
        language: .pt,
        personPrepositions: words("a ao com para pro pra aos"),
        beforeName: words("o a senhor senhora sr sra dr dra dona"),
        personVerbs: words("lembrar ligar telefonar perguntar pedir dizer escrever mandar enviar encaminhar dar devolver responder mostrar agradecer encontrar pagar convidar ajudar contactar avisar comprar falar"),
        blocking: words("em no na de do da sobre por sem via e ou"),
        conjunctions: words("e ou"),
        speechVerbs: words("dizer pedir perguntar querer lembrar escrever"),
        notNames: words("eu me mim nos tu te voce ele ela eles lhe o a os as um uma ok ola obrigado obrigada deus novo"),
        asksWhy: words("perguntar saber entender explicar"),
        reason: regex(#"(?:,\s*)?(?<!\p{L})(porque|j[aá]\s+que|visto\s+que|uma\s+vez\s+que)(?!\p{L})|,\s*pois(?!\p{L})"#),
        reminder: regex(#"^\s*(?:lembra-me|lembre-me|me\s+lembr[ea]|lembrar-me|lembrete|n[aã]o\s+esquecer)(?:\s+(?:de|que))?(?!\p{L})"#),
        common: words("comprar fazer pagar reservar pao leite reuniao contrato relatorio que tenho preciso verificar preparar terminar encomendar os as uma ao"),
        due: DuePatterns(.init(
            before: "na|no|nesta|neste|esta|este|para|ate|ate a|ate ao|a|ao|em",
            offsets: [(#"depois\s+de\s+amanha"#, 2), ("amanha", 1), ("hoje", 0)],
            keptOffsets: [(#"(?:hoje\s+a|esta)\s+noite"#, 0)],
            weekdays: ["domingo", #"segunda-feira|segunda\s+feira|(?<=na )segunda|(?<=ate )segunda|(?<=proxima )segunda"#,
                       #"terca-feira|terca\s+feira|(?<=na )terca|(?<=ate )terca|(?<=proxima )terca"#,
                       #"quarta-feira|quarta\s+feira|(?<=na )quarta|(?<=ate )quarta|(?<=proxima )quarta"#,
                       #"quinta-feira|quinta\s+feira|(?<=na )quinta|(?<=ate )quinta|(?<=proxima )quinta"#,
                       #"sexta-feira|sexta\s+feira|sexta"#, "sabado"],
            nextBefore: "proxima|proximo", nextAfter: #"proxima|que\s+vem"#,
            months: ["janeiro", "fevereiro", "marco", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"],
            inWord: "em|daqui a|dentro de", dayUnit: "dias?", weekUnit: "semanas?", monthUnit: "mes(?:es)?",
            numbers: ["um": 1, "uma": 1, "dois": 2, "duas": 2, "tres": 3, "quatro": 4, "cinco": 5, "seis": 6, "sete": 7, "oito": 8, "nove": 9, "dez": 10],
            nextWeek: #"proxima\s+semana|semana\s+que\s+vem|semana\s+proxima"#, weekend: #"(?:no|neste|este)\s+fim\s+de\s+semana"#,
            ordinal: "º", link: #"de\s+"#)))

    // MARK: Deutsch

    private static let german = WesternLexicon(
        language: .de,
        personPrepositions: words("mit an von fur bei zu zum zur vom beim"),
        beforeName: words("der die dem den das herr herrn frau dr"),
        personVerbs: words("erinnern anrufen rufen fragen sagen schreiben schicken senden weiterleiten geben zuruckgeben antworten zeigen danken gratulieren treffen bezahlen einladen helfen kontaktieren informieren bitten kaufen sprechen"),
        blocking: words("in im auf uber um aus ohne nach vor unter und oder wegen"),
        conjunctions: words("und oder"),
        speechVerbs: words("sagen bitten fragen wollen mochten erinnern schreiben"),
        notNames: words("ich mir mich wir uns du dir dich sie ihr ihnen er ihm ihn es der die das den dem ein eine ok hallo danke bitte gott neu"),
        reason: regex(#"(?:,\s*)?(?<!\p{L})(weil)(?!\p{L})|,\s*(?:denn|da)(?!\p{L})"#),
        reminder: regex(#"^\s*(?:erinner[e]?\s+mich|erinnerung|nicht\s+vergessen)(?:\s*:)?(?:\s+(?:daran|an))?(?:\s*,?\s*(?:dass|zu))?(?!\p{L})"#),
        common: words("kaufen machen bezahlen buchen brot milch termin vertrag bericht muss soll nicht den einen prufen vorbereiten fertig bestellen das ist"),
        due: DuePatterns(.init(
            before: "am|bis|bis zum|fur|diesen|dieser|den|vor|zum|ab",
            offsets: [("ubermorgen", 2), ("(?<!am )(?<!guten )(?<!jeden )(?<!diesen )(?<!heute )morgen", 1), ("heute", 0)],
            weekdays: ["sonntag", "montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag|sonnabend"],
            nextBefore: "nachsten|nachster|kommenden|kommender",
            months: ["januar|janner", "februar", "marz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"],
            inWord: "in", dayUnit: "tag(?:en|e)?", weekUnit: "wochen?", monthUnit: "monat(?:en|e)?",
            numbers: ["einem": 1, "einer": 1, "ein": 1, "zwei": 2, "drei": 3, "vier": 4, "funf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9, "zehn": 10],
            nextWeek: #"(?:nachste[rn]?|kommende[rn]?)\s+woche"#, weekend: #"(?:am|dieses)\s+wochenende"#,
            ordinal: #"\."#, link: "(?!)")))

    // MARK: Français

    private static let french = WesternLexicon(
        language: .fr,
        personPrepositions: words("a avec pour chez au"),
        beforeName: words("m mme monsieur madame mlle dr"),
        personVerbs: words("rappeler appeler telephoner demander dire ecrire envoyer transferer donner rendre repondre montrer remercier feliciter rencontrer voir payer inviter aider contacter prevenir acheter parler"),
        blocking: words("en dans sur de du des d sans via par et ou"),
        conjunctions: words("et ou"),
        speechVerbs: words("dire demander vouloir rappeler ecrire"),
        notNames: words("je j me m moi nous tu te toi vous il elle ils elles lui leur le la les l un une ok salut merci dieu nouveau"),
        reason: regex(#"(?:,\s*)?(?<!\p{L})(parce\s+qu(?:e|['’])|puisqu(?:e|['’]))|,\s*car(?!\p{L})"#),
        reminder: regex(#"^\s*(?:rappelle-moi|rappelez-moi|me\s+rappeler|rappel|ne\s+pas\s+oublier)(?:\s*:)?(?:\s+(?:de(?!\p{L})|que(?!\p{L})|d['’]))?"#),
        common: words("acheter faire payer reserver pain lait reunion contrat rapport que dois faut verifier preparer finir commander les des une est"),
        due: DuePatterns(.init(
            before: "le|ce|cette|pour|avant|avant le|d'ici|d'ici a|jusqu'a|jusqu'au|des|la",
            offsets: [("apres-demain|apres demain", 2), ("demain", 1), ("aujourd'hui|aujourdhui", 0)],
            keptOffsets: [(#"ce\s+soir"#, 0)],
            weekdays: ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"],
            nextBefore: "prochain", nextAfter: "prochain",
            months: ["janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet", "aout", "septembre", "octobre", "novembre", "decembre"],
            inWord: "dans", dayUnit: "jours?", weekUnit: "semaines?", monthUnit: "mois",
            numbers: ["un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "six": 6, "sept": 7, "huit": 8, "neuf": 9, "dix": 10],
            nextWeek: #"semaine\s+prochaine"#, weekend: #"(?:ce|le)\s+week-?\s?end"#,
            ordinal: "er", link: "(?!)")))
}
