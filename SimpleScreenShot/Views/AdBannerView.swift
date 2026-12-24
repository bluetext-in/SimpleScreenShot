import SwiftUI

/// One sponsor message for the banner at the bottom of the main window.
///
/// The ads are bundled with the app: nothing is downloaded, nothing is personalised and the app doesn't
/// track clicks. Clicking an ad only opens its link in the browser or mail app.
/// Ad networks such as AdMob do not support macOS apps, so this is a direct-sold / house-ad slot:
/// see docs/SPONSORS.md for selling it and adding a sponsor.
struct SponsoredAd: Identifiable, Equatable {
    let id: String
    let title: String
    let message: String
    /// SF Symbol shown before the title when there is no logo.
    let symbol: String
    /// The sponsor's link. A sponsor may give a link with their own campaign tags (utm_…) to count visits.
    let url: URL
    /// Tooltip that says where the click goes.
    let destination: String
    /// Name of a logo image in the asset catalog, shown instead of `symbol` (about 16 pt tall).
    var logo: String? = nil

    /// Edit this list to change the banner. Ads rotate in this order.
    /// The "Advertise here" slot is left out of the App Store build, where App Review can treat it
    /// as placeholder content.
    static let all: [SponsoredAd] = {
        var ads = [bluetext]
        #if !APPSTORE
        ads.append(advertise)
        #endif
        return ads
    }()

    private static let bluetext = SponsoredAd(
        id: "bluetext",
        title: "BlueTEXT",
        message: "More simple, private apps from the makers of SimpleScreenShot.",
        symbol: "sparkles",
        url: URL(string: "https://bluetext.in")!,
        destination: "Opens bluetext.in")

    private static let advertise = SponsoredAd(
        id: "advertise",
        title: "Advertise here",
        message: "Reach Mac users who capture and share every day.",
        symbol: "megaphone",
        url: URL(string: "mailto:admin@bluetext.in?subject=Advertising%20in%20SimpleScreenShot")!,
        destination: "Email admin@bluetext.in")

    /// Where "Report This Ad" goes (App Store guideline 2.5.18 asks for a way to report ads).
    var reportURL: URL {
        URL(string: "mailto:admin@bluetext.in?subject=Report%20ad%20%22\(id)%22%20in%20SimpleScreenShot")!
    }
}

/// A slim, clearly labelled ad that rotates through `SponsoredAd.all`, with an info button that
/// explains the ad and lets people report it. Rotation pauses while the pointer is over the banner.
struct AdBannerView: View {
    /// Whether "About This Ad" is showing. Owned by the window, so it can pause its own shortcuts.
    @Binding var showsInfo: Bool
    /// Offers the Supporter purchase in "About This Ad" (App Store build).
    var removeAds: (() -> Void)? = nil
    var ads: [SponsoredAd] = SponsoredAd.all
    var interval: Duration = .seconds(30)
    @State private var index = 0
    @State private var isHovering = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let ad = current {
            HStack(spacing: 6) {
                Button {
                    openURL(ad.url)
                } label: {
                    HStack(spacing: 8) {
                        Text("Ad")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .overlay(Capsule().strokeBorder(.secondary.opacity(0.5), lineWidth: 0.5))
                        if let logo = ad.logo, let image = NSImage(named: logo) {
                            Image(nsImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(height: 16)
                                .accessibilityHidden(true)
                        } else {
                            Image(systemName: ad.symbol)
                                .foregroundStyle(.tint)
                        }
                        Text(ad.title)
                            .fontWeight(.semibold)
                            .layoutPriority(1)
                        Text(ad.message)
                            .foregroundStyle(.secondary)
                            .truncationMode(.tail)
                    }
                    .font(.callout)
                    .lineLimit(1)
                    .opacity(isHovering ? 0.8 : 1)
                    .contentShape(Rectangle())
                    .id(ad.id)
                    .transition(.opacity)
                }
                .buttonStyle(.plain)
                .help(ad.destination)
                .accessibilityLabel("Advertisement: \(ad.title). \(ad.message)")
                .accessibilityHint(ad.destination)
                .contextMenu {
                    Button("About This Ad") { showsInfo = true }
                    Button("Report This Ad…") { openURL(ad.reportURL) }
                }

                Button {
                    showsInfo = true
                } label: {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("About this ad")
                .accessibilityLabel("About this ad")
                .popover(isPresented: $showsInfo, arrowEdge: .top) {
                    AdInfoView(ad: ad, report: {
                        showsInfo = false
                        openURL(ad.reportURL)
                    }, removeAds: removeAds.map { remove in
                        {
                            showsInfo = false
                            remove()
                        }
                    })
                }
            }
            .onHover { isHovering = $0 }
            .task(id: ads.map(\.id)) { await rotate() }
        }
    }

    private var current: SponsoredAd? {
        ads.isEmpty ? nil : ads[index % ads.count]
    }

    private func rotate() async {
        guard ads.count > 1 else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            if !isHovering && !showsInfo {
                withAnimation(.easeInOut(duration: 0.35)) { index = (index + 1) % ads.count }
            }
        }
    }
}

private struct AdInfoView: View {
    let ad: SponsoredAd
    let report: () -> Void
    var removeAds: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("About This Ad").font(.headline)
            Text("Ads in SimpleScreenShot are chosen by the developer and are the same for everyone. No information about you is used to pick them, nothing is downloaded, and the app doesn’t track clicks. An advertiser’s website may count visits that come from the app.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            // The address is shown too, for people without a mail app set up.
            Text("To report an ad, click Report This Ad… or email admin@bluetext.in.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            HStack {
                if let removeAds {
                    Button("Remove Ads…", action: removeAds)
                        .help("Become a Supporter: a one-time purchase that removes the ad bar")
                }
                Spacer()
                Button("Report This Ad…", action: report)
            }
        }
        .padding(14)
        .frame(width: 300)
    }
}
