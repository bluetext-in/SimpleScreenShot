# Mac App Store listing: SimpleScreenShot

Copy-paste text for App Store Connect. Every feature below exists in the app today. OCR and the color picker are built; nothing here claims translation or pinning, because those are not built yet.

## Before you submit: things that can get the app rejected

1. **Donation links.** The main window and Settings → Support link to Ko-fi, Razorpay and UPI. Apple's rules (guideline 3.1.1) do not allow a for-profit developer to ask for donations or tips outside In-App Purchase. Ship the App Store build **without** the donation box and Support tab. Keep them in the GitHub build.
2. **Update check.** Mac App Store apps are updated by the App Store, so an in-app update checker is not allowed there. Ship the App Store build **without** it. It is only for the GitHub download.
3. **Screen Recording.** Say in the review notes that the permission is needed for screenshots (text below).
4. **Support URL.** App Store Connect needs a public web page, not just an email address.
5. **Privacy policy.** https://bluetext.in/assets/nav/privacy currently describes website analytics and ads. Add a section stating that SimpleScreenShot processes everything on the device and collects nothing.
6. **Name.** Do not use another product's name (for example Lightshot) in the title, subtitle, keywords or description.

A clean way to do 1 and 2 is a build flag, for example `APPSTORE`, that compiles those parts out. I have not added it yet.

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
Drag to select a region, or capture a full screen, a single window or a chosen display. Multiple monitors and Retina displays are supported.

PRECISE SELECTION
See live pixel dimensions, move and resize the selection with handles or the arrow keys, and press Escape to cancel. The overlay never appears in your screenshot.

ANNOTATE ON THE SPOT
Arrows, lines, rectangles, ellipses, freehand pencil, highlighter, text, blur, pixelate, eraser and crop. Move, resize and delete annotations until you export, with full undo and redo.

Text recognition (OCR): open any screenshot, new or from your history, and read or copy the text in it. Recognition runs on your Mac, so nothing is uploaded.

Color picker: sample any color on screen with the eyedropper and copy its hex value.

COPY OR SAVE
Press Command-C to copy the finished image, or save it as PNG, JPEG or PDF to a folder you choose with automatic timestamped names.

YOUR SHORTCUTS
Assign your own global keyboard shortcuts for region, full screen, window, full screen straight to the clipboard, and clipboard history. macOS shortcut conflicts are detected.

SCREENSHOT AND CLIPBOARD HISTORY
Browse, search, copy, reveal and delete past screenshots. Optional clipboard history keeps what you copy so you can find it again, with sorting and search.

PRIVATE BY DESIGN
Screenshots are processed and stored only on your Mac. There is no cloud, no account and no analytics. Screen Recording permission is used only to take the screenshots you ask for.

LIVES IN YOUR MENU BAR
Quick access from the menu bar, launch at login, light and dark mode, and keyboard-friendly controls.

## Keywords (100)

screenshot,screen capture,annotate,markup,blur,OCR,color picker,clipboard,snip,crop,offline

## What's New (first release)

First App Store release (with text recognition and a color picker): region, window and display capture, annotation tools with undo and redo, copy and save as PNG, JPEG or PDF, custom global shortcuts, screenshot history and clipboard history.

## App Review notes

SimpleScreenShot takes screenshots, so macOS asks for Screen Recording permission the first time you capture. To test: open the app, click Capture Region, grant the permission in System Settings → Privacy & Security → Screen & System Audio Recording, reopen the app if macOS asks, then drag over any area and press Return. The app makes no network connections in this build and needs no account or sign-in.

## App Privacy answers

- **Data collection:** Data Not Collected.
- **Tracking:** No.
- Clipboard and screenshot history are stored only in the app's local container and are never transmitted.

## Screenshots (Mac, 16:10)

Accepted sizes: 1280×800, 1440×900, 2560×1600 or 2880×1800. Up to 10, at least 1. Ready-made 2880×1800 frames:

| File | Headline |
|---|---|
| docs/screenshots/01-capture.png | Capture anything in a click |
| docs/screenshots/02-shortcuts.png | Shortcuts that fit your fingers |
| docs/screenshots/03-history.png | Screenshot and clipboard history |

**Still needed**, because these need a clean capture of your own: the region selection with its toolbar, and the editor with an annotated image. Use a plain desktop or a neutral photo, with no terminal, chat or personal data visible, then run the generator in `Tools/MakeStoreScreenshots.swift` (usage is at the top of the file).

## Tip jar (in-app purchases)

The App Store build offers optional tips through StoreKit; the donation links are not included. In App Store Connect, under the app's In-App Purchases, create three **Consumable** products with exactly these Product IDs:

| Product ID | Suggested name | Suggested price |
| --- | --- | --- |
| `in.bluetext.app.simplescreenshot.tip.small` | Small Tip | $0.99 |
| `in.bluetext.app.simplescreenshot.tip.medium` | Medium Tip | $4.99 |
| `in.bluetext.app.simplescreenshot.tip.large` | Large Tip | $9.99 |

Each needs a display name, a description and a review screenshot (the tip jar box in the main window). The Paid Apps Agreement plus banking and tax details must be active, and the products must be attached to the version you submit. Tips unlock nothing, which is what keeps this inside guideline 3.1.1.

To test locally without any App Store Connect setup, build the App Store variant in Xcode (add `APPSTORE` to Active Compilation Conditions), then Product > Scheme > Edit Scheme > Run > Options > StoreKit Configuration > `SimpleScreenShot.storekit`.
