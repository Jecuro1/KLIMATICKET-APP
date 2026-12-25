import Foundation

/// What can go wrong with the account, as the user sees it (docs/CLOUD_SUPABASE.md §1.6). Every answer of the server and every network error
/// becomes one of these; the sentence says what happened and what to do. A sheet that the user closes is no problem and shows nothing.
public enum AccountProblem: Error, Equatable, Hashable, Sendable {
    // The connection
    case offline
    case serviceDown
    case updateRequired
    // The session
    case sessionEnded
    case accountGone
    case accountBlocked
    // The mail code
    case addressInvalid
    case addressTaken
    case codeWrong
    case codeTooSoon(seconds: Int)
    case mailNotSent
    case tooManyTries
    // Ways to sign in
    case methodOff(String)
    case methodFailed(String)
    case alreadyLinked(String)
    case linkedElsewhere(String)
    case lastMethod
    case passkeyExists
    case passkeyUnknown
    case passkeyLimit
    // The data
    case accountFull
    case backupTooLarge
    case backupGone
    case backupUnreadable
    case nothingToBackUp
    /// Something nobody expected; the code goes into the diagnosis, not on the screen.
    case unexpected(code: String)

    /// The button next to the sentence.
    public enum Remedy: Sendable {
        case retry, signIn, update, newCode, none
    }

    public var remedy: Remedy {
        switch self {
        case .offline, .serviceDown, .methodFailed, .unexpected: .retry
        case .sessionEnded, .accountGone: .signIn
        case .updateRequired: .update
        case .codeWrong: .newCode
        default: .none
        }
    }

    /// The next pass of the sync may work without anybody doing anything.
    public var passesByItself: Bool {
        switch self {
        case .offline, .serviceDown, .tooManyTries, .unexpected: true
        default: false
        }
    }

    /// German, du-Form, one or two short sentences.
    public var message: String {
        switch self {
        case .offline: "Du bist gerade offline. Prüf dein WLAN oder Mobilfunk und versuch es noch einmal."
        case .serviceDown: "Die Cloud antwortet gerade nicht. Deine Daten auf diesem iPhone sind sicher. Versuch es später noch einmal."
        case .updateRequired: "Für die Cloud brauchst du die neue Version von KlimaBilanz. Bis dahin bleibt alles auf diesem iPhone gespeichert."
        case .sessionEnded: "Bitte melde dich neu an. Deine Daten auf diesem iPhone sind noch da."
        case .accountGone: "Dieses Konto gibt es nicht mehr. Deine Daten auf diesem iPhone sind noch da."
        case .accountBlocked: "Dieses Konto ist gesperrt. Schreib uns, wenn das ein Irrtum ist."
        case .addressInvalid: "Diese E-Mail-Adresse stimmt nicht. Schau sie dir noch einmal an."
        case .addressTaken: "Diese Adresse gehört schon zu einem anderen Konto. Melde dich mit ihr an, wenn du jenes Konto nutzen willst."
        case .codeWrong: "Der Code stimmt nicht oder ist abgelaufen. Prüf die sechs Ziffern oder lass dir einen neuen schicken."
        case .codeTooSoon(let seconds):
            seconds > 0 ? "Der letzte Code ist gerade erst unterwegs. Schau auch im Spam nach. Einen neuen gibt es in \(seconds) Sekunden."
                        : "Der letzte Code ist gerade erst unterwegs. Schau auch im Spam nach und versuch es gleich noch einmal."
        case .mailNotSent: "Wir konnten dir gerade keine E-Mail schicken. Melde dich anders an oder versuch es später noch einmal."
        case .tooManyTries: "Das waren zu viele Versuche hintereinander. Warte ein paar Minuten und versuch es dann noch einmal."
        case .methodOff(let name): "Die Anmeldung mit \(name) geht gerade nicht. Nimm eine andere Möglichkeit."
        case .methodFailed(let name): "Die Anmeldung mit \(name) hat nicht geklappt. Versuch es noch einmal oder nimm eine andere Möglichkeit."
        case .alreadyLinked(let name): "\(name) ist schon mit deinem Konto verbunden."
        case .linkedElsewhere(let name):
            "Dieses \(name)-Konto ist schon mit einem anderen Konto in KlimaBilanz verbunden. Melde dich damit an, wenn du jenes nutzen willst."
        case .lastMethod: "Das ist deine einzige Anmeldung. Verbinde zuerst eine andere, dann kannst du diese entfernen."
        case .passkeyExists: "Auf diesem iPhone gibt es schon einen Passkey für dein Konto."
        case .passkeyUnknown: "Dieser Passkey gehört zu keinem Konto mehr. Melde dich anders an."
        case .passkeyLimit: "Mehr als zehn Passkeys gehen nicht. Lösch zuerst einen, den du nicht mehr brauchst."
        case .accountFull: "Dein Konto ist voll. Neue Einträge bleiben auf diesem iPhone, bis du Platz machst."
        case .backupTooLarge: "Diese Sicherung ist zu groß für die Cloud. Sichere sie in Dateien."
        case .backupGone: "Diese Sicherung gibt es nicht mehr."
        case .backupUnreadable: "Diese Sicherung lässt sich nicht lesen. Nimm eine ältere."
        case .nothingToBackUp: "Es gibt noch nichts zu sichern. Leg zuerst ein Ticket oder eine Fahrt an."
        case .unexpected: "Das hat nicht geklappt. Versuch es noch einmal."
        }
    }
}

extension AccountProblem: LocalizedError {
    public var errorDescription: String? { message }
}
