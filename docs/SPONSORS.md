# Selling the ad slot to sponsors

SimpleScreenShot shows one slim, labelled ad at the bottom of the main window. There is no ad network:
ad networks such as AdMob don't support Mac apps, and the app promises no tracking. Instead, you sell the
slot directly to sponsors and ship their ad inside the app. In the App Store version, people can remove
the ad bar with the one-time **Supporter** purchase.

## What a sponsor gets

- A place in the rotating ad at the bottom of the main window: their logo (or a symbol), name, one short
  line of text, and a link. Ads rotate every 30 seconds and pause while the pointer is over the bar.
- The ad is labelled **Ad**, and its ⓘ button explains it and offers **Report This Ad…**, as App Store
  guideline 2.5.18 requires.
- Nothing about the viewer is collected, and the app doesn't track clicks. To count visits, give the
  sponsor's link their own campaign tags, for example
  `https://example.com/?utm_source=simplescreenshot&utm_medium=app&utm_campaign=sponsor`.

## Pricing and payment

- Sell by the month or by the release (the ad stays until you ship a release without it). Start small,
  for example a few thousand rupees or a few tens of dollars a month, and raise it as downloads grow.
- Share real numbers with sponsors: downloads per release from the GitHub release page (or a GitHub
  Insights traffic export), and App Store Connect's App Analytics once the app is on the App Store.
- Take payment through **GitHub Sponsors** (one-time or monthly tiers; it pays Indian bank accounts in
  rupees) or with an invoice paid through Razorpay.
- Agree in writing on the dates, the text, the link and what is not allowed (below).

## What is not allowed

- Anything unsuitable for a 4+ age rating, misleading claims, or competitors' trademarks.
- Tracking pixels, scripts or anything that loads from the internet: the ad is text, a logo and a link.
- Links that download software directly. Link to a web page instead.

## Adding a sponsor

1. Add the sponsor's logo to `SimpleScreenShot/Assets.xcassets` as an image set (PNG or PDF, about
   32 × 32 px at 1x and 64 × 64 px at 2x; a transparent background works best).
2. In `SimpleScreenShot/Views/AdBannerView.swift`, add the ad and put it in `SponsoredAd.all`:

   ```swift
   private static let example = SponsoredAd(
       id: "example",
       title: "Example",
       message: "One short line about the sponsor.",
       symbol: "star",                      // shown if the logo is missing
       url: URL(string: "https://example.com/?utm_source=simplescreenshot")!,
       destination: "Opens example.com",
       logo: "ExampleLogo")                 // the image set's name
   ```

   Ads rotate in the order of `SponsoredAd.all`. Keep **BlueTEXT** if you like. The **Advertise here**
   slot only appears in the GitHub build.
3. Build, check the bar in light and dark mode, and release (`bash Tools/release_all.sh … --release`).
   Remove the ad again in the first release after the sponsorship ends.

App Store builds go through App Review with every new ad, so plan a few days before a sponsorship starts.
