import Foundation

/// Prochaine soirée, écrite par l'app et lue par le widget (App Group partagé).
struct NextGame: Codable, Equatable {
    var id: String
    var title: String
    var kind: String
    var group: String
    var location: String
    /// Début, en millisecondes depuis 1970.
    var start: Double
    /// Nombre de joueurs qui viennent.
    var yes: Int
    /// Réponse du joueur : "yes", "maybe", "no" ou vide.
    var rsvp: String
    /// Thème noir et or des membres Kicker+.
    var plus: Bool

    var startDate: Date { Date(timeIntervalSince1970: start / 1000) }
    /// Une soirée reste affichée 4 h après son début.
    var endDate: Date { startDate.addingTimeInterval(4 * 3600) }
}

enum NextGameStore {
    static let appGroup = "group.com.kickergame.app"
    static let widgetKind = "KickerNextGame"
    private static let key = "nextGame"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static func load() -> NextGame? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(NextGame.self, from: data)
    }

    static func save(_ game: NextGame?) {
        guard let game, let data = try? JSONEncoder().encode(game) else {
            defaults?.removeObject(forKey: key)
            return
        }
        defaults?.set(data, forKey: key)
    }
}
