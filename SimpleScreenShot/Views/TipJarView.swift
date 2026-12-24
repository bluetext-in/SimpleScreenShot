#if APPSTORE
import SwiftUI
import StoreKit

/// Optional tips, and the one-time Supporter purchase that removes the ad bar (App Store variant).
struct TipJarView: View {
    @Environment(AppState.self) private var appState
    @State private var tips = TipJarService()

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("SimpleScreenShot is free and works offline. If it saves you time, an optional tip helps fund new features. Tips unlock nothing.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if tips.isLoading {
                    ProgressView().controlSize(.small)
                } else if tips.products.isEmpty {
                    Text(tips.loadFailed ? "Tips are not available right now." : "")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    // Side by side when there is room (Settings), stacked in the narrow capture panel.
                    ViewThatFits(in: .horizontal) {
                        HStack { tipButtons }
                        VStack { tipButtons }
                    }
                }
                if let message = tips.message {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
                Divider()
                supporter
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label("Support SimpleScreenShot", systemImage: "heart.fill")
                .font(.headline)
                .foregroundStyle(.pink)
        }
        .task {
            await tips.loadProducts()
            await appState.supporter.loadProduct()
        }
    }

    @ViewBuilder
    private var supporter: some View {
        let store = appState.supporter
        if store.isSupporter {
            Label("You’re a Supporter. Thank you! The ad bar is gone.", systemImage: "checkmark.seal.fill")
                .font(.callout)
                .foregroundStyle(.green)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Become a Supporter to remove the ad bar for good, with a one-time purchase.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Task { await store.purchase() }
            } label: {
                Text(store.product.map { "Become a Supporter \($0.displayPrice)" } ?? "Become a Supporter")
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
            .disabled(store.isPurchasing)
        }
        Button("Restore Purchases") {
            Task { await store.restore() }
        }
        .buttonStyle(.link)
        .font(.caption)
        .disabled(store.isRestoring)
        .help("Restore the Supporter purchase made with your Apple Account, for example on another Mac")
        if let message = store.message {
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var tipButtons: some View {
        ForEach(tips.products) { product in
            Button {
                Task { await tips.tip(product) }
            } label: {
                Text("\(product.displayName) \(product.displayPrice)")
                    .lineLimit(1)
                    .fixedSize()
                    .frame(maxWidth: .infinity)
            }
            .disabled(tips.isPurchasing)
        }
    }
}
#endif
