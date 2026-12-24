# SimpleScreenShot

A fast, native macOS screenshot app in the spirit of Lightshot. Capture a region, a window or a whole display, annotate it on the spot, then copy or save it. Your screenshots stay on your Mac.

**Requires** macOS 27.2 or later on Apple Silicon.

## Download

1. Open the [latest release](https://github.com/bluetext-in/SimpleScreenShot/releases/latest).
2. Download `SimpleScreenShot-<version>-macOS-arm64.dmg`, open it, and drag **SimpleScreenShot** into **Applications**.
3. The release is ad-hoc signed and not notarized, so macOS blocks it the first time. Open the app once, then go to **System Settings → Privacy & Security**, click **Open Anyway** next to SimpleScreenShot, and confirm. (Right-click → Open no longer bypasses this on current macOS.)
4. After the welcome screen, click **Request Access** in the main window and allow **Screen Recording**, or turn on SimpleScreenShot in **System Settings → Privacy & Security → Screen & System Audio Recording**. Choose **Quit & Reopen** if macOS asks.
5. **Updating:** quit the old version first (its menu bar icon → **Quit SimpleScreenShot**); if it is still running, the new version offers to quit it. Each release is signed separately, so macOS may treat the update as a new app: if SimpleScreenShot already looks turned on under Screen & System Audio Recording but the app still asks for permission, select it, remove it with **−**, add it again with **+** (Applications → SimpleScreenShot), and reopen the app.

## Screenshots

<p align="center">
  <img src="docs/screenshots/main-window.png" alt="Main window: capture tiles including All Displays, the display arrangement, the library and an All Displays capture" width="720"><br>
  <img src="docs/screenshots/03-history.png" alt="Screenshot and clipboard history settings" width="720">
</p>

## Features

- **Capture modes:** drag a region (even across displays), pick a window, capture the display under the pointer, or capture **all displays at once** in one image laid out like your real monitor arrangement. Choose only some displays under **Displays**. Retina and mixed-resolution setups are supported.
- **Lightshot-style selection:** dim overlay, live pixel dimensions, move and resize handles, arrow-key nudging, Escape to cancel. The overlay never appears in the image.
- **Annotation tools:** arrow, line, rectangle, ellipse, pencil, highlighter, text, blur, pixelate, eraser and crop. Annotations stay editable (move, resize, delete) until you export.
- **Undo and redo** for every edit (⌘Z, ⇧⌘Z).
- **Text recognition (OCR):** click the text icon in the capture toolbar while selecting a region, or in the editor's tools row for any screenshot, including older ones from History. The text found appears in a panel below the tools, ready to read, edit and copy. It runs on your Mac with Apple's Vision framework.
- **Color picker:** the eyedropper in the capture toolbar and the editor samples any pixel on screen, makes it your annotation color and copies its hex value (for example `#FF3B30`).
- **Copy and save:** ⌘C copies the selection with its annotations. Save as PNG, JPEG or PDF with a timestamped filename in a folder you choose.
- **Screenshot history:** thumbnail gallery with search and Finder-style multi-select (⌘-click, ⇧-click, ⌘A). Open a screenshot in the editor, or copy, save copies to a folder, show in Finder or delete several at once.
- **Clipboard history:** a persistent, searchable, sortable list of what you copy, with its own shortcut. Select several items to copy them back together, combine their text, or delete them.
- **Menu bar app** with global shortcuts you configure yourself, plus Apple Shortcuts actions.
- **Light and dark mode**, keyboard navigation and accessibility labels.

## Using it

### Capture a region

1. Start a capture from the menu bar icon, the main window, or your shortcut.
2. Drag over the area you want. Move or resize it with the mouse or the arrow keys (⌥-arrow resizes, ⇧ takes larger steps).
3. Use the toolbar next to the selection to annotate, or press **Return** to copy it right away.
4. Press **Return** or click **Copy & Close** to copy the selection, with its annotations, and close it, ready to paste. **⌘C** or **Copy** copies it and keeps the selection open. To open the editor or a save dialog instead, change **Return in a region selection** in **Settings → Capture**. **Esc** or **Cancel** closes the selection without capturing.

The overlay appears at once on every display, and the screen freezes a moment later, so the image shows the moment you started. A region can stretch from one display onto others, like ⇧⌘4; it is captured as one image laid out like your displays. The annotation tools work across displays too: an arrow or a box can run from one display onto the next.

### Capture all displays

1. Click **All Displays** in the main window or the menu bar, or assign it a shortcut in **Settings → Shortcuts**. (It appears when two or more displays are connected.)
2. Every connected display is captured at the same moment and combined into one image that keeps their real arrangement (as set in macOS **System Settings → Displays**). Gaps between displays of different sizes stay transparent in PNG; JPEG fills them with white.
3. To capture only some displays, click displays in the small arrangement map under **Displays** in the main window to include or leave them out, then click **Capture N Displays**. Your choice is remembered.

The highlighted tile in the main window is your default capture mode: press **Return** to use it, and change it in **Settings → General**.

### Shortcuts

1. Open **Settings → Shortcuts** and click the recorder next to an action.
2. Press the key combination you want. Combinations already used by macOS are rejected.
3. Keep the app running for global shortcuts to work, and turn on **Launch at login** in General so it starts after you sign in. Closing the window leaves the menu bar app running; **Quit** exits it fully.

Actions include Capture Region, Capture Full Screen, **Capture All Displays**, **Capture Front Window** (the front window of the app you are using; if it has none, the window list opens), **Full Screen to Clipboard** (always copies the display under the pointer), and **Open Clipboard History**. In Apple's **Shortcuts** app you can also add SimpleScreenShot's *Capture Region*, *Capture All Displays* and *Capture Screen to Clipboard* actions to launch the app from a key combination.

### Clipboard history

Clipboard history is on by default after the first-run guide, and recording starts only after you click **Get Started**. Open it from the main window or the menu bar to search, sort, preview, copy, delete or clear entries. ⌘-click or ⇧-click to select several items, then copy them back together, copy their combined text, or delete them (the Delete key works too). It is separate from screenshot history and can be switched off in Settings.

Copied passwords and other sensitive text can end up in this list. Items carrying the standard confidential or transient pasteboard markers are skipped, but not every app sets them. Files are stored as references, not copies.

## Privacy

- Screenshots are processed on your Mac and are never uploaded. There is no account, analytics or telemetry.
- **Sponsor banner:** the bottom of the main window shows a small ad, clearly labelled "Ad". The ads are bundled with the app: nothing is downloaded, they are the same for everyone (nothing about you is used), and the app doesn't track clicks. A click only opens the ad's link in your browser or mail app, where the advertiser's site may count the visit. The ⓘ button explains this and lets you report an ad. In the App Store version, a one-time **Supporter** purchase removes the ad bar. To sponsor the app, email admin@bluetext.in; selling and adding sponsors is described in [docs/SPONSORS.md](docs/SPONSORS.md).
- Screenshot history, clipboard history and settings are stored locally in Application Support and preferences. The history folders can be opened only by your user account, but they are not separately encrypted.
- When screenshot history is on, it keeps **original, unredacted captures**. Turn it off before capturing sensitive material. Deleting history removes only the app's own copies, never files you saved elsewhere.
- **Update check:** the app can check GitHub for a newer release about once a day. It asks `api.github.com` for the latest version number and, if that fails, reads where `github.com/bluetext-in/SimpleScreenShot/releases/latest` redirects. While GitHub can't be reached it tries again every hour. It sends no screenshots, clipboard content or personal data (GitHub sees your IP address, as with any web request). Nothing is downloaded or installed automatically; you are shown a link to the release page. Turn it off in **Settings → General**.

Privacy policy: https://bluetext.in/assets/nav/privacy

## Build from source

Open `SimpleScreenShot.xcodeproj` in Xcode 27.2, choose your signing team, and run the **SimpleScreenShot** scheme on **My Mac**. Command-line checks:

```sh
bash Tests/run.sh
```

They cover selection geometry, multi-display stitching (layout, seams, pixel placement), rendering, redaction, crop, undo and redo, export encodings, history, clipboard handling, shortcut conflicts and update-version logic. Run them from a logged-in session with a display, because the overlay checks open windows. Screen Recording permission, real multi-display capture, real global key delivery, save panels and launch at login need hands-on testing on a Mac.

To regenerate the app icon after changing its design: `swift Tools/MakeIcon.swift SimpleScreenShot/Assets.xcassets/AppIcon.appiconset`.

## Support the project

SimpleScreenShot is free. If it saves you time, you can support development:

- Ko-fi: https://ko-fi.com/bluetextin
- Razorpay: https://razorpay.me/@bluetext
- BlueTEXT support: https://bluetextin.stck.me
- UPI: Bluetext.in@UPI

## Contact

- Email: admin@bluetext.in or codeon@bluetext.in
- Website: https://bluetext.in
- GitHub: https://github.com/bluetext-in

## App Store details

- Bundle ID: `in.bluetext.app.simplescreenshot`
- Category: Productivity
- Copyright: Tulsiram Methre
- Marketing URL: https://bluetext.in/assets/nav/marketing

The ready-to-paste App Store text and a list of things that can cause rejection are in [docs/APP_STORE_LISTING.md](docs/APP_STORE_LISTING.md). App Store Connect also needs a public support URL (an email address alone is not accepted), an app-specific privacy policy section, screenshots, and an Apple Distribution archive. The App Store build (the `APPSTORE` flag, which `bash Tools/build_release.sh archive` sets) leaves out the update check, the donation links and the "Advertise here" ad, offers the StoreKit tip jar instead, and is built without outgoing network access.
