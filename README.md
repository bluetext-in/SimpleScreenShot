# SimpleScreenShot

A fast, native macOS screenshot app in the spirit of Lightshot. Capture a region, a window or a whole display, annotate it on the spot, then copy or save it. Your screenshots stay on your Mac.

**Requires** macOS 27.2 or later on Apple Silicon.

## Download

1. Open the [latest release](https://github.com/bluetext-in/SimpleScreenShot/releases/latest).
2. Download `SimpleScreenShot-<version>-macOS-arm64.dmg`, open it, and drag **SimpleScreenShot** into **Applications**.
3. The release is ad-hoc signed and not notarized. On first launch, right-click the app and choose **Open**.
4. When asked, grant **Screen Recording** access in System Settings → Privacy & Security. Quit and reopen the app if macOS asks you to.

## Screenshots

<p align="center">
  <img src="docs/screenshots/01-capture.png" alt="Capture a region, window or display" width="720"><br>
  <img src="docs/screenshots/02-shortcuts.png" alt="Custom global shortcuts" width="720"><br>
  <img src="docs/screenshots/03-history.png" alt="Screenshot and clipboard history settings" width="720">
</p>

## Features

- **Capture modes:** drag a region, a full display, a single window, or a chosen display; multiple monitors and Retina displays are supported.
- **Lightshot-style selection:** dim overlay, live pixel dimensions, move and resize handles, arrow-key nudging, Escape to cancel. The overlay never appears in the image.
- **Annotation tools:** arrow, line, rectangle, ellipse, pencil, highlighter, text, blur, pixelate, eraser and crop. Annotations stay editable (move, resize, delete) until you export.
- **Undo and redo** for every edit (⌘Z, ⇧⌘Z).
- **Text recognition (OCR):** click the text icon in the capture toolbar while selecting a region, or in the editor's tools row for any screenshot, including older ones from History. The text found appears in a panel below the tools, ready to read, edit and copy. It runs on your Mac with Apple's Vision framework.
- **Color picker:** the eyedropper in the capture toolbar and the editor samples any pixel on screen, makes it your annotation color and copies its hex value (for example `#FF3B30`).
- **Copy and save:** ⌘C copies the selection with its annotations. Save as PNG, JPEG or PDF with a timestamped filename in a folder you choose.
- **Screenshot history:** thumbnail gallery with search, preview, copy, reveal in Finder, and delete.
- **Clipboard history:** a persistent, searchable, sortable list of what you copy, with its own shortcut.
- **Menu bar app** with global shortcuts you configure yourself, plus Apple Shortcuts actions.
- **Light and dark mode**, keyboard navigation and accessibility labels.

## Using it

### Capture a region

1. Start a capture from the menu bar icon, the main window, or your shortcut.
2. Drag over the area you want. Move or resize it with the mouse or the arrow keys (⌥-arrow resizes, ⇧ takes larger steps).
3. Use the toolbar next to the selection to annotate, or press **Return** to capture right away.
4. Press **⌘C** or click **Copy** to put the result on the clipboard, or **Save** to write a file. **Esc** cancels.

A region stays within one display. The screen is captured before the overlay appears.

### Shortcuts

1. Open **Settings → Shortcuts** and click the recorder next to an action.
2. Press the key combination you want. Combinations already used by macOS are rejected.
3. Keep the app running for global shortcuts to work, and turn on **Launch at login** in General so it starts after you sign in. Closing the window leaves the menu bar app running; **Quit** exits it fully.

Actions include Capture Region, Capture Full Screen, Capture Window, **Full Screen to Clipboard** (always copies the display under the pointer), and **Open Clipboard History**. In Apple's **Shortcuts** app you can also add SimpleScreenShot's *Capture Region* and *Capture Screen to Clipboard* actions to launch the app from a key combination.

### Clipboard history

Clipboard history is on by default after the first-run guide, and recording starts only after you click **Get Started**. Open it from the main window or the menu bar to search, sort, preview, copy, delete or clear entries. It is separate from screenshot history and can be switched off in Settings.

Copied passwords and other sensitive text can end up in this list. Items carrying the standard confidential or transient pasteboard markers are skipped, but not every app sets them. Files are stored as references, not copies.

## Privacy

- Screenshots are processed on your Mac and are never uploaded. There is no account, analytics, telemetry or advertising.
- Screenshot history, clipboard history and settings are stored locally in Application Support and preferences. App-managed files use restrictive permissions but are not separately encrypted.
- When screenshot history is on, it keeps **original, unredacted captures**. Turn it off before capturing sensitive material. Deleting history removes only the app's own copies, never files you saved elsewhere.
- **Update check:** the app can check GitHub for a newer release once a day. It makes a single request to `api.github.com` to read the latest version number, and sends no screenshots, clipboard content or personal data (GitHub sees your IP address, as with any web request). Nothing is downloaded or installed automatically; you are shown a link to the release page. Turn it off in **Settings → General**.

Privacy policy: https://bluetext.in/assets/nav/privacy

## Build from source

Open `SimpleScreenShot.xcodeproj` in Xcode 27.2, choose your signing team, and run the **SimpleScreenShot** scheme on **My Mac**. Command-line checks:

```sh
bash Tests/run.sh
```

They cover selection geometry, rendering, redaction, crop, undo and redo, export encodings, history, clipboard handling, shortcut conflicts and update-version logic. Screen Recording permission, multi-display capture, real global key delivery, save panels and launch at login need hands-on testing on a Mac.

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

The ready-to-paste App Store text and a list of things that can cause rejection are in [docs/APP_STORE_LISTING.md](docs/APP_STORE_LISTING.md). App Store Connect also needs a public support URL (an email address alone is not accepted), an app-specific privacy policy section, screenshots, and an Apple Distribution archive. Note that the update check is meant for direct downloads; Mac App Store apps are updated by the App Store, so disable or remove the check in an App Store build.
