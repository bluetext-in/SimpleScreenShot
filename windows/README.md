# SimpleScreenShot for Windows

The Windows version of SimpleScreenShot: capture a region (even across displays), a window, one display or all
displays at once, annotate it on the spot, then copy or save it. Everything stays on your PC.

It is a native Windows app written in C# with **WinUI 3** (the Windows App SDK, the same UI framework as
current Windows 11 apps) and **Win2D** for drawing. It ships as a normal installer for direct download and as an
MSIX package for the Microsoft Store, which companies can also hand out through Intune Company Portal.

> **Status: first version (MVP), not yet tried on a real Windows PC.** The core logic is tested
> automatically (35 checks). The Windows parts were written on a Mac, where they can't be built, so the first
> builds on GitHub or in Visual Studio may need small fixes. See [What was tested](#what-was-tested).

## Features

- **Capture modes:** Region, Full Screen (the display under the pointer), All Displays (every display in one
  image laid out like your real arrangement; gaps stay transparent in PNG and turn white in JPEG) and Front
  Window (the window you were using; if there is none, you select a region instead). Full Screen to Clipboard
  copies straight away.
- **Region selection:** the screen freezes the moment you start; dim overlay with live pixel size; drag across
  displays; move and resize with the handles or the arrow keys (Shift = 10 px, Alt resizes); Esc cancels.
- **In-place annotation:** the toolbar next to the selection has the annotation tools, colors, stroke and text
  size, undo and redo. **Enter** copies the selection with its annotations and closes (or opens the editor, or
  asks where to save: Settings → Capture). **Ctrl+C** copies and keeps the selection open.
- **Editor:** arrow, line, box, oval, pen, marker (highlighter), text, blur, pixelate, eraser, crop, select
  (move, resize from the corner handle, Delete removes, double-click edits text), undo/redo (Ctrl+Z, Ctrl+Y),
  7 colors, stroke and text size. Copy (Ctrl+C), Save to your screenshots folder (Ctrl+S) or Save As PNG/JPEG
  (Ctrl+Shift+S).
- **Notification-area (tray) icon** with a menu for everything; closing the window keeps the app running.
- **Global shortcuts** you set yourself (Settings → Shortcuts). Defaults: Ctrl+Shift+1 region,
  Ctrl+Shift+2 full screen, Ctrl+Shift+3 all displays, Ctrl+Shift+4 front window.
- **Screenshot history** (thumbnail grid, search, Ctrl/Shift-click multi-select, open, copy, save copies,
  show in folder, delete) and **clipboard history** (search, sort, multi-select, copy back together, copy
  combined text, delete). Items that apps mark as private (password managers) are skipped.
- **Settings:** launch at login, default capture mode, what Enter does, annotation defaults, PNG/JPEG and
  quality, file names, folder, history limits, shortcuts, support links.
- **Ads and support:** a slim, labelled ad bar with bundled ads (BlueTEXT and "Advertise here"), About This Ad
  and Report This Ad; a Donate menu (Ko-fi, Razorpay, BlueTEXT Support, copy UPI ID `Bluetext.in@UPI`).
- **Privacy:** nothing leaves the PC. The optional update check (once a day, Settings → General) is the only
  network use: it asks GitHub for the latest release's version number and downloads nothing.

Not in this first version (the Mac app has them): text recognition (OCR), the screen color picker, PDF export,
zoom in the editor, and selecting several displays for "All Displays".

## Install (for users)

Windows 10 (version 1809 or later) or Windows 11, on x64 or ARM64 PCs.

1. Open the [latest release](https://github.com/bluetext-in/SimpleScreenShot/releases/latest).
2. Download `SimpleScreenShot-<version>-Windows-x64-Setup.exe` (or `-arm64-` for ARM PCs such as Surface
   Pro X or Snapdragon laptops) and run it. It installs for your account only, without administrator rights.
   A `...-Portable.zip` is there too: unzip it anywhere and run `SimpleScreenShot.exe`.
3. The installer isn't code-signed yet, so Windows SmartScreen may say "Windows protected your PC". Click
   **More info → Run anyway**. (See [Code signing](#code-signing) for removing this warning.)
4. SimpleScreenShot starts in the notification area next to the clock (click the `^` arrow if you don't see
   it; drag the icon onto the taskbar to keep it visible). Click it for the menu.

To update, run the new installer; it closes the running copy first. To uninstall: Windows Settings → Apps →
Installed apps → SimpleScreenShot → Uninstall. Your history and settings stay in
`%LOCALAPPDATA%\BlueTEXT\SimpleScreenShot` (delete that folder to remove them).

## Build and run on Windows (for developers)

You need the **.NET 10 SDK** (https://dotnet.microsoft.com/download). For editing and debugging, install
**Visual Studio 2026 or 2022** (Community is free) with the **WinUI application development** workload
(in older installers: ".NET desktop development" with "Windows App SDK C# Templates").

Open a terminal (PowerShell) in the `windows` folder of the repository, then:

```powershell
dotnet run --project tests/SimpleScreenShot.Core.Tests -c Release
```

runs the core checks, and

```powershell
dotnet run --project src/SimpleScreenShot.App
```

builds and starts the app (it builds for x64; add `-p:Platform=ARM64` on an ARM PC). In Visual Studio, open
`SimpleScreenShot.Windows.slnx`, choose **x64** and the **SimpleScreenShot (Unpackaged)** profile, and press F5.

The folder you would ship (self-contained: users need nothing else installed):

```powershell
dotnet publish src/SimpleScreenShot.App -c Release -r win-x64 -p:Platform=x64 -o out/x64
```

The installer, from that folder, with [Inno Setup 6](https://jrsoftware.org/isinfo.php) installed:

```powershell
& "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" /DAppVersion=1.2.0 /DArch=x64 installer\SimpleScreenShot.iss
```

It is written to `windows\dist\`.

### What works on a Mac

WinUI apps only build on Windows. On a Mac with the .NET 10 SDK you can still run the core checks
(`dotnet run --project windows/tests/SimpleScreenShot.Core.Tests -c Release`), regenerate the icons (below),
and compile-check the whole app:

```bash
bash windows/tools/MacCompileCheck/check.sh
```

It builds the core and interop libraries and compiles the app's code against simplified stand-ins for the
WinUI and Win2D APIs (`WinUiStandIns.cs`), in both the normal and the Store variant. That catches most
mistakes before you push, but only the Windows build proves the code against the real APIs.

### Icons

`src/SimpleScreenShot.App/Assets` holds `AppIcon.ico` and the MSIX tile images. They are drawn by
`IconRenderer` in the core library, using the geometry and colors of `Tools/MakeIcon.swift` (Windows icons fill
more of the square and have no shadow). After changing the design, from the repository root:

```bash
dotnet run --project windows/tools/IconGen -c Release
```

## GitHub Actions build

`.github/workflows/windows.yml` runs on GitHub's Windows machines:

- **On every push** to `main` or `worktree-windows-app` that changes `windows/`, and on pull requests: core
  checks, then the x64 and ARM64 builds, installer, portable zip and MSIX. Download them from the
  repository's **Actions** tab → the run → **Artifacts**.
- **When a GitHub release is published** (for example by `bash Tools/release_all.sh … --release`): the same
  build, using the release tag as the version (tag `v1.3.0` → 1.3.0), and the Setup `.exe` and portable `.zip`
  for x64 and ARM64 are attached to that release automatically, next to the Mac DMG.
- You can also start it by hand: Actions → Windows → **Run workflow**.

The Windows app's update check only reports a release that has a Windows download attached, so Mac-only
releases don't bother Windows users.

## Releasing a new version

1. Make sure the Windows workflow is green on `main` for the commit you're releasing.
2. Publish the release as usual. If you use `Tools/release_all.sh … --release`, the workflow starts by itself
   when the release is published; otherwise create the release on GitHub with a tag like `v1.3.0`.
3. A few minutes later the Windows files appear on the release page. If the run failed, open it in the
   Actions tab, fix the problem, and use **Re-run jobs**.

`windows/Directory.Build.props` holds the version used for ordinary (non-release) builds. Release builds take
the version from the tag, which must look like `v1.2.3`.

The Windows App SDK and Win2D packages are referenced as `1.*` (newest 1.x) so the very first build finds
versions that work together. Once a build works, pin them in `SimpleScreenShot.App.csproj` to the versions
that build used (shown in its restore log), so later builds and Store updates don't change underneath you.

## Microsoft Store and company portals

### Microsoft Store

The Store version is the MSIX package built with `-p:StoreBuild=true`, which leaves out the GitHub update check
(the Store updates apps itself), the donation links and the "Advertise here" ad. The Store signs the
package, so no certificate is needed, and Windows shows no SmartScreen warning for Store apps.

1. Register as an app developer in [Partner Center](https://partner.microsoft.com/dashboard/registration)
   (check the current terms; Microsoft dropped the registration fee for individual developers in 2025).
2. Reserve the name **SimpleScreenShot**. Under **Product identity**, copy `Package/Identity/Name`,
   `Package/Identity/Publisher` and the publisher display name into
   `windows/src/SimpleScreenShot.App/Package.appxmanifest` (replace `BlueTEXT.SimpleScreenShot` and
   `CN=BlueTEXT`), commit and push.
3. Download the `SimpleScreenShot-Windows-x64` artifact from the workflow run and take the `.msixupload` file
   from its `msix` folder (the ARM64 artifact has its own; you can upload both).
4. In Partner Center, create a submission: upload the package(s), and fill in the listing (the text in
   `docs/APP_STORE_LISTING.md` works with "Mac" changed to "PC"), screenshots, privacy policy URL
   (https://bluetext.in/assets/nav/privacy, which needs the same app-specific section the Mac listing
   mentions), and age rating. The package uses the `runFullTrust` capability; explain that it's a desktop app
   that captures the screen and registers global shortcuts.
5. Ads: Microsoft Store policies allow in-app ads; keep them clearly labelled. Donation links and selling
   "Supporter" (ad removal) would need Store add-ons; the Store build simply has neither for now.

To build the Store package yourself on Windows (if `dotnet build` can't package it, run the same command
with `msbuild -restore` from a Visual Studio Developer PowerShell instead):

```powershell
dotnet build src/SimpleScreenShot.App -c Release -p:Platform=x64 -p:WindowsPackageType=MSIX -p:WindowsAppSDKSelfContained=false -p:StoreBuild=true -p:GenerateAppxPackageOnBuild=true -p:AppxPackageSigningEnabled=false -p:UapAppxPackageBuildMode=StoreUpload
```

The package includes .NET itself (the Store has no shared .NET 10 package); the Windows App SDK runtime is
installed by the Store as a dependency.

### Company Portal (Microsoft Intune)

- **Easiest, once the app is in the Store:** IT adds it in Intune as a **Microsoft Store app (new)**, and it
  appears in Company Portal and updates through the Store.
- **Without the Store:** IT can wrap the Setup `.exe` as a Win32 app (Microsoft Win32 Content Prep Tool →
  `.intunewin`) with install command
  `SimpleScreenShot-1.2.0-Windows-x64-Setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART` and install behavior
  **User** (it installs per user). Or they deploy the MSIX as a line-of-business app after signing it with a
  certificate their PCs trust.

## Code signing

The direct-download installer is unsigned for now, so SmartScreen warns the first time people run it (the
warning fades as more people download the same file). To remove it, sign the `.exe` files and the installer
with a code-signing certificate: Microsoft's **Azure Trusted Signing** (a monthly subscription; check whether
it is available for individuals in India) or a certificate from a certificate authority. The Store version is
signed by Microsoft and needs none of this.

## Ads and sponsors

The ads live in `src/SimpleScreenShot.Core/Support/SponsoredAd.cs`. To add a sponsor (see `docs/SPONSORS.md`
for selling the slot):

1. Optional logo: add a PNG of about 32 × 32 px to `src/SimpleScreenShot.App/Assets/Sponsors/`.
2. Add an entry like `BlueText` in `SponsoredAd.cs` (id, title, one short line, a Segoe Fluent Icons glyph
   used when there is no logo, link, "Opens example.com", and the logo's file name), and put it in `All`.
3. Push; the workflow builds it. Remove the ad again in the first release after the sponsorship ends.

## Privacy

- Screenshots and both histories stay on the PC, in `%LOCALAPPDATA%\BlueTEXT\SimpleScreenShot` (the Store
  version keeps them in its own package folder). There is no account, analytics or telemetry.
- Screenshot history keeps the original captures, without annotations or blur. Turn it off before capturing
  sensitive material.
- Clipboard history can contain copied passwords; content that apps mark as private is skipped. Files are
  stored as paths, not copies.
- The bundled ads are the same for everyone and clicks aren't tracked; a click only opens the link.
- The update check sends an ordinary HTTPS request to `api.github.com` with the app's version as its user agent,
  and nothing else.

## Project layout

```
windows/
  SimpleScreenShot.Windows.slnx       Visual Studio solution
  Directory.Build.props               version and shared settings
  src/SimpleScreenShot.Core/          plain .NET, no Windows APIs: images (PNG, clipboard bitmaps, blur,
                                      pixelate, icon), annotations and undo, region selection geometry,
                                      settings, histories, shortcuts, ads, update check
  src/SimpleScreenShot.Platform/      Win32 interop: screen capture, clipboard, tray icon and menu, global
                                      shortcuts, front-window tracking, launch at login, single instance
  src/SimpleScreenShot.App/           the WinUI 3 app: AppController (tray, shortcuts, capture flow),
                                      OverlayWindow (region selection), EditorWindow, MainWindow and its
                                      pages, Win2D drawing; App.xaml is the only XAML
  tests/SimpleScreenShot.Core.Tests/  checks for the core library (a console program, no test framework)
  tools/IconGen/                      draws the icon set
  tools/MacCompileCheck/              compile-checks the app on a Mac against WinUI stand-ins
  installer/SimpleScreenShot.iss      Inno Setup script
.github/workflows/windows.yml         the GitHub Actions build
```

## What was tested

- **Tested (on macOS):** the core library builds without warnings and its 35 checks pass: PNG and clipboard
  bitmap encoding, blur and pixelation, the icon, annotation drawing rules (arrow heads, highlighter), undo,
  redo and crop, select/move/resize/erase/text interactions, region selection (moving, resizing, nudging,
  spanning displays, toolbar and label placement), display layout, shortcuts parsing and validation, settings
  (including damaged files), screenshot and clipboard history, update-version logic, ad rotation and file
  names. The Win32 interop library compiles. The app's code compiles against the WinUI/Win2D stand-ins in
  both variants (`tools/MacCompileCheck/check.sh`). Project files, manifests, the solution and the workflow
  are well-formed.
- **Not tested yet:** everything that needs Windows: building the WinUI app, the installer and the MSIX,
  screen capture, the overlay on one or several displays (including mixed scaling), drawing, the clipboard,
  the tray icon, global shortcuts, launch at login, the update check against GitHub, and the Store
  submission. Try these on a Windows PC first, ideally with two displays at different scaling.
