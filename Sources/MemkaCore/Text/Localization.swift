import Foundation
import Observation

/// Язык интерфейса или фраз. Фразы понимаем на любом из них, независимо от языка интерфейса.
public enum Language: String, CaseIterable, Identifiable, Sendable {
    case ru, uk, en, it, es, pt, de, fr
    public var id: Self { self }
    public var title: String {
        switch self {
        case .ru: "Русский"
        case .uk: "Українська"
        case .en: "English"
        case .it: "Italiano"
        case .es: "Español"
        case .pt: "Português"
        case .de: "Deutsch"
        case .fr: "Français"
        }
    }
    public var locale: Locale { Locale(identifier: self == .en ? "en_GB" : rawValue) }

    /// Текущий язык. Наблюдаемый: экраны SwiftUI, где вызывали `L`, перерисуются сами. Менять с главного потока.
    public static var current: Language {
        get { Box.shared.language }
        set { Box.shared.language = newValue }
    }

    @Observable final class Box: @unchecked Sendable {
        static let shared = Box()
        var language: Language = .ru
    }
}

/// Перевод на текущий язык. Ключ — русский текст; `{0}`, `{1}` — места для `args`. Нет перевода — видно русский.
public func L(_ key: String, _ args: CustomStringConvertible...) -> String {
    let language = Language.current
    var s = language == .ru ? key : Translations.table[key]?[language] ?? key
    for (i, a) in args.enumerated() { s = s.replacingOccurrences(of: "{\(i)}", with: a.description) }
    return s
}

enum Translations {
    static let table: [String: [Language: String]] = {
        var out: [String: [Language: String]] = [:]
        for line in text.split(separator: "\n") {
            let cells = line.components(separatedBy: " | ").map { $0.trimmingCharacters(in: .whitespaces) }
            out[cells[0]] = Dictionary(uniqueKeysWithValues: zip([.uk, .en, .it, .es, .pt, .de, .fr], cells.dropFirst()))
        }
        return out
    }()

