# Mac App Store listing: SimpleScreenShot

Copy-paste text for App Store Connect. Every feature below exists in the app today. OCR and the color picker are built; nothing here claims translation or pinning, because those are not built yet.

## Before you submit: things that can get the app rejected

1. **Donation links.** The GitHub build links to Ko-fi, Razorpay and BlueTEXT Support (bluetextin.stck.me), and copies a UPI ID, from the main window's **Donate** menu (bottom right) and Settings → Support. Apple's rules (guideline 3.1.1) do not allow a for-profit developer to ask for donations or tips outside In-App Purchase. The `APPSTORE` build flag compiles these out (`bash Tools/build_release.sh archive` sets it); the App Store build offers the StoreKit tip jar instead.
2. **Update check.** Mac App Store apps are updated by the App Store, so an in-app update checker is not allowed there. The `APPSTORE` flag compiles it out too. It is only for the GitHub download.
3. **Screen Recording.** Say in the review notes that the permission is needed for screenshots (text below).
4. **Support URL.** App Store Connect needs a public web page, not just an email address.
5. **Privacy policy.** https://bluetext.in/assets/nav/privacy currently describes website analytics and ads. Add a section stating that SimpleScreenShot processes everything on the device and collects nothing, and that its in-app ad banner is bundled, not personalised and not tracked.
6. **Name.** Do not use another product's name (for example Lightshot) in the title, subtitle, keywords or description.
7. **Ads (guideline 2.5.18).** The main window shows a small house-ad banner at the bottom, labelled "Ad". Its ⓘ button shows "About This Ad" (the ads are the same for everyone; no information about the user is used) and "Report This Ad…", which the guideline requires. Ads only open a link in the browser or mail app; nothing is downloaded or tracked. The "Advertise here" house ad is left out of `APPSTORE` builds, so reviewers don't see placeholder content. Keep the ads appropriate for a 4+ rating and answer any advertising question in the age-rating questionnaire with "Yes".

## App information

| Field | Value |
|---|---|
| Name (30) | SimpleScreenShot |
| Subtitle (30) | Capture, Annotate, Copy |
| Category | Productivity (secondary: Graphics & Design) |
| Age rating | 4+ |
| Price | Free |
| Copyright | © 2026 Tulsiram Methre |
| Bundle ID | in.bluetext.app.simplescreenshot |
| Support URL | *(your public support page)* |
| Marketing URL | https://bluetext.in/assets/nav/marketing |
| Privacy policy URL | https://bluetext.in/assets/nav/privacy |

## Promotional text (170)

Capture any region, window or display, mark it up, and copy or save it in seconds. Fast, native and 100% offline. Your screenshots never leave your Mac.

## Description

SimpleScreenShot is a fast, native screenshot app for macOS. Capture, annotate, copy. Everything happens on your Mac, with no account, no upload and no tracking.

CAPTURE ANYTHING
Drag to select a region, or capture a single window, the screen you are on, or every display at once. Multiple monitors and Retina displays are supported.

ALL YOUR DISPLAYS IN ONE IMAGE
Capture every connected display at the same moment, combined into one image laid out like your real arrangement. Or choose just the displays you want.

PRECISE SELECTION
See live pixel dimensions, move and resize the selection with handles or the arrow keys, and press Escape to cancel. The overlay never appears in your screenshot.

ANNOTATE ON THE SPOT
Arrows, lines, rectangles, ellipses, freehand pencil, highlighter, text, blur, pixelate, eraser and crop. Move, resize and delete annotations until you export, with full undo and redo.

Text recognition (OCR): open any screenshot, new or from your history, and read or copy the text in it. Recognition runs on your Mac, so nothing is uploaded.

Color picker: sample any color on screen with the eyedropper and copy its hex value.

COPY OR SAVE
Press Command-C to copy the finished image, or save it as PNG, JPEG or PDF to a folder you choose with automatic timestamped names.

YOUR SHORTCUTS
Assign your own global keyboard shortcuts for region, full screen, all displays, the front window, full screen straight to the clipboard, and clipboard history. macOS shortcut conflicts are detected.

SCREENSHOT AND CLIPBOARD HISTORY
Browse and search past screenshots, then select several at once to copy, save to a folder, show in Finder or delete. Optional clipboard history keeps what you copy so you can find it again, with sorting, search and multi-select.

PRIVATE BY DESIGN
Screenshots are processed and stored only on your Mac. There is no cloud, no account and no analytics. Screen Recording permission is used only to take the screenshots you ask for. The small ad banner is built into the app and is never personalised or tracked, and a one-time Supporter purchase removes it.

LIVES IN YOUR MENU BAR
Quick access from the menu bar, launch at login, light and dark mode, and keyboard-friendly controls.

## Keywords (100)

screenshot,screen capture,annotate,markup,blur,OCR,color picker,clipboard,snip,crop,offline

## What's New (first release)

First App Store release (with text recognition and a color picker): region, window and display capture, annotation tools with undo and redo, copy and save as PNG, JPEG or PDF, custom global shortcuts, screenshot history and clipboard history.

