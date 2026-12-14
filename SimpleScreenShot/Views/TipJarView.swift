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
                    HStack {
                        ForEach(tips.products) { product in
                            Button {
                                Task { await tips.tip(product) }
                            } label: {
                                Text("\(product.displayName) \(product.displayPrice)")
                                    .frame(maxWidth: .infinity)
                            }
                            .disabled(tips.isPurchasing)
                        }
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
}
#endif