    /// русский | українська | English | italiano | español | português | Deutsch | français
    private static let text = """
    Я | Я | Me | Io | Yo | Eu | Ich | Moi
    Поиск | Пошук | Search | Cerca | Buscar | Pesquisar | Suche | Rechercher
    Корзина | Кошик | Trash | Cestino | Papelera | Lixo | Papierkorb | Corbeille
    Архив | Архів | Archive | Archivio | Archivo | Arquivo | Archiv | Archives
    сегодня | сьогодні | today | oggi | hoy | hoje | heute | aujourd’hui
    вчера | вчора | yesterday | ieri | ayer | ontem | gestern | hier
    позавчера | позавчора | 2 days ago | l’altro ieri | anteayer | anteontem | vorgestern | avant-hier
    {0} день назад | {0} день тому | {0} days ago | {0} giorni fa | hace {0} días | há {0} dias | vor {0} Tagen | il y a {0} jours
    {0} дня назад | {0} дні тому | {0} days ago | {0} giorni fa | hace {0} días | há {0} dias | vor {0} Tagen | il y a {0} jours
    {0} дней назад | {0} днів тому | {0} days ago | {0} giorni fa | hace {0} días | há {0} dias | vor {0} Tagen | il y a {0} jours
    Сегодня | Сьогодні | Today | Oggi | Hoy | Hoje | Heute | Aujourd’hui
    На сегодня дел нет | На сьогодні справ немає | Nothing due today | Niente per oggi | Nada para hoy | Nada para hoje | Heute nichts fällig | Rien pour aujourd’hui
    Что кому напомнить… | Що кому нагадати… | What to remind, and whom… | Cosa ricordare e a chi… | Qué recordar y a quién… | O que lembrar e a quem… | Wen woran erinnern… | Quoi rappeler, et à qui…
    Enter — записать · Esc — закрыть | Enter — записати · Esc — закрити | Enter — save · Esc — close | Invio — salva · Esc — chiudi | Intro — guardar · Esc — cerrar | Enter — guardar · Esc — fechar | Enter — sichern · Esc — schließen | Entrée — enregistrer · Échap — fermer
    @имя — указать человека · ↓ или прокрутка — все заметки | @ім’я — вказати людину · ↓ або прокрутка — усі нотатки | @name — pick a person · ↓ or scroll — all notes | @nome — scegli la persona · ↓ o scorri — tutte le note | @nombre — elegir persona · ↓ o desplazar — todas las notas | @nome — escolher pessoa · ↓ ou deslizar — todas as notas | @Name — Person wählen · ↓ oder scrollen — alle Notizen | @nom — choisir la personne · ↓ ou défiler — toutes les notes
    @ — новый человек: допишите имя | @ — нова людина: допишіть ім’я | @ — new person: finish the name | @ — nuova persona: completa il nome | @ — persona nueva: completa el nombre | @ — pessoa nova: complete o nome | @ — neue Person: Namen ergänzen | @ — nouvelle personne : complétez le nom
    дописать | дописати | complete | completa | completar | completar | ergänzen | compléter
    новый: {0} | нова людина: {0} | new: {0} | nuovo: {0} | nuevo: {0} | novo: {0} | neu: {0} | nouveau : {0}
    комментарий: {0} | коментар: {0} | comment: {0} | commento: {0} | comentario: {0} | comentário: {0} | Kommentar: {0} | commentaire : {0}
    другой | інша людина | someone else | un’altra persona | otra persona | outra pessoa | andere Person | quelqu’un d’autre
    в «{0}» | у «{0}» | to “{0}” | in «{0}» | a «{0}» | para «{0}» | zu „{0}“ | dans « {0} »
    Имя и псевдонимы… | Ім’я та псевдоніми… | Name and aliases… | Nome e alias… | Nombre y alias… | Nome e alcunhas… | Name und Aliasse… | Nom et alias…
    Объединить с… | Об’єднати з… | Merge with… | Unisci con… | Combinar con… | Juntar com… | Zusammenführen mit… | Fusionner avec…
    В архив | До архіву | Archive person | Archivia | Archivar | Arquivar | Archivieren | Archiver
    Вернуть из архива | Повернути з архіву | Unarchive | Ripristina dall’archivio | Sacar del archivo | Tirar do arquivo | Aus dem Archiv holen | Sortir des archives
    Удалить (заметки — в «{0}») | Видалити (нотатки — до «{0}») | Delete (notes go to “{0}”) | Elimina (le note vanno in «{0}») | Eliminar (las notas van a «{0}») | Eliminar (as notas vão para «{0}») | Löschen (Notizen zu „{0}“) | Supprimer (notes vers « {0} »)
    Пробел — вернуть · ⌘Z — отменить | Пробіл — повернути · ⌘Z — скасувати | Space — restore · ⌘Z — undo | Spazio — ripristina · ⌘Z — annulla | Espacio — restaurar · ⌘Z — deshacer | Espaço — restaurar · ⌘Z — anular | Leertaste — zurückholen · ⌘Z — rückgängig | Espace — restaurer · ⌘Z — annuler
    Пробел — отметить · Enter — править · ⌘M — перенести · ⌫ — удалить · ⌘Z — отменить · ⌘N — новая | Пробіл — позначити · Enter — редагувати · ⌘M — перенести · ⌫ — видалити · ⌘Z — скасувати · ⌘N — нова | Space — check · Enter — edit · ⌘M — move · ⌫ — delete · ⌘Z — undo · ⌘N — new | Spazio — spunta · Invio — modifica · ⌘M — sposta · ⌫ — elimina · ⌘Z — annulla · ⌘N — nuova | Espacio — marcar · Intro — editar · ⌘M — mover · ⌫ — eliminar · ⌘Z — deshacer · ⌘N — nueva | Espaço — marcar · Enter — editar · ⌘M — mover · ⌫ — eliminar · ⌘Z — anular · ⌘N — nova | Leertaste — abhaken · Enter — bearbeiten · ⌘M — verschieben · ⌫ — löschen · ⌘Z — rückgängig · ⌘N — neu | Espace — cocher · Entrée — modifier · ⌘M — déplacer · ⌫ — supprimer · ⌘Z — annuler · ⌘N — nouvelle
    Действия с человеком | Дії з людиною | Person actions | Azioni sulla persona | Acciones de la persona | Ações da pessoa | Aktionen zur Person | Actions sur la personne
    Разложить по людям | Розкласти за людьми | Sort by person | Smista per persona | Repartir por persona | Distribuir por pessoa | Auf Personen verteilen | Répartir par personne
    В части заметок есть имя. ⌘Z отменит. | У частині нотаток є ім’я. ⌘Z скасує. | Some notes mention a name. ⌘Z undoes it. | Alcune note contengono un nome. ⌘Z annulla. | Algunas notas contienen un nombre. ⌘Z lo deshace. | Algumas notas contêm um nome. ⌘Z anula. | Einige Notizen enthalten einen Namen. ⌘Z macht es rückgängig. | Certaines notes contiennent un nom. ⌘Z annule.
    Новая заметка | Нова нотатка | New note | Nuova nota | Nota nueva | Nova nota | Neue Notiz | Nouvelle note
    Ничего не нашлось | Нічого не знайдено | Nothing found | Nessun risultato | Sin resultados | Nada encontrado | Nichts gefunden | Aucun résultat
    Пока пусто | Поки порожньо | Nothing here yet | Ancora vuoto | Aún no hay nada | Ainda vazio | Noch leer | Encore vide
    Правый ⌘ дважды — записать | Правий ⌘ двічі — записати | Right ⌘ twice to add a note | ⌘ destro due volte per annotare | ⌘ derecho dos veces para anotar | ⌘ direito duas vezes para anotar | Rechte ⌘ zweimal für neue Notiz | ⌘ droite deux fois pour noter
    Сделано: {0} | Зроблено: {0} | Done: {0} | Fatto: {0} | Hecho: {0} | Feito: {0} | Erledigt: {0} | Fait : {0}
    Вернуть | Повернути | Restore | Ripristina | Restaurar | Restaurar | Zurückholen | Restaurer
    Править… | Редагувати… | Edit… | Modifica… | Editar… | Editar… | Bearbeiten… | Modifier…
    Перенести… | Перенести… | Move… | Sposta… | Mover… | Mover… | Verschieben… | Déplacer…
    Это человек | Це людина | This is a person | È una persona | Es una persona | É uma pessoa | Das ist eine Person | C’est une personne
    Удалить | Видалити | Delete | Elimina | Eliminar | Eliminar | Löschen | Supprimer
    Снять отметку | Зняти позначку | Mark as not done | Segna come da fare | Marcar como pendiente | Marcar como por fazer | Als offen markieren | Marquer comme à faire
    Отметить сделанным | Позначити зробленим | Mark as done | Segna come fatto | Marcar como hecho | Marcar como feito | Als erledigt markieren | Marquer comme fait
    Записано: «{0}» | Записано: «{0}» | Written as: “{0}” | Scritto così: «{0}» | Escrito así: «{0}» | Escrito assim: «{0}» | Notiert als: „{0}“ | Noté ainsi : « {0} »
    {0} — новый человек | {0} — нова людина | {0} is a new person | {0} è una nuova persona | {0} es una persona nueva | {0} é uma pessoa nova | {0} ist eine neue Person | {0} est une nouvelle personne
    Уже у человека: {0} | Уже в людини: {0} | Already with {0} | Già assegnata a {0} | Ya está con {0} | Já está com {0} | Schon bei {0} | Déjà chez {0}
    Это {0} | Це {0} | This is {0} | È {0} | Es {0} | É {0} | Das ist {0} | C’est {0}
    Что | Що | What | Cosa | Qué | O quê | Was | Quoi
    Комментарий | Коментар | Comment | Commento | Comentario | Comentário | Kommentar | Commentaire
    * и пробел — пункт · ⌘B · ⌘I · ⌘⇧X | * і пробіл — пункт · ⌘B · ⌘I · ⌘⇧X | * and space — bullet · ⌘B · ⌘I · ⌘⇧X | * e spazio — elenco · ⌘B · ⌘I · ⌘⇧X | * y espacio — viñeta · ⌘B · ⌘I · ⌘⇧X | * e espaço — tópico · ⌘B · ⌘I · ⌘⇧X | * und Leertaste — Punkt · ⌘B · ⌘I · ⌘⇧X | * et espace — puce · ⌘B · ⌘I · ⌘⇧X
    Срок | Термін | Due | Scadenza | Con fecha | Com prazo | Fällig | Échéance
    Дата | Дата | Date | Data | Fecha | Data | Datum | Date
    Записано — щёлкните по слову, если это человек: | Записано — клацніть слово, якщо це людина: | As written — click a word if it is a person: | Testo originale — clicca una parola se è una persona: | Texto original — haz clic en una palabra si es una persona: | Texto original — clique numa palavra se for uma pessoa: | Originaltext — Wort anklicken, wenn es eine Person ist: | Texte d’origine — cliquez sur un mot si c’est une personne :
    Сохранить | Зберегти | Save | Salva | Guardar | Guardar | Sichern | Enregistrer
    Отмена | Скасувати | Cancel | Annulla | Cancelar | Cancelar | Abbrechen | Annuler
    Имя | Ім’я | Name | Nome | Nombre | Nome | Name | Nom
    Псевдонимы | Псевдоніми | Aliases | Alias | Alias | Alcunhas | Aliasse | Alias
    Паша, папа | Паша, тато | Mike, dad | Beppe, papà | Pepe, papá | Zé, pai | Mike, Papa | Mimi, papa
    Псевдонимы через запятую: по ним человек тоже находится во фразе. | Псевдоніми через кому: за ними людину теж знайдено у фразі. | Separate aliases with commas. They also identify the person in a phrase. | Alias separati da virgole: anche con questi la persona viene riconosciuta nella frase. | Alias separados por comas: también sirven para reconocer a la persona en la frase. | Alcunhas separadas por vírgulas: também identificam a pessoa na frase. | Aliasse mit Komma trennen: Auch daran wird die Person im Satz erkannt. | Alias séparés par des virgules : ils servent aussi à reconnaître la personne dans la phrase.
    Новый человек: {0} | Нова людина: {0} | New person: {0} | Nuova persona: {0} | Persona nueva: {0} | Pessoa nova: {0} | Neue Person: {0} | Nouvelle personne : {0}
    Перенести к… | Перенести до… | Move to… | Sposta a… | Mover a… | Mover para… | Verschieben zu… | Déplacer vers…
    Объединить: {0} → | Об’єднати: {0} → | Merge: {0} → | Unisci: {0} → | Combinar: {0} → | Juntar: {0} → | Zusammenführen: {0} → | Fusionner : {0} →
    Заметки перейдут к выбранному человеку, прежнее имя станет его псевдонимом. ⌘Z отменит. | Нотатки перейдуть до вибраної людини, попереднє ім’я стане її псевдонімом. ⌘Z скасує. | The notes move to the chosen person and the old name becomes an alias. ⌘Z undoes it. | Le note passano alla persona scelta e il vecchio nome diventa un alias. ⌘Z annulla. | Las notas pasan a la persona elegida y el nombre anterior queda como alias. ⌘Z lo deshace. | As notas passam para a pessoa escolhida e o nome antigo fica como alcunha. ⌘Z anula. | Die Notizen gehen an die gewählte Person, der alte Name wird zum Alias. ⌘Z macht es rückgängig. | Les notes passent à la personne choisie et l’ancien nom devient un alias. ⌘Z annule.
    Помнит, кому и что напомнить. | Пам’ятає, кому і що нагадати. | Remembers who needs to hear what. | Ricorda cosa dire e a chi. | Recuerda qué decir y a quién. | Lembra o que dizer e a quem. | Merkt sich, wem was zu sagen ist. | Se souvient de quoi dire, et à qui.
    Нажмите правый ⌘ дважды | Натисніть правий ⌘ двічі | Press the right ⌘ twice | Premi due volte il ⌘ destro | Pulsa dos veces el ⌘ derecho | Prima duas vezes o ⌘ direito | Zweimal die rechte ⌘ drücken | Appuyez deux fois sur la ⌘ droite
    Откроется окошко поверх любых программ. То же делает {0}. | Відкриється віконце поверх будь-яких програм. Те саме робить {0}. | A small panel opens on top of any app. {0} does the same. | Si apre un piccolo pannello sopra qualsiasi app. Anche {0} fa lo stesso. | Se abre un pequeño panel sobre cualquier app. {0} hace lo mismo. | Abre-se um pequeno painel por cima de qualquer app. {0} faz o mesmo. | Ein kleines Fenster öffnet sich über jeder App. {0} tut dasselbe. | Un petit panneau s’ouvre par-dessus toutes les apps. {0} fait de même.
    Напишите или надиктуйте: «Позвонить Маше завтра» | Напишіть або надиктуйте: «Зателефонувати Оксані завтра» | Type or dictate: “Call Emma tomorrow” | Scrivi o detta: «Chiamare Giulia domani» | Escribe o dicta: «Llamar a María mañana» | Escreva ou dite: «Ligar ao João amanhã» | Tippen oder diktieren: „Anna morgen anrufen“ | Écrivez ou dictez : « Appeler Sophie demain »
    Memka поймёт, о ком речь и когда. Enter — записать. | Memka зрозуміє, про кого йдеться і коли. Enter — записати. | Memka works out who it is about and when. Enter saves it. | Memka capisce di chi si tratta e quando. Invio salva. | Memka entiende de quién se trata y cuándo. Intro lo guarda. | A Memka percebe de quem se trata e quando. Enter guarda. | Memka erkennt, um wen es geht und wann. Enter sichert. | Memka comprend de qui il s’agit et quand. Entrée enregistre.
    Потяните пальцами вниз или нажмите ↓ | Потягніть пальцями вниз або натисніть ↓ | Swipe down or press ↓ | Scorri verso il basso o premi ↓ | Desliza hacia abajo o pulsa ↓ | Deslize para baixo ou prima ↓ | Nach unten wischen oder ↓ drücken | Balayez vers le bas ou appuyez sur ↓
    Откроются все люди, их заметки и дела на сегодня. | Відкриються всі люди, їхні нотатки та справи на сьогодні. | All your people, their notes and today’s list appear. | Compaiono tutte le persone, le loro note e le cose di oggi. | Aparecen todas las personas, sus notas y lo de hoy. | Aparecem todas as pessoas, as suas notas e o que há para hoje. | Alle Personen, ihre Notizen und die Liste für heute erscheinen. | Toutes les personnes, leurs notes et la liste du jour apparaissent.
    Двойной ⌘ работает | Подвійний ⌘ працює | Double ⌘ is on | Il doppio ⌘ è attivo | El doble ⌘ está activo | O duplo ⌘ está ativo | Doppel-⌘ ist aktiv | Le double ⌘ est actif
    Чтобы замечать двойной ⌘, нужен «Мониторинг ввода». Что вы печатаете, Memka не читает и не хранит. | Щоб помічати подвійний ⌘, потрібен «Моніторинг введення». Що ви друкуєте, Memka не читає і не зберігає. | To notice the double ⌘, Memka needs Input Monitoring. It does not read or store what you type. | Per accorgersi del doppio ⌘ serve Monitoraggio input. Memka non legge né conserva ciò che scrivi. | Para detectar el doble ⌘ hace falta Monitorización de entrada. Memka no lee ni guarda lo que escribes. | Para detetar o duplo ⌘ é preciso a Monitorização de entrada. A Memka não lê nem guarda o que escreve. | Für das doppelte ⌘ braucht Memka die Eingabeüberwachung. Was Sie tippen, wird weder gelesen noch gespeichert. | Pour détecter le double ⌘, Memka a besoin de la surveillance des entrées. Ce que vous tapez n’est ni lu ni conservé.
    Разрешить… | Дозволити… | Allow… | Consenti… | Permitir… | Permitir… | Erlauben… | Autoriser…
    Попробовать | Спробувати | Try it | Prova | Probar ahora | Experimentar | Ausprobieren | Essayer
    Проверить обновления… | Перевірити оновлення… | Check for Updates… | Verifica aggiornamenti… | Buscar actualizaciones… | Procurar atualizações… | Nach Updates suchen… | Rechercher les mises à jour…
    Отметить звёздочкой | Позначити зірочкою | Add Star | Aggiungi stella | Añadir estrella | Adicionar estrela | Mit Stern markieren | Ajouter une étoile
    Снять звёздочку | Зняти зірочку | Remove Star | Rimuovi stella | Quitar estrella | Remover estrela | Stern entfernen | Retirer l’étoile
    Со звёздочкой — всегда сверху | Із зірочкою — завжди вгорі | Starred, always on top | Con stella, sempre in alto | Con estrella, siempre arriba | Com estrela, sempre no topo | Mit Stern, immer oben | Avec étoile, toujours en haut
    Имя, псевдонимы и звёздочка | Ім’я, псевдоніми та зірочка | Name, aliases and star | Nome, alias e stella | Nombre, alias y estrella | Nome, alcunhas e estrela | Name, Spitznamen und Stern | Nom, alias et étoile
    Порядок таких имён меняется перетаскиванием | Порядок таких імен змінюється перетягуванням | Drag starred names to reorder them | Trascina i nomi con stella per riordinarli | Arrastra los nombres con estrella para ordenarlos | Arraste os nomes com estrela para os ordenar | Namen mit Stern per Ziehen sortieren | Faites glisser les noms avec étoile pour les ranger
    Очистить корзину | Очистити кошик | Empty Trash | Svuota il cestino | Vaciar la papelera | Esvaziar o lixo | Papierkorb leeren | Vider la corbeille
    Удалить насовсем · ⌘Z — вернуть | Видалити назавжди · ⌘Z — повернути | Delete for good · ⌘Z to undo | Elimina definitivamente · ⌘Z per annullare | Eliminar definitivamente · ⌘Z para deshacer | Eliminar definitivamente · ⌘Z para anular | Endgültig löschen · ⌘Z widerruft | Supprimer définitivement · ⌘Z pour annuler
    Перенос на другой Mac | Перенесення на інший Mac | Moving to another Mac | Trasferimento su un altro Mac | Pasar a otro Mac | Passar para outro Mac | Umzug auf einen anderen Mac | Transfert vers un autre Mac
    Выгрузить в файл… | Вивантажити у файл… | Export to File… | Esporta su file… | Exportar a archivo… | Exportar para ficheiro… | In Datei exportieren… | Exporter dans un fichier…
    Загрузить из файла… | Завантажити з файлу… | Import from File… | Importa da file… | Importar desde archivo… | Importar de ficheiro… | Aus Datei importieren… | Importer depuis un fichier…
    Выгрузить в файл | Вивантажити у файл | Export to File | Esporta su file | Exportar a archivo | Exportar para ficheiro | In Datei exportieren | Exporter dans un fichier
    Загрузить из файла | Завантажити з файлу | Import from File | Importa da file | Importar desde archivo | Importar de ficheiro | Aus Datei importieren | Importer depuis un fichier
    Всё в одном файле: откройте его на другом Mac. | Усе в одному файлі: відкрийте його на іншому Mac. | Everything in one file: open it on the other Mac. | Tutto in un solo file: aprilo sull’altro Mac. | Todo en un archivo: ábrelo en el otro Mac. | Tudo num ficheiro: abra-o no outro Mac. | Alles in einer Datei: Öffnen Sie sie auf dem anderen Mac. | Tout dans un seul fichier : ouvrez-le sur l’autre Mac.
    Переезжаете с другого Mac? | Переїжджаєте з іншого Mac? | Moving from another Mac? | Arrivi da un altro Mac? | ¿Vienes de otro Mac? | Vem de outro Mac? | Kommen Sie von einem anderen Mac? | Vous venez d’un autre Mac ?
    Данные не загрузились — выгружать нечего. | Дані не завантажилися — вивантажувати нічого. | Your data didn’t load, so there is nothing to export. | I dati non sono stati caricati: non c’è niente da esportare. | Los datos no se cargaron: no hay nada que exportar. | Os dados não foram carregados: não há nada para exportar. | Die Daten wurden nicht geladen, es gibt nichts zu exportieren. | Les données n’ont pas été chargées : rien à exporter.
    В файле все заметки открытым текстом. Ключ Claude не выгружается. | У файлі всі нотатки відкритим текстом. Ключ Claude не вивантажується. | The file contains all your notes as plain text. Your Claude key is not included. | Il file contiene tutte le note in chiaro. La chiave Claude non viene esportata. | El archivo contiene todas las notas en texto sin cifrar. La clave de Claude no se exporta. | O ficheiro contém todas as notas em texto simples. A chave do Claude não é exportada. | Die Datei enthält alle Notizen im Klartext. Der Claude-Schlüssel wird nicht exportiert. | Le fichier contient toutes les notes en clair. La clé Claude n’est pas exportée.
    Не удалось сохранить файл: {0} | Не вдалося зберегти файл: {0} | Couldn’t save the file: {0} | Impossibile salvare il file: {0} | No se pudo guardar el archivo: {0} | Não foi possível guardar o ficheiro: {0} | Datei konnte nicht gesichert werden: {0} | Impossible d’enregistrer le fichier : {0}
    Файл выгружен более новой версией Memka. Обновите Memka и откройте его снова. | Файл вивантажено новішою версією Memka. Оновіть Memka і відкрийте його знову. | This file was exported by a newer version of Memka. Update Memka and open it again. | Il file è stato esportato da una versione più recente di Memka. Aggiorna Memka e riaprilo. | El archivo se exportó con una versión más reciente de Memka. Actualiza Memka y vuelve a abrirlo. | O ficheiro foi exportado por uma versão mais recente do Memka. Atualize o Memka e abra-o novamente. | Die Datei wurde von einer neueren Memka-Version exportiert. Aktualisieren Sie Memka und öffnen Sie sie erneut. | Ce fichier a été exporté par une version plus récente de Memka. Mettez Memka à jour et rouvrez-le.
    Это не выгрузка Memka, или файл повреждён. | Це не вивантаження Memka, або файл пошкоджено. | This is not a Memka export, or the file is damaged. | Questo non è un file esportato da Memka, oppure è danneggiato. | No es una exportación de Memka, o el archivo está dañado. | Não é uma exportação do Memka, ou o ficheiro está danificado. | Das ist kein Memka-Export, oder die Datei ist beschädigt. | Ce n’est pas un export Memka, ou le fichier est endommagé.
    Не удалось прочитать файл: {0} | Не вдалося прочитати файл: {0} | Couldn’t read the file: {0} | Impossibile leggere il file: {0} | No se pudo leer el archivo: {0} | Não foi possível ler o ficheiro: {0} | Datei konnte nicht gelesen werden: {0} | Impossible de lire le fichier : {0}
    Данные на этом Mac не загрузились, поэтому загрузка отменена. Файл данных не тронут. | Дані на цьому Mac не завантажилися, тому завантаження скасовано. Файл даних не змінено. | Your data on this Mac didn’t load, so the import was cancelled. The data file was not touched. | I dati su questo Mac non sono stati caricati, quindi l’importazione è stata annullata. Il file dei dati non è stato toccato. | Los datos de este Mac no se cargaron, así que la importación se canceló. El archivo de datos no se ha tocado. | Os dados neste Mac não foram carregados, por isso a importação foi cancelada. O ficheiro de dados não foi alterado. | Die Daten auf diesem Mac wurden nicht geladen, deshalb wurde der Import abgebrochen. Die Datendatei bleibt unverändert. | Les données de ce Mac n’ont pas été chargées, l’import a donc été annulé. Le fichier de données n’a pas été modifié.
    Загрузить данные из файла? | Завантажити дані з файлу? | Import data from this file? | Importare i dati da questo file? | ¿Importar los datos de este archivo? | Importar os dados deste ficheiro? | Daten aus dieser Datei importieren? | Importer les données de ce fichier ?
    Загрузить | Завантажити | Import | Importa | Importar | Importar | Importieren | Importer
    И настройки: язык, сочетание клавиш, вид окошка | І налаштування: мова, сполучення клавіш, вигляд віконця | Settings too: language, shortcut, window look | Anche le impostazioni: lingua, scorciatoia, aspetto della finestra | También los ajustes: idioma, atajo, aspecto de la ventana | Também as definições: idioma, atalho, aspeto da janela | Auch die Einstellungen: Sprache, Kurzbefehl, Fensteroptik | Les réglages aussi : langue, raccourci, apparence de la fenêtre
    Загрузить не получилось: {0} | Завантажити не вдалося: {0} | The import didn’t work: {0} | Importazione non riuscita: {0} | No se pudo importar: {0} | Não foi possível importar: {0} | Import fehlgeschlagen: {0} | Échec de l’import : {0}
    В файле: заметок — {0}, людей — {1}. Выгружено {2}. | У файлі: нотаток — {0}, людей — {1}. Вивантажено {2}. | Notes in the file: {0}. People: {1}. Exported {2}. | Note nel file: {0}. Persone: {1}. Esportato: {2}. | Notas en el archivo: {0}. Personas: {1}. Exportado: {2}. | Notas no ficheiro: {0}. Pessoas: {1}. Exportado: {2}. | Notizen in der Datei: {0}. Personen: {1}. Exportiert: {2}. | Notes dans le fichier : {0}. Personnes : {1}. Exporté : {2}.
    Заметки на этом Mac (их {0}) будут заменены. Их копия останется в папке данных, в «backups». | Нотатки на цьому Mac (їх {0}) буде замінено. Їхня копія залишиться в папці даних, у «backups». | Notes on this Mac ({0}) will be replaced. A copy stays in the data folder, under “backups”. | Le note su questo Mac ({0}) verranno sostituite. Una copia resta nella cartella dei dati, in “backups”. | Las notas de este Mac ({0}) se reemplazarán. Queda una copia en la carpeta de datos, en «backups». | As notas neste Mac ({0}) serão substituídas. Fica uma cópia na pasta de dados, em «backups». | Die Notizen auf diesem Mac ({0}) werden ersetzt. Eine Kopie bleibt im Datenordner unter „backups“. | Les notes de ce Mac ({0}) seront remplacées. Une copie reste dans le dossier des données, sous « backups ».
    Обновить до {0}… | Оновити до {0}… | Update to {0}… | Aggiorna a {0}… | Actualizar a {0}… | Atualizar para {0}… | Auf {0} aktualisieren… | Passer à la version {0}…
    Проверять обновления раз в день | Перевіряти оновлення раз на день | Check for updates once a day | Cerca aggiornamenti una volta al giorno | Buscar actualizaciones una vez al día | Procurar atualizações uma vez por dia | Einmal täglich nach Updates suchen | Rechercher les mises à jour une fois par jour
    Настройки | Налаштування | Settings | Impostazioni | Ajustes | Definições | Einstellungen | Réglages
    Настройки… | Налаштування… | Settings… | Impostazioni… | Ajustes… | Definições… | Einstellungen… | Réglages…
    Язык интерфейса | Мова інтерфейсу | Interface language | Lingua dell’interfaccia | Idioma de la interfaz | Idioma da interface | Sprache der Oberfläche | Langue de l’interface
    Язык фраз | Мова фраз | Phrase language | Lingua delle frasi | Idioma de las frases | Idioma das frases | Sprache der Sätze | Langue des phrases
    Определять автоматически | Визначати автоматично | Detect automatically | Rileva automaticamente | Detectar automáticamente | Detetar automaticamente | Automatisch erkennen | Détecter automatiquement
    Запускать при входе в систему | Запускати під час входу в систему | Launch at login | Apri al login | Abrir al iniciar sesión | Abrir ao iniciar sessão | Bei der Anmeldung starten | Ouvrir à la connexion
    macOS ждёт подтверждения | macOS очікує підтвердження | macOS needs your approval | macOS attende conferma | macOS espera confirmación | O macOS aguarda confirmação | macOS wartet auf Bestätigung | macOS attend une confirmation
    Открыть настройки входа… | Відкрити параметри входу… | Open Login Items… | Apri Elementi login… | Abrir ítems de inicio… | Abrir itens de início… | Anmeldeobjekte öffnen… | Ouvrir les éléments de connexion…
    Не получилось: {0} | Не вдалося: {0} | That didn’t work: {0} | Non riuscito: {0} | No se pudo: {0} | Não foi possível: {0} | Hat nicht geklappt: {0} | Échec : {0}
    Открыть окошко | Відкрити віконце | Open the panel | Apri il pannello | Abrir el panel | Abrir o painel | Fenster öffnen | Ouvrir le panneau
    Правый ⌘ дважды | Правий ⌘ двічі | Right ⌘ twice | ⌘ destro due volte | ⌘ derecho dos veces | ⌘ direito duas vezes | Rechte ⌘ zweimal | ⌘ droite deux fois
    работает | працює | working | attivo | activo | ativo | aktiv | actif
    Разрешить «Мониторинг ввода»… | Дозволити «Моніторинг введення»… | Allow Input Monitoring… | Consenti Monitoraggio input… | Permitir Monitorización de entrada… | Permitir Monitorização de entrada… | Eingabeüberwachung erlauben… | Autoriser la surveillance des entrées…
    Или сочетание | Або сполучення | Or shortcut | Oppure scorciatoia | O atajo | Ou atalho | Oder Kurzbefehl | Ou raccourci
    нажмите клавиши… | натисніть клавіші… | press keys… | premi i tasti… | pulsa las teclas… | prima as teclas… | Tasten drücken… | appuyez sur les touches…
    Изменить | Змінити | Change | Modifica | Cambiar | Alterar | Ändern | Modifier
    Добавьте ⌃ или ⌥ — иначе сочетание помешает другим программам. | Додайте ⌃ або ⌥ — інакше сполучення заважатиме іншим програмам. | Add ⌃ or ⌥, otherwise the shortcut would interfere with other apps. | Aggiungi ⌃ o ⌥, altrimenti la scorciatoia disturberebbe altre app. | Añade ⌃ o ⌥; si no, el atajo interferiría con otras apps. | Adicione ⌃ ou ⌥; caso contrário, o atalho interfere com outras apps. | ⌃ oder ⌥ hinzufügen, sonst stört der Kurzbefehl andere Programme. | Ajoutez ⌃ ou ⌥, sinon le raccourci gênerait d’autres apps.
    {0} занято другой программой, осталось {1}. | {0} зайнято іншою програмою, залишилося {1}. | {0} is used by another app, keeping {1}. | {0} è usata da un’altra app, resta {1}. | {0} lo usa otra app, se mantiene {1}. | {0} é usado por outra app, mantém-se {1}. | {0} ist von einem anderen Programm belegt, es bleibt {1}. | {0} est utilisé par une autre app, {1} est conservé.
    клавиша {0} | клавіша {0} | key {0} | tasto {0} | tecla {0} | tecla {0} | Taste {0} | touche {0}
    Пробел | Пробіл | Space | Spazio | Espacio | Espaço | Leertaste | Espace
    Вид окошка | Вигляд віконця | Panel look | Aspetto del pannello | Aspecto del panel | Aspeto do painel | Aussehen | Apparence du panneau
    Прозрачное стекло | Прозоре скло | Clear glass | Vetro trasparente | Cristal transparente | Vidro transparente | Klares Glas | Verre transparent
    Белизна | Білизна | Whiteness | Bianco | Blancura | Brancura | Weißanteil | Blancheur
    Посмотреть | Подивитися | Preview | Anteprima | Vista previa | Pré-visualizar | Ansehen | Aperçu
    Claude Haiku — необязательно | Claude Haiku — необов’язково | Claude Haiku (optional) | Claude Haiku (facoltativo) | Claude Haiku (opcional) | Claude Haiku (opcional) | Claude Haiku (optional) | Claude Haiku (facultatif)
    Уточнять новые заметки | Уточнювати нові нотатки | Refine new notes | Perfeziona le nuove note | Afinar las notas nuevas | Aperfeiçoar as notas novas | Neue Notizen verfeinern | Affiner les nouvelles notes
    Ключ сохранён | Ключ збережено | Key saved | Chiave salvata | Clave guardada | Chave guardada | Schlüssel gespeichert | Clé enregistrée
    Проверить | Перевірити | Test | Verifica | Probar | Testar | Prüfen | Tester
    Удалить ключ | Видалити ключ | Remove key | Rimuovi chiave | Eliminar clave | Remover chave | Schlüssel löschen | Supprimer la clé
    Ключ API | Ключ API | API key | Chiave API | Clave API | Chave API | API-Schlüssel | Clé API
    Получить ключ в Claude Console | Отримати ключ у Claude Console | Get a key in Claude Console | Ottieni una chiave in Claude Console | Obtener una clave en Claude Console | Obter uma chave na Claude Console | Schlüssel in der Claude Console holen | Obtenir une clé dans Claude Console
    Связка ключей не приняла ключ. | В’язка ключів не прийняла ключ. | The keychain did not accept the key. | Il portachiavi non ha accettato la chiave. | El llavero no aceptó la clave. | O porta-chaves não aceitou a chave. | Der Schlüsselbund hat den Schlüssel nicht angenommen. | Le trousseau n’a pas accepté la clé.
    Лучше понимает свободную речь. Текст новой заметки и имена людей отправляются в Anthropic, запросы оплачиваются по вашему ключу. Без интернета работают обычные правила. | Краще розуміє вільне мовлення. Текст нової нотатки та імена людей надсилаються в Anthropic, запити оплачуються за вашим ключем. Без інтернету працюють звичайні правила. | Understands free speech better. The text of each new note and your people’s names are sent to Anthropic, and requests are billed to your key. Offline, the built-in rules work as usual. | Capisce meglio il parlato libero. Il testo di ogni nuova nota e i nomi delle persone vengono inviati ad Anthropic; le richieste sono addebitate sulla tua chiave. Senza internet funzionano le regole integrate. | Entiende mejor el habla libre. El texto de cada nota nueva y los nombres de las personas se envían a Anthropic; las solicitudes se cobran a tu clave. Sin internet funcionan las reglas integradas. | Entende melhor a fala livre. O texto de cada nota nova e os nomes das pessoas são enviados à Anthropic; os pedidos são cobrados na sua chave. Sem internet funcionam as regras integradas. | Versteht freie Sprache besser. Der Text jeder neuen Notiz und die Namen der Personen gehen an Anthropic; die Anfragen werden über Ihren Schlüssel abgerechnet. Ohne Internet gelten die eingebauten Regeln. | Comprend mieux la parole libre. Le texte de chaque nouvelle note et les noms des personnes sont envoyés à Anthropic ; les requêtes sont facturées sur votre clé. Sans internet, les règles intégrées prennent le relais.
    нет связи | немає зв’язку | no connection | nessuna connessione | sin conexión | sem ligação | keine Verbindung | pas de connexion
    ключ не подходит | ключ не підходить | key not accepted | chiave non valida | clave no válida | chave não aceite | Schlüssel ungültig | clé refusée
    на счёте нет денег | на рахунку немає коштів | no credit left | credito esaurito | sin saldo | sem saldo | kein Guthaben | crédit épuisé
    слишком много запросов | забагато запитів | too many requests | troppe richieste | demasiadas solicitudes | demasiados pedidos | zu viele Anfragen | trop de requêtes
    сбой на стороне Claude | збій на боці Claude | Claude had a problem | problema lato Claude | fallo en Claude | falha no Claude | Störung bei Claude | problème côté Claude
    Разбор фраз за 14 дней | Розбір фраз за 14 днів | Phrase recognition, last 14 days | Riconoscimento, ultimi 14 giorni | Reconocimiento, últimos 14 días | Reconhecimento, últimos 14 dias | Erkennung, letzte 14 Tage | Reconnaissance, 14 derniers jours
    Человек угадан | Людину вгадано | Person guessed right | Persona indovinata | Persona acertada | Pessoa certa | Person richtig erkannt | Personne trouvée
    {0} из {1} · {2} % | {0} з {1} · {2} % | {0} of {1} · {2}% | {0} su {1} · {2}% | {0} de {1} · {2} % | {0} de {1} · {2}% | {0} von {1} · {2} % | {0} sur {1} · {2} %
    решил: {0} → оказалось: {1} | вирішив: {0} → виявилося: {1} | guessed: {0} → actually: {1} | previsto: {0} → in realtà: {1} | supuso: {0} → en realidad: {1} | previu: {0} → afinal: {1} | vermutet: {0} → tatsächlich: {1} | supposé : {0} → en fait : {1}
    Пока нет данных: считаются новые заметки, кроме тех, где человек указан через @. | Поки немає даних: рахуються нові нотатки, крім тих, де людину вказано через @. | No data yet. New notes count, except those where you picked the person with @. | Ancora nessun dato: contano le note nuove, tranne quelle con la persona indicata con @. | Aún no hay datos: cuentan las notas nuevas, salvo las que indican la persona con @. | Ainda sem dados: contam as notas novas, exceto as que indicam a pessoa com @. | Noch keine Daten: Es zählen neue Notizen, außer wenn die Person mit @ angegeben ist. | Pas encore de données : seules comptent les nouvelles notes, sauf si la personne est indiquée avec @.
    Данные | Дані | Data | Dati | Datos | Dados | Daten | Données
    Показать в Finder | Показати у Finder | Show in Finder | Mostra nel Finder | Mostrar en el Finder | Mostrar no Finder | Im Finder zeigen | Afficher dans le Finder
    Открыть журнал | Відкрити журнал | Open log | Apri registro | Abrir registro | Abrir registo | Protokoll öffnen | Ouvrir le journal
    Версия {0} | Версія {0} | Version {0} | Versione {0} | Versión {0} | Versão {0} | Version {0} | Version {0}
    Изменение не сохранено: {0} | Зміну не збережено: {0} | The change was not saved: {0} | Modifica non salvata: {0} | El cambio no se guardó: {0} | A alteração não foi guardada: {0} | Änderung nicht gesichert: {0} | Modification non enregistrée : {0}
    Не удалось прочитать данные: {0} | Не вдалося прочитати дані: {0} | Couldn’t read the data: {0} | Impossibile leggere i dati: {0} | No se pudieron leer los datos: {0} | Não foi possível ler os dados: {0} | Daten konnten nicht gelesen werden: {0} | Impossible de lire les données : {0}
    Заметки не сохраняются, файл не тронут. Папка: {0} | Нотатки не зберігаються, файл не змінено. Папка: {0} | Notes are not being saved; the file is untouched. Folder: {0} | Le note non vengono salvate, il file è intatto. Cartella: {0} | Las notas no se guardan; el archivo está intacto. Carpeta: {0} | As notas não são guardadas; o ficheiro está intacto. Pasta: {0} | Notizen werden nicht gesichert, die Datei ist unverändert. Ordner: {0} | Les notes ne sont pas enregistrées, le fichier est intact. Dossier : {0}
    Данные не загрузились — заметка не сохранена и осталась в окошке. | Дані не завантажилися — нотатку не збережено, вона залишилася у віконці. | The data didn’t load, so the note was not saved. It is still in the panel. | Dati non caricati: la nota non è stata salvata ed è ancora nel pannello. | Los datos no se cargaron: la nota no se guardó y sigue en el panel. | Os dados não carregaram: a nota não foi guardada e continua no painel. | Daten nicht geladen: Die Notiz wurde nicht gesichert und steht noch im Fenster. | Données non chargées : la note n’est pas enregistrée et reste dans le panneau.
    Заметка не сохранена: {0} | Нотатку не збережено: {0} | The note was not saved: {0} | Nota non salvata: {0} | La nota no se guardó: {0} | A nota não foi guardada: {0} | Notiz nicht gesichert: {0} | Note non enregistrée : {0}
    Текст остался в окошке — откройте его снова. | Текст залишився у віконці — відкрийте його знову. | The text is still in the panel. Open it again. | Il testo è ancora nel pannello: riaprilo. | El texto sigue en el panel: vuelve a abrirlo. | O texto continua no painel: abra-o de novo. | Der Text steht noch im Fenster: einfach wieder öffnen. | Le texte est resté dans le panneau : rouvrez-le.
    Файл данных повреждён. Данные восстановлены из резервной копии {0}; повреждённый файл сохранён как {1}. | Файл даних пошкоджено. Дані відновлено з резервної копії {0}; пошкоджений файл збережено як {1}. | The data file was damaged. Data was restored from the backup {0}; the damaged file is kept as {1}. | File dei dati danneggiato. Dati ripristinati dalla copia {0}; il file danneggiato è conservato come {1}. | El archivo de datos estaba dañado. Se restauró la copia {0}; el archivo dañado se guardó como {1}. | O ficheiro de dados estava danificado. Dados restaurados da cópia {0}; o ficheiro danificado ficou como {1}. | Die Datendatei war beschädigt. Daten aus der Sicherung {0} wiederhergestellt; die beschädigte Datei bleibt als {1} erhalten. | Le fichier de données était endommagé. Données restaurées depuis {0} ; le fichier endommagé est conservé sous {1}.
    Файл данных повреждён, резервных копий нет. Начинаем с пустого списка; повреждённый файл сохранён как {0}. | Файл даних пошкоджено, резервних копій немає. Починаємо з порожнього списку; пошкоджений файл збережено як {0}. | The data file is damaged and there are no backups. Starting with an empty list; the damaged file is kept as {0}. | File dei dati danneggiato e nessuna copia di riserva. Si riparte da un elenco vuoto; il file danneggiato è conservato come {0}. | El archivo de datos está dañado y no hay copias. Se empieza con una lista vacía; el archivo dañado se guardó como {0}. | O ficheiro de dados está danificado e não há cópias. Começa-se com uma lista vazia; o ficheiro danificado ficou como {0}. | Die Datendatei ist beschädigt, Sicherungen gibt es nicht. Es beginnt eine leere Liste; die beschädigte Datei bleibt als {0} erhalten. | Fichier de données endommagé, aucune sauvegarde. On repart d’une liste vide ; le fichier endommagé est conservé sous {0}.
    Данные записаны более новой версией приложения (схема {0}). Эта версия только показывает их — обновите приложение. | Дані записано новішою версією застосунку (схема {0}). Ця версія лише показує їх — оновіть застосунок. | The data was written by a newer version of the app (schema {0}). This version can only show it. Please update. | Dati scritti da una versione più recente (schema {0}). Questa versione può solo mostrarli: aggiorna l’app. | Los datos son de una versión más reciente (esquema {0}). Esta versión solo los muestra: actualiza la app. | Os dados são de uma versão mais recente (esquema {0}). Esta versão só os mostra: atualize a app. | Die Daten stammen von einer neueren Version (Schema {0}). Diese Version zeigt sie nur an: Bitte aktualisieren. | Données écrites par une version plus récente (schéma {0}). Cette version ne fait que les afficher : mettez l’app à jour.
    Memka — клик: окошко со списком, правый клик: меню | Memka — клік: віконце зі списком, правий клік: меню | Memka — click: panel with your list, right-click: menu | Memka — clic: pannello con l’elenco, clic destro: menu | Memka — clic: panel con la lista, clic derecho: menú | Memka — clique: painel com a lista, clique direito: menu | Memka — Klick: Fenster mit Liste, Rechtsklick: Menü | Memka — clic : fenêtre avec la liste, clic droit : menu
    Открыть список | Відкрити список | Open list | Apri elenco | Abrir lista | Abrir lista | Liste öffnen | Ouvrir la liste
    Записать заметку | Записати нотатку | Add a note | Scrivi una nota | Escribir una nota | Escrever uma nota | Notiz schreiben | Écrire une note
    правый ⌘ дважды · {0} | правий ⌘ двічі · {0} | right ⌘ twice · {0} | ⌘ destro due volte · {0} | ⌘ derecho dos veces · {0} | ⌘ direito duas vezes · {0} | rechte ⌘ zweimal · {0} | ⌘ droite deux fois · {0}
    ⚠︎ Двойной ⌘ выключен: разрешите «Мониторинг ввода»… | ⚠︎ Подвійний ⌘ вимкнено: дозвольте «Моніторинг введення»… | ⚠︎ Double ⌘ is off: allow Input Monitoring… | ⚠︎ Doppio ⌘ disattivato: consenti Monitoraggio input… | ⚠︎ Doble ⌘ desactivado: permite Monitorización de entrada… | ⚠︎ Duplo ⌘ desligado: permita Monitorização de entrada… | ⚠︎ Doppel-⌘ ist aus: Eingabeüberwachung erlauben… | ⚠︎ Double ⌘ désactivé : autorisez la surveillance des entrées…
    ⚠︎ Данные не загрузились | ⚠︎ Дані не завантажилися | ⚠︎ Data didn’t load | ⚠︎ Dati non caricati | ⚠︎ No se cargaron los datos | ⚠︎ Os dados não carregaram | ⚠︎ Daten nicht geladen | ⚠︎ Données non chargées
    Выход | Вийти | Quit | Esci | Salir | Sair | Beenden | Quitter
    Закрыть окно | Закрити вікно | Close Window | Chiudi finestra | Cerrar ventana | Fechar janela | Fenster schließen | Fermer la fenêtre
    Правка | Редагування | Edit | Modifica | Edición | Editar | Bearbeiten | Édition
    Отменить | Скасувати дію | Undo | Annulla | Deshacer | Anular | Rückgängig | Annuler
    Повторить | Повторити | Redo | Ripeti | Rehacer | Refazer | Wiederholen | Rétablir
    Вырезать | Вирізати | Cut | Taglia | Cortar | Cortar | Ausschneiden | Couper
    Копировать | Копіювати | Copy | Copia | Copiar | Copiar | Kopieren | Copier
    Вставить | Вставити | Paste | Incolla | Pegar | Colar | Einsetzen | Coller
    Выбрать всё | Вибрати все | Select All | Seleziona tutto | Seleccionar todo | Selecionar tudo | Alles auswählen | Tout sélectionner
    """
}
