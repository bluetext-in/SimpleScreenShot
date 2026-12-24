#if APPSTORE
import Foundation
import Observation
import StoreKit

/// The one-time "Supporter" purchase (non-consumable): removes the ad bar for good and supports
/// development. App Store build only; the product ID must match the non-consumable product in
/// App Store Connect.
@MainActor
@Observable
final class SupporterStore {
    static let productID = "in.bluetext.app.simplescreenshot.supporter"
    private static let rememberedKey = "isSupporter"

    /// Whether this Apple Account owns the purchase. Remembered between launches so the ad bar doesn't
    /// flash before StoreKit answers; StoreKit's entitlements are checked at launch and on every update.
    private(set) var isSupporter = UserDefaults.standard.bool(forKey: SupporterStore.rememberedKey)
    private(set) var product: Product?
    private(set) var isPurchasing = false
    private(set) var isRestoring = false
    var message: String?

    // Ignored by Observation and nonisolated(unsafe) so the nonisolated deinit can cancel it; written once.
    @ObservationIgnored nonisolated(unsafe) private var updatesTask: Task<Void, Never>?

    init() {
        // Purchases that complete outside `purchase()` (Ask to Buy, another Mac) and refunds.
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                guard case .verified(let transaction) = result, transaction.productID == Self.productID else { continue }
                await transaction.finish()
                await self?.refreshEntitlement()
            }
        }
        Task { await refreshEntitlement() }
    }

    deinit { updatesTask?.cancel() }

    private func setSupporter(_ value: Bool) {
        isSupporter = value
        UserDefaults.standard.set(value, forKey: Self.rememberedKey)
    }

    /// Asks StoreKit whether the purchase is owned (and not refunded).
    func refreshEntitlement() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productID == Self.productID,
               transaction.revocationDate == nil {
                owned = true
            }
        }
        setSupporter(owned)
    }

    func loadProduct() async {
        guard product == nil else { return }
        product = try? await Product.products(for: [Self.productID]).first
    }

    func purchase() async {
        guard !isPurchasing, !isSupporter else { return }
        isPurchasing = true
        defer { isPurchasing = false }
        await loadProduct()
        guard let product else {
            message = "The Supporter purchase isn’t available right now. Please try again later."
            return
        }
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let transaction) = result else {
                    message = "The purchase could not be verified."
                    return
                }
                await transaction.finish()
                setSupporter(true)
                message = "Thank you for becoming a Supporter! The ad bar is gone."
            case .pending:
                message = "The purchase is waiting for approval."
            case .userCancelled:
                message = nil
            @unknown default:
                break
            }
        } catch {
            message = "The purchase failed: \(error.localizedDescription)"
        }
    }

    /// Restores the purchase made with this Apple Account (for example on another Mac or after reinstalling).
    func restore() async {
        guard !isRestoring else { return }
        isRestoring = true
        defer { isRestoring = false }
        do {
            try await AppStore.sync()
            await refreshEntitlement()
            message = isSupporter
                ? "Your Supporter purchase was restored. Thank you!"
                : "No Supporter purchase was found for this Apple Account."
        } catch {
            message = "Purchases could not be restored: \(error.localizedDescription)"
        }
    }
}
#endif
