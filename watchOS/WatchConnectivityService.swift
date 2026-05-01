import Foundation
import WatchConnectivity
import Combine

@MainActor
final class WatchConnectivityService: NSObject, ObservableObject {

    static let shared = WatchConnectivityService()

    @Published var summary: WatchSummary
    @Published var meals: [WatchMealItem]
    @Published var recentProducts: [WatchProductItem]
    @Published var isLoading = false
    @Published var lastError: String?

    private override init() {
        let store = WatchSharedStore.shared
        summary = store.loadSummary()
        meals = store.loadMeals()
        recentProducts = store.loadRecentProducts()
        super.init()

        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    // MARK: - Actions

    func requestDiary() {
        guard WCSession.default.activationState == .activated else { return }
        isLoading = true
        lastError = nil
        WCSession.default.sendMessage(["action": "getDiary"]) { [weak self] reply in
            Task { @MainActor [weak self] in
                self?.handleReply(reply)
                self?.isLoading = false
            }
        } errorHandler: { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.lastError = "Нет связи с iPhone"
                self?.isLoading = false
            }
        }
    }

    func addMeal(product: WatchProductItem, grams: Double, mealType: String) {
        guard WCSession.default.activationState == .activated else { return }
        isLoading = true
        lastError = nil
        let message: [String: Any] = [
            "action": "addMeal",
            "productId": product.id,
            "grams": grams,
            "mealType": mealType
        ]
        WCSession.default.sendMessage(message) { [weak self] reply in
            Task { @MainActor [weak self] in
                self?.handleReply(reply)
                self?.isLoading = false
            }
        } errorHandler: { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.lastError = "Нет связи с iPhone"
                self?.isLoading = false
            }
        }
    }

    // MARK: - Reply Handling

    func handleReply(_ reply: [String: Any]) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970

        if let data = reply["summary"] as? Data,
           let decoded = try? decoder.decode(WatchSummary.self, from: data) {
            summary = decoded
            WatchSharedStore.shared.save(summary: decoded)
        }

        if let data = reply["meals"] as? Data,
           let decoded = try? decoder.decode([WatchMealItem].self, from: data) {
            meals = decoded
            WatchSharedStore.shared.save(meals: decoded)
        }

        if let data = reply["recentProducts"] as? Data,
           let decoded = try? decoder.decode([WatchProductItem].self, from: data) {
            recentProducts = decoded
            WatchSharedStore.shared.save(recentProducts: decoded)
        }
    }
}

// MARK: - WCSessionDelegate

extension WatchConnectivityService: WCSessionDelegate {

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        if activationState == .activated {
            Task { @MainActor in
                self.requestDiary()
            }
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        Task { @MainActor in
            self.handleReply(applicationContext)
        }
    }
}
