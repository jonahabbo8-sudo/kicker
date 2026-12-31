import Capacitor
import EventKit
import EventKitUI
import UIKit
import WidgetKit

/// Pont entre l'app (JavaScript) et l'iPhone : widget « Prochaine soirée » et agenda.
@objc(KickerNative)
public class KickerNative: CAPPlugin, CAPBridgedPlugin, EKEventEditViewDelegate {
    public let identifier = "KickerNative"
    public let jsName = "KickerNative"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "setNextGame", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "addToCalendar", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "takePendingGame", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getIcon", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setIcon", returnType: CAPPluginReturnPromise)
    ]

    private let eventStore = EKEventStore()
    private var calendarCall: CAPPluginCall?
    private var pendingGame: String?

    override public func load() {
        NotificationCenter.default.addObserver(self, selector: #selector(handleOpenURL(_:)), name: .capacitorOpenURL, object: nil)
    }

    // MARK: - Widget

    /// { game: {...} } enregistre la prochaine soirée ; { game: null } vide le widget.
    @objc func setNextGame(_ call: CAPPluginCall) {
        var next: NextGame?
        if let g = call.getObject("game"), let id = g["id"] as? String, let start = (g["start"] as? NSNumber)?.doubleValue {
            next = NextGame(
                id: id,
                title: g["title"] as? String ?? "Soirée",
                kind: g["kind"] as? String ?? "",
                group: g["group"] as? String ?? "",
                location: g["location"] as? String ?? "",
                start: start,
                yes: (g["yes"] as? NSNumber)?.intValue ?? 0,
                rsvp: g["rsvp"] as? String ?? "",
                plus: (g["plus"] as? NSNumber)?.boolValue ?? false
            )
        }
        if next != NextGameStore.load() {
            NextGameStore.save(next)
            WidgetCenter.shared.reloadTimelines(ofKind: NextGameStore.widgetKind)
        }
        call.resolve()
    }

    // MARK: - Agenda

    /// Ouvre la fiche d'événement d'Apple, déjà remplie. Le joueur choisit l'agenda et valide.
    /// Depuis iOS 17, cet écran ne demande aucun accès à l'agenda.
    @objc func addToCalendar(_ call: CAPPluginCall) {
        guard let start = call.getDouble("start") else {
            call.reject("Date manquante")
            return
        }
        let title = call.getString("title") ?? "Soirée Kicker"
        let location = call.getString("location") ?? ""
        let notes = call.getString("notes") ?? ""
        let hours = call.getDouble("hours") ?? 4

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard self.calendarCall == nil, let presenter = self.bridge?.viewController else {
                call.reject("Agenda déjà ouvert")
                return
            }
            let event = EKEvent(eventStore: self.eventStore)
            event.title = title
            event.startDate = Date(timeIntervalSince1970: start / 1000)
            event.endDate = event.startDate.addingTimeInterval(hours * 3600)
            if !location.isEmpty { event.location = location }
            if !notes.isEmpty { event.notes = notes }
            event.addAlarm(EKAlarm(relativeOffset: -24 * 3600))
            event.addAlarm(EKAlarm(relativeOffset: -2 * 3600))

            let editor = EKEventEditViewController()
            editor.eventStore = self.eventStore
            editor.event = event
            editor.editViewDelegate = self
            self.calendarCall = call
            presenter.present(editor, animated: true)
        }
    }

    public func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
        let call = calendarCall
        calendarCall = nil
        controller.dismiss(animated: true) {
            call?.resolve(["saved": action == .saved])
        }
    }

    // MARK: - Icône de l'app

    private static let plusIcon = "AppIconPlus"

    @objc func getIcon(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            call.resolve(["plus": UIApplication.shared.alternateIconName == Self.plusIcon])
        }
    }

    /// { plus: true } met l'icône noire et or, { plus: false } remet la bleue. iOS prévient le joueur.
    @objc func setIcon(_ call: CAPPluginCall) {
        let plus = call.getBool("plus") ?? false
        DispatchQueue.main.async {
            let app = UIApplication.shared
            let name: String? = plus ? Self.plusIcon : nil
            guard app.supportsAlternateIcons, app.alternateIconName != name else {
                call.resolve(["plus": app.alternateIconName == Self.plusIcon])
                return
            }
            app.setAlternateIconName(name) { error in
                if let error {
                    call.reject(error.localizedDescription)
                } else {
                    call.resolve(["plus": plus])
                }
            }
        }
    }

    // MARK: - Ouverture depuis le widget (kicker://soiree/<id>)

    @objc private func handleOpenURL(_ notification: Notification) {
        guard let info = notification.object as? [String: Any],
              let url = info["url"] as? URL,
              url.scheme == "kicker", url.host == "soiree" else { return }
        let id = url.lastPathComponent
        guard !id.isEmpty, id != "/" else { return }
        pendingGame = id
        bridge?.triggerWindowJSEvent(eventName: "kickerOpenGame")
    }

    @objc func takePendingGame(_ call: CAPPluginCall) {
        let id = pendingGame
        pendingGame = nil
        call.resolve(["id": id ?? ""])
    }
}

/// Écran principal : Capacitor avec le pont Kicker en plus.
final class KickerViewController: CAPBridgeViewController {
    override func capacitorDidLoad() {
        bridge?.registerPluginInstance(KickerNative())
    }
}
