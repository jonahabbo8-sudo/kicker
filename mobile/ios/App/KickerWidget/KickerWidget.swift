import SwiftUI
import WidgetKit

struct GameEntry: TimelineEntry {
    let date: Date
    let game: NextGame?
}

struct GameProvider: TimelineProvider {
    static let sample = NextGame(
        id: "", title: "Poker du jeudi", kind: "Cash game", group: "Les amis du jeudi", location: "Chez Julie",
        start: Date().addingTimeInterval(2 * 86_400 + 5 * 3600).timeIntervalSince1970 * 1000, yes: 6, rsvp: "yes", plus: false
    )

    func placeholder(in context: Context) -> GameEntry { GameEntry(date: .now, game: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (GameEntry) -> Void) {
        completion(GameEntry(date: .now, game: context.isPreview ? Self.sample : current(at: .now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GameEntry>) -> Void) {
        let now = Date()
        guard let game = current(at: now) else {
            completion(Timeline(entries: [GameEntry(date: now, game: nil)], policy: .never))
            return
        }
        // Le texte change à minuit (« Demain », « Ce soir »), au début et à la fin de la soirée.
        var dates: Set<Date> = [now]
        let calendar = Calendar.current
        var midnight = calendar.startOfDay(for: now)
        for _ in 0..<14 {
            midnight = calendar.date(byAdding: .day, value: 1, to: midnight) ?? midnight.addingTimeInterval(86_400)
            if midnight < game.startDate { dates.insert(midnight) }
        }
        if game.startDate > now { dates.insert(game.startDate) }
        var entries = dates.sorted().map { GameEntry(date: $0, game: game) }
        entries.append(GameEntry(date: game.endDate, game: nil))
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func current(at date: Date) -> NextGame? {
        guard let game = NextGameStore.load(), game.endDate > date else { return nil }
        return game
    }
}

// MARK: - Textes

private let french = Locale(identifier: "fr_FR")

extension NextGame {
    func when(from date: Date) -> String {
        if startDate <= date { return "En cours" }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: startDate)).day ?? 0
        switch days {
        case 0: return calendar.component(.hour, from: startDate) >= 18 ? "Ce soir" : "Aujourd’hui"
        case 1: return "Demain"
        default: return "Dans \(days) jours"
        }
    }

    var hour: String { startDate.formatted(.dateTime.hour().minute().locale(french)) }
    var day: String { startDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(french)) }
    var players: String { yes > 1 ? "\(yes) à table" : (yes == 1 ? "1 à table" : "Personne encore") }
    var url: URL? { URL(string: "kicker://soiree/\(id)") }
}

// MARK: - Couleurs

private extension Color {
    static let gold = Color(red: 0.886, green: 0.761, blue: 0.522)
    static let night = Color(red: 0.043, green: 0.043, blue: 0.051)
    static let wine = Color(red: 0.361, green: 0.102, blue: 0.165)
    static let blueDeep = Color(red: 0.039, green: 0.165, blue: 0.471)
    static let blueKicker = Color(red: 0.086, green: 0.322, blue: 0.851)
}

private struct TableBackground: View {
    let plus: Bool
    var body: some View {
        LinearGradient(colors: plus ? [.wine, .night] : [.blueKicker, .blueDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Jeton de poker avec l'heure au centre.
private struct ChipView: View {
    let text: String
    let plus: Bool
    var body: some View {
        ZStack {
            Circle().fill(plus ? Color.wine : Color(red: 0.784, green: 0.063, blue: 0.18))
            Circle().strokeBorder(.white, style: StrokeStyle(lineWidth: 7, dash: [9, 9]))
            Circle().fill(plus ? Color.night : .white).padding(9)
            Text(text)
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .minimumScaleFactor(0.6).lineLimit(1)
                .foregroundStyle(plus ? Color.gold : Color.blueDeep)
                .padding(12)
        }
    }
}

// MARK: - Vues

struct GameWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GameEntry

    var body: some View {
        content
            .widgetURL(entry.game?.url)
            .containerBackground(for: .widget) {
                if family == .systemSmall || family == .systemMedium { TableBackground(plus: entry.game?.plus ?? false) }
            }
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }

    @ViewBuilder private var inline: some View {
        if let g = entry.game {
            Text("♠︎ \(g.when(from: entry.date)) \(g.hour)")
        } else {
            Text("♠︎ Aucune soirée")
        }
    }

    @ViewBuilder private var rectangular: some View {
        if let g = entry.game {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(g.when(from: entry.date)) · \(g.hour)").font(.headline).lineLimit(1)
                Text(g.title).lineLimit(1)
                Text(g.location.isEmpty ? g.players : g.location).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading) {
                Text("Kicker").font(.headline)
                Text("Aucune soirée prévue").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var small: some View {
        if let g = entry.game {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .top) {
                    ChipView(text: g.hour, plus: g.plus).frame(width: 62, height: 62)
                    Spacer(minLength: 0)
                    Text(g.day).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.8)).multilineTextAlignment(.trailing)
                }
                Spacer(minLength: 0)
                Text(g.when(from: entry.date)).font(.system(size: 19, weight: .heavy)).foregroundStyle(Color.gold).lineLimit(1).minimumScaleFactor(0.7)
                Text(g.title).font(.footnote.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                Text(g.players).font(.caption2).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }
        } else {
            EmptyTableView()
        }
    }

    @ViewBuilder private var medium: some View {
        if let g = entry.game {
            HStack(spacing: 16) {
                ChipView(text: g.hour, plus: g.plus).frame(width: 92, height: 92)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(g.when(from: entry.date)) · \(g.day)").font(.caption.weight(.bold)).foregroundStyle(Color.gold).lineLimit(1)
                    Text(g.title).font(.title3.weight(.heavy)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.8)
                    if !g.location.isEmpty {
                        Label(g.location, systemImage: "mappin.and.ellipse").font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                    }
                    Label(answer(g), systemImage: "person.2.fill").font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        } else {
            EmptyTableView()
        }
    }

    private func answer(_ g: NextGame) -> String {
        switch g.rsvp {
        case "yes": return "\(g.players), dont toi"
        case "maybe": return "\(g.players) · toi : peut-être"
        case "no": return "\(g.players) · sans toi"
        default: return "\(g.players) · tu viens ?"
        }
    }
}

private struct EmptyTableView: View {
    var body: some View {
        VStack(spacing: 6) {
            Text("♠︎ ♥︎ ♦︎ ♣︎").font(.headline).foregroundStyle(Color.gold)
            Text("Aucune soirée prévue").font(.footnote.weight(.bold)).foregroundStyle(.white).multilineTextAlignment(.center)
            Text("Ouvre Kicker pour en lancer une").font(.caption2).foregroundStyle(.white.opacity(0.8)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@main
struct KickerNextGameWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: NextGameStore.widgetKind, provider: GameProvider()) { GameWidgetView(entry: $0) }
            .configurationDisplayName("Prochaine soirée")
            .description("La date, l’heure et le nombre de joueurs de ta prochaine soirée.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}
