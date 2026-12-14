# SimpleScreenShot

SimpleScreenShot is an offline macOS screenshot utility. It requires macOS 27.2 or later.

## Capture and edit

Run the app from Xcode and grant Screen Recording access when requested. If macOS asks you to restart the app, quit and reopen it. The capture controls can capture the display under the pointer, a chosen display, an application window, or a region.

For a region, drag on a display, then move or resize the selection. Arrow keys move it; Option-arrow resizes it, and Shift uses larger steps. Click Capture or press Return; press Escape to cancel. A region is confined to one display. The screen is captured before the selection overlay appears, so the overlay is not in the image.

After selecting a region, use the nearby annotation toolbar or capture immediately. Press Command-C or click Copy to copy the selection, including any annotations. The toolbar's tool and style rows scroll horizontally on narrow displays. Choosing a tool locks the region while you annotate it. The dedicated editor can also be reopened from the main window. Select an annotation to move it; drag its lower-right handle to resize it. Double-click text to edit it. Delete removes the selected annotation. Crop, blur, pixelation, and other annotations can be undone and redone. In the dedicated editor, use the zoom buttons and scroll to pan.

Copy and Save render the current crop and annotations. Save supports PNG, JPEG, and PDF. Settings provide capture behavior, annotation defaults, a default save folder and format, and other preferences. Global shortcuts are disabled by default; assign them in Settings. Shortcuts used by macOS are rejected, but other applications may also receive the same shortcut.

Rendering a large capture, including the first render of a blur or pixelation region, can briefly pause the interface. Encoding and saving run in the background.

## Shortcuts

1. Open SimpleScreenShot and click **Settings**, then **Shortcuts**.
2. Click the recorder beside the action you want and press your preferred key combination. The **Full Screen to Clipboard** action copies the display under the pointer regardless of the normal after-capture setting; **Open Clipboard History** opens the clipboard list.
3. Keep SimpleScreenShot running for these shortcuts to work. Enable **Launch at login** in General if you want it available after signing in. Closing the main window leaves the menu-bar app running; choosing Quit fully exits it.

To try a shortcut that launches the app if it is closed, first run SimpleScreenShot once, then open Apple's **Shortcuts** app. Create a shortcut, search for SimpleScreenShot's **Capture Region** or **Capture Screen to Clipboard** action and add it. In the shortcut's details, assign a keyboard shortcut. macOS must discover the installed app and its actions; this workflow and actual keyboard delivery still require interactive validation.

## Privacy and history

Capture and editing are local; the app does not upload screenshots. When history is enabled, it stores **original, unredacted captures** in the app's local Application Support folder. Disable history before capturing sensitive material if you do not want those originals retained. Deleting history removes only app-managed copies, not files saved elsewhere. The history limit is applied when a capture is added.

Clipboard history is separate and selected by default in the first-run guide. Recording starts only after you continue; turn off the guide's toggle if you do not want copied content saved. Existing explicit preferences are preserved. Open **Clipboard** in the main window or **Open Clipboard History** in the menu bar to search, sort, preview, copy, delete individual entries, or clear the list. You can change recording in Settings or the clipboard window. Saved entries are kept until deleted, even after recording is turned off. App-managed files use restrictive local file permissions but are not separately encrypted.

Clipboard recording can retain passwords and other sensitive information. Items marked with standard confidential, transient, or automatically generated pasteboard markers are skipped, but not every app marks sensitive copies. Common text, image, URL, file URL, RTF, HTML and PDF representations are supported; unsupported representations can be lost when copying an item back. Items with no supported representation or whose supported representations total over 128 MB are skipped and reported in the history window. File entries save references, not copies of file contents. Monitoring occurs approximately once per second while the app runs, so rapid copies or copies made while it is closed can be missed.

## Build and checks

Open the existing Xcode project with Xcode 27.2, select a signing team if necessary, and build the macOS scheme. Run the focused non-interactive checks with:

```sh
bash Tests/run.sh
```

The checks cover the selection overlay, rendering, redaction, crop, undo/redo, export encoding, isolated clipboard output and history, persistence, privacy-marker filtering, and shortcut registration and conflict detection. Screen Recording permission, multi-display capture, actual global key delivery, Shortcuts app launch, save panels, the system clipboard, launch at login, and the UI still require interactive testing on macOS.

## App Store preparation

An original app icon is included. Publishing still requires the owner's Apple Developer account and signing team, App Store Connect listing and contact information, a privacy policy and privacy disclosures, screenshots, distribution signing, and an archive tested on the intended macOS versions. No publisher identity or contact details have been invented.

### Supplied publishing details

- Copyright: Tulsiram Methre
- Support email: admin@bluetext.in
- Support phone: +91-9989301354
- Privacy policy: https://bluetext.in/assets/nav/privacy
- Marketing URL: https://bluetext.in/assets/nav/marketing
- Bundle ID: in.bluetext.app.simplescreenshot
- Apple Team ID: 56C4P2HSX5
- Category: Productivity

The privacy and marketing URLs were reachable in a non-interactive HTTP check. App Store Connect still requires a public support webpage or a valid support URL; the supplied support email and phone are included in the app but do not replace Apple's Support URL field.

## Support BlueTEXT

- Ko-fi: https://ko-fi.com/bluetextin
- Razorpay: https://razorpay.me/@bluetext
- BlueTEXT support: https://bluetextin.stck.me
- GitHub: https://github.com/bluetext-in
- Email: codeon@bluetext.in
- UPI: Bluetext.in@UPI

The Patreon URL provided for this project returned 404 and is not advertised. The supplied Buy Me a Coffee URL returned HTTP 403 during automated verification, so it is not listed until confirmed working by the publisher.
