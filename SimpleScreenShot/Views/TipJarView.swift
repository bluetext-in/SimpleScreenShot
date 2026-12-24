#if APPSTORE
import SwiftUI
import StoreKit

/// Optional tips via in-app purchase (App Store variant).
struct TipJarView: View {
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
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label("Leave a tip", systemImage: "heart.fill")
                .font(.headline)
                .foregroundStyle(.pink)
        }
        .task { await tips.loadProducts() }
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
