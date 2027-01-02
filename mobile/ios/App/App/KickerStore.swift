import Capacitor
import StoreKit
import UIKit

/// Achat de Kicker+ avec l'App Store (StoreKit 2).
/// Le serveur vérifie chaque achat ; une transaction n'est terminée qu'une fois enregistrée chez nous.
enum KickerStore {
    static let productIDs = ["com.kickergame.app.plus.month", "com.kickergame.app.plus.year"]

    static func plan(for id: String) -> String { id.hasSuffix(".year") ? "year" : "month" }

    /// Prix affichés par l'App Store, dans la devise du joueur.
    static func products() async throws -> [[String: Any]] {
        try await Product.products(for: productIDs).map { product in
            [
                "id": product.id,
                "plan": plan(for: product.id),
                "price": product.displayPrice,
                "perMonth": (product.price / (plan(for: product.id) == "year" ? 12 : 1)).formatted(product.priceFormatStyle)
            ]
        }
    }

    /// Ouvre la feuille d'achat d'Apple. `account` relie l'achat au compte Kicker.
    @MainActor
    static func purchase(productID: String, account: UUID) async throws -> [String: Any] {
        guard let product = try await Product.products(for: [productID]).first else { return ["state": "unavailable"] }
        switch try await product.purchase(options: [.appAccountToken(account)]) {
        case .success(let result): return ["state": "purchased", "transaction": result.jwsRepresentation]
        case .userCancelled: return ["state": "cancelled"]
        case .pending: return ["state": "pending"]
        @unknown default: return ["state": "cancelled"]
        }
    }

    /// Abonnements en cours et achats pas encore enregistrés, signés par Apple.
    static func transactions() async -> [String] {
        var found: [String] = []
        for await result in Transaction.currentEntitlements where productIDs.contains(result.unsafePayloadValue.productID) {
            found.append(result.jwsRepresentation)
        }
        for await result in Transaction.unfinished where productIDs.contains(result.unsafePayloadValue.productID) {
            if !found.contains(result.jwsRepresentation) { found.append(result.jwsRepresentation) }
        }
        return found
    }

    /// À appeler quand le serveur a enregistré les achats.
    static func finishAll() async {
        for await result in Transaction.unfinished where productIDs.contains(result.unsafePayloadValue.productID) {
            await result.unsafePayloadValue.finish()
        }
    }
}
