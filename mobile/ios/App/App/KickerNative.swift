import Capacitor
import EventKit
import EventKitUI
import StoreKit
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
        CAPPluginMethod(name: "setIcon", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "storeProducts", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "storePurchase", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "storeTransactions", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "storeFinish", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "storeRestore", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "storeManage", returnType: CAPPluginReturnPromise)
    ]

    private let eventStore = EKEventStore()
    private var calendarCall: CAPPluginCall?
    private var pendingGame: String?
    private var storeUpdates: Task<Void, Never>?

    override public func load() {
        NotificationCenter.default.addObserver(self, selector: #selector(handleOpenURL(_:)), name: .capacitorOpenURL, object: nil)
        // Renouvellement, achat validé plus tard (contrôle parental) : on prévient l'app.
        storeUpdates = Task { [weak self] in
            for await _ in Transaction.updates {
                await MainActor.run { self?.bridge?.triggerWindowJSEvent(eventName: "kickerStore") }
            }
        }
    }

    deinit { storeUpdates?.cancel() }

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

    // MARK: - Kicker+ par l'App Store

    @objc func storeProducts(_ call: CAPPluginCall) {
        Task {
            do { call.resolve(["products": try await KickerStore.products()]) } catch { call.reject(error.localizedDescription) }
        }
    }

    /// { id, account } : identifiant du produit et identifiant du compte Kicker.
    @objc func storePurchase(_ call: CAPPluginCall) {
        guard let id = call.getString("id"), let account = UUID(uuidString: call.getString("account") ?? "") else {
            call.reject("Achat incomplet")
            return
        }
        Task {
            do { call.resolve(try await KickerStore.purchase(productID: id, account: account)) } catch { call.reject(error.localizedDescription) }
        }
    }

    @objc func storeTransactions(_ call: CAPPluginCall) {
        Task { call.resolve(["transactions": await KickerStore.transactions()]) }
    }

    @objc func storeFinish(_ call: CAPPluginCall) {
        Task {
            await KickerStore.finishAll()
            call.resolve()
        }
    }

    /// « Restaurer mes achats » : redemande à l'App Store les abonnements de ce compte Apple.
    @objc func storeRestore(_ call: CAPPluginCall) {
        Task {
            do {
                try await AppStore.sync()
                call.resolve(["transactions": await KickerStore.transactions()])
            } catch { call.reject(error.localizedDescription) }
        }
    }

    /// Page d'Apple pour changer de formule ou résilier.
    @objc func storeManage(_ call: CAPPluginCall) {
        Task { @MainActor [weak self] in
            guard let scene = self?.bridge?.viewController?.view.window?.windowScene else {
                call.reject("Fenêtre introuvable")
                return
            }
            do {
                try await AppStore.showManageSubscriptions(in: scene)
                call.resolve()
            } catch { call.reject(error.localizedDescription) }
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
