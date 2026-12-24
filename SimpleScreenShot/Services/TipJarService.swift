#if APPSTORE
import Foundation
import StoreKit

/// Optional "tip the developer" in-app purchases (consumable). App Store variant only.
/// Product IDs must match the consumable products created in App Store Connect.
@MainActor
@Observable
final class TipJarService {
    static let productIDs = [
        "in.bluetext.app.simplescreenshot.tip.small",
        "in.bluetext.app.simplescreenshot.tip.medium",
        "in.bluetext.app.simplescreenshot.tip.large"
    ]

    var products: [Product] = []
    var isLoading = false
    var isPurchasing = false
    var message: String?
    var loadFailed = false

    // Ignored by Observation (the macro cannot track nonisolated storage) and nonisolated(unsafe)
    // so the nonisolated deinit can cancel it. It is only written once, in init.
    @ObservationIgnored nonisolated(unsafe) private var updatesTask: Task<Void, Never>?

    init() {
        // Finish tip transactions that complete outside a purchase call (e.g. Ask to Buy). The Supporter
        // purchase is SupporterStore's to handle.
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result, Self.productIDs.contains(transaction.productID) {
                    await transaction.finish()
                    self?.message = "Thank you for your support!"
                }
            }
        }
    }

    deinit { updatesTask?.cancel() }

    func loadProducts() async {
        guard products.isEmpty, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let loaded = try await Product.products(for: Self.productIDs)
            products = loaded.sorted { $0.price < $1.price }
            loadFailed = products.isEmpty
        } catch {
            // TipJarView says so already ("Tips are not available right now.").
            loadFailed = true
        }
    }

    func tip(_ product: Product) async {
        guard !isPurchasing else { return }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                if case .verified(let transaction) = result {
                    await transaction.finish()
                    message = "Thank you for your support!"
                } else {
                    message = "The purchase could not be verified."
                }
            case .pending:
                message = "Purchase pending approval."
            case .userCancelled:
                message = nil
            @unknown default:
                break
            }
        } catch {
            message = "The purchase failed: \(error.localizedDescription)"
        }
    }
}
#endif