## What's New (1.2.0)

- Capture all displays at once, in one image laid out like your real arrangement, or pick the displays you want. New Capture All Displays shortcut and Shortcuts action.
- A cleaner main window: capture tiles (press Return for your default), a panel that scrolls in small windows, and a larger preview with Edit, Copy and Save.
- The window shortcut now captures the front window of the app you are using.
- Region selection appears instantly, works on every connected display, and can stretch across displays into one image, with the annotation tools available across all of them.
- On full-screen and all-displays captures, arrows, shapes, text, blur and pixelation are now drawn at a clearly visible size, and editing these large images is smoother.
- Screenshot History: select several screenshots to copy, save to a folder, show in Finder or delete them.
- Clipboard History: select several items to copy them back together, copy their combined text, or delete them.
- A small, clearly labelled ad at the bottom of the main window. Ads are bundled with the app, not personalised and not tracked; use ⓘ to learn more or report one. Become a Supporter with a one-time purchase to remove it.
- Press Return in a region selection to copy it, with your annotations, and close it, ready to paste.
- A new app icon, and a small colour version of it in the menu bar.

## App Review notes

SimpleScreenShot takes screenshots, so it needs Screen Recording permission; the capture tiles stay disabled until it is granted. To test: (1) Open the app. On first launch a welcome sheet appears; click Get Started. Clipboard history is optional, stays on this Mac, and can be turned off on that sheet or in Settings → History. (2) Click Request Access in the notice at the top of the main window and allow access in the macOS prompt. If the prompt was already answered, Request Access opens System Settings → Privacy & Security → Screen & System Audio Recording instead; turn on SimpleScreenShot there. Choose Quit & Reopen if macOS asks. (3) Click the Region tile (or press Return), drag over any area and press Return; the selection is copied to the clipboard and shown in the main window (Settings → Capture can open the editor instead). The in-app purchases are three optional tips (consumable) and Supporter (non-consumable, removes the ad bar). They are in Settings → Support and in the Support SimpleScreenShot box at the bottom of the main window's left panel (scroll down); Supporter is also the Remove Ads button at the bottom right of the main window and in the ad's ⓘ popover. Restore Purchases is in both places that offer it. The app makes no network connections in this build and needs no account or sign-in. The banner at the bottom of the main window is a bundled house ad; its ⓘ button shows About This Ad and Report This Ad….

## App Privacy answers

- **Data collection:** Data Not Collected.
- **Tracking:** No.
- Clipboard and screenshot history are stored only in the app's local container and are never transmitted.

## Screenshots (Mac, 16:10)

Accepted sizes: 1280×800, 1440×900, 2560×1600 or 2880×1800. Up to 10, at least 1. Screenshots must match the version you submit (guideline 2.3), so retake the outdated ones before submitting 1.2.0:

| File | Headline | Status |
|---|---|---|
| docs/screenshots/01-capture.png | Capture anything in a click | Current (1.2.0 App Store build: capture tiles, Displays map, an All Displays capture, the library and the ad bar; the tip jar is further down the panel, out of view) |
| docs/screenshots/02-shortcuts.png | Shortcuts that fit your fingers | **Retake.** It lacks the Capture All Displays and Capture Front Window rows. |
| docs/screenshots/03-history.png | Screenshot and clipboard history | Current |

**Still needed**, because these need a clean capture of your own: the Screenshot History window with several items selected, the region selection with its toolbar, and the editor with an annotated image. Use a plain desktop or a neutral photo, with no terminal, chat or personal data visible, then run the generator in `Tools/MakeStoreScreenshots.swift` (usage is at the top of the file).

## Tip jar and Supporter (in-app purchases)

The App Store build offers optional tips and a one-time Supporter purchase through StoreKit; the donation links are not included. In App Store Connect, under the app's In-App Purchases, create three **Consumable** products and one **Non-Consumable** product with exactly these Product IDs:

| Product ID | Suggested name | Suggested price |
| --- | --- | --- |
| `in.bluetext.app.simplescreenshot.tip.small` | Small Tip | $0.99 |
| `in.bluetext.app.simplescreenshot.tip.medium` | Medium Tip | $4.99 |
| `in.bluetext.app.simplescreenshot.tip.large` | Large Tip | $9.99 |
| `in.bluetext.app.simplescreenshot.supporter` (Non-Consumable) | Supporter | $2.99 |

Each needs a display name, a description and a review screenshot (the Support SimpleScreenShot box in the main window). Suggested Supporter description: "Removes the ad bar for good and supports development." The Paid Apps Agreement plus banking and tax details must be active, and the products must be attached to the version you submit. Tips unlock nothing; Supporter unlocks only the removal of the ad bar, and Restore Purchases brings it back on another Mac. Both go through In-App Purchase, which keeps them inside guideline 3.1.1.

To test locally without any App Store Connect setup, build the App Store variant in Xcode (add `APPSTORE` to Active Compilation Conditions), then Product > Scheme > Edit Scheme > Run > Options > StoreKit Configuration > `SimpleScreenShot.storekit`.
