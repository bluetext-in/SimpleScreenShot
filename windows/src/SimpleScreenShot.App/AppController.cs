using System.Reflection;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using SimpleScreenShot.Core;
using SimpleScreenShot.Platform;
using Windows.ApplicationModel;
using Windows.Storage.Pickers;

namespace SimpleScreenShot;

/// <summary>Where a capture was started from (decides how long to wait for menus and windows to get out of the way).</summary>
internal enum CaptureOrigin { Hotkey, TrayMenu, MainWindow }

internal sealed record CapturedImage(PixelBuffer Image, string Source, DateTimeOffset Time);

/// <summary>
/// The app's hub: settings, histories, tray icon, global shortcuts and the capture workflow. One instance,
/// created at launch, living on the UI thread.
/// </summary>
internal sealed class AppController
{
    /// <summary>True in the Microsoft Store build (built with -p:StoreBuild=true).</summary>
    public static bool IsStoreBuild =>
#if STORE
        true;
#else
        false;
#endif

    private readonly HashSet<Window> _openWindows = [];
    private readonly HttpClient _http = new() { Timeout = TimeSpan.FromSeconds(20) };
    private DispatcherQueueTimer? _clipboardTimer;
    private DispatcherQueueTimer? _updateTimer;
    private DispatcherQueueTimer? _settingsTimer;
    private OverlayWindow? _overlay;
    private bool _capturing;
    private bool _listeningToClipboard;
    private bool _quitting;

    public static AppController Current { get; private set; } = null!;

    private AppController()
    {
        Dispatcher = DispatcherQueue.GetForCurrentThread();
        SettingsStore = new SettingsStore(AppPaths.SettingsFile);
        Settings = SettingsStore.Load();
        History = new ScreenshotHistory(AppPaths.HistoryFolder);
        Clipboard = new ClipboardHistory(AppPaths.ClipboardFolder);
        MessageWindow = new MessageWindow();
        Hotkeys = new HotkeyRegistry(MessageWindow);
        Foreground = new ForegroundWindowTracker();
        Tray = new TrayIcon(MessageWindow, "SimpleScreenShot");
        var version = typeof(AppController).Assembly.GetName().Version ?? new Version(1, 0, 0);
        Version = $"{version.Major}.{version.Minor}.{Math.Max(0, version.Build)}";
        MainWindow = new MainWindow(this);
    }

    public DispatcherQueue Dispatcher { get; }
    public SettingsStore SettingsStore { get; }
    public AppSettings Settings { get; }
    public ScreenshotHistory History { get; }
    public ClipboardHistory Clipboard { get; }
    public MessageWindow MessageWindow { get; }
    public HotkeyRegistry Hotkeys { get; }
    public ForegroundWindowTracker Foreground { get; }
    public TrayIcon Tray { get; }
    public MainWindow MainWindow { get; }
    public string Version { get; }
    public CapturedImage? LastCapture { get; private set; }

    /// <summary>The latest status from clipboard history (for example a skipped private item).</summary>
    public string? ClipboardStatus { get; private set; }

    public event Action? LastCaptureChanged;
    public event Action? UpdateStateChanged;
    public event Action? HotkeysChanged;

    public bool UpdateAvailable =>
        !IsStoreBuild && Settings.LatestKnownVersion is { } latest && VersionComparer.IsNewer(latest, Version);

    public static void Start(bool background)
    {
        Current = new AppController();
        Current.Initialize(background);
    }

    private void Initialize(bool background)
    {
        if (SettingsStore.LoadProblem is { } problem) ErrorLog.Write(new InvalidDataException(problem));
        Hotkeys.Pressed += action => Dispatcher.TryEnqueue(() => OnHotkey(action));
        ApplyHotkeys();
        MessageWindow.TrayEvent += (trayEvent, x, y) =>
        {
            if (TrayIcon.IsMenuEvent(trayEvent)) ShowTrayMenu(x, y);
        };
        MessageWindow.ShowMainWindowRequested += () => Dispatcher.TryEnqueue(() => MainWindow.ShowPage(null));
        MessageWindow.ClipboardChanged += OnClipboardChanged;

        _clipboardTimer = Dispatcher.CreateTimer();
        _clipboardTimer.Interval = TimeSpan.FromMilliseconds(150);
        _clipboardTimer.IsRepeating = false;
        _clipboardTimer.Tick += (_, _) => ReadClipboard();
        UpdateClipboardListening();

        _settingsTimer = Dispatcher.CreateTimer();
        _settingsTimer.Interval = TimeSpan.FromMilliseconds(600);
        _settingsTimer.IsRepeating = false;
        _settingsTimer.Tick += (_, _) => SaveSettingsNow();

        if (!IsStoreBuild)
        {
            _updateTimer = Dispatcher.CreateTimer();
            _updateTimer.Interval = TimeSpan.FromMinutes(60);
            _updateTimer.IsRepeating = true;
            _updateTimer.Tick += (_, _) => _ = CheckForUpdatesAsync(force: false);
            _updateTimer.Start();
            // First check shortly after launch, not during it.
            var first = Dispatcher.CreateTimer();
            first.Interval = TimeSpan.FromSeconds(15);
            first.IsRepeating = false;
            first.Tick += (_, _) => _ = CheckForUpdatesAsync(force: false);
            first.Start();
            _firstUpdateTimer = first;
        }

        if (!background || !Settings.OnboardingCompleted) MainWindow.ShowPage(null);
    }

    private DispatcherQueueTimer? _firstUpdateTimer;

    // ---------- Settings ----------

    /// <summary>Saves settings soon (several quick changes are written once).</summary>
    public void SaveSettings()
    {
        if (_settingsTimer is null) { SaveSettingsNow(); return; }
        _settingsTimer.Stop();
        _settingsTimer.Start();
    }

    public void SaveSettingsNow()
    {
        try
        {
            SettingsStore.Save(Settings);
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
        }
    }

    /// <summary>Remembers the color, stroke and text size as defaults for new screenshots, as the Mac app does.</summary>
    public void RememberAnnotationStyle(AnnotationDocument document)
    {
        Settings.AnnotationColor = document.Color.ToHex();
        Settings.AnnotationThickness = document.Thickness;
        Settings.AnnotationFontSize = document.FontSize;
        SaveSettings();
    }

    // ---------- Shortcuts ----------

    public void ApplyHotkeys()
    {
        Hotkeys.Apply(Settings);
        var region = Settings.HotkeyFor(HotkeyAction.Region);
        Tray.SetTooltip(region is { } hotkey && Hotkeys.Registered.ContainsKey(HotkeyAction.Region)
            ? $"SimpleScreenShot – {hotkey} to capture a region"
            : "SimpleScreenShot");
        HotkeysChanged?.Invoke();
    }

    /// <summary>Stops all shortcuts while a new one is being recorded.</summary>
    public void SuspendHotkeys() => Hotkeys.UnregisterAll();

    public void ResumeHotkeys() => ApplyHotkeys();

    /// <summary>Sets (or clears, with null) a shortcut. Returns why it can't be used, or null on success.</summary>
    public string? SetHotkey(HotkeyAction action, Hotkey? hotkey)
    {
        string? problem = null;
        if (hotkey is { } value)
        {
            problem = value.Problem();
            foreach (var other in HotkeyActions.All)
            {
                if (problem is null && other != action && Settings.HotkeyFor(other) == value) problem = $"Already used for {other.Title()}.";
            }
            if (problem is null && !Hotkeys.TryRegister(action, value, out var registerProblem)) problem = registerProblem;
            if (problem is null)
            {
                Settings.Hotkeys[action] = value.ToString();
                SaveSettings();
            }
        }
        else
        {
            Settings.Hotkeys[action] = "";
            SaveSettings();
        }
        // Always re-register everything: recording a shortcut suspends them all.
        ApplyHotkeys();
        return problem;
    }

    private void OnHotkey(HotkeyAction action)
    {
        switch (action)
        {
            case HotkeyAction.Region: Capture(CaptureMode.Region, CaptureOrigin.Hotkey); break;
            case HotkeyAction.FullScreen: Capture(CaptureMode.FullScreen, CaptureOrigin.Hotkey); break;
            case HotkeyAction.AllDisplays: Capture(CaptureMode.AllDisplays, CaptureOrigin.Hotkey); break;
            case HotkeyAction.Window: Capture(CaptureMode.Window, CaptureOrigin.Hotkey); break;
            case HotkeyAction.FullScreenToClipboard: _ = FullScreenToClipboardAsync(); break;
            case HotkeyAction.ClipboardHistory: MainWindow.ShowPage(MainWindow.ClipboardPageKey); break;
        }
    }

    // ---------- Tray ----------

    private string MenuText(string title, HotkeyAction action) =>
        Hotkeys.Registered.TryGetValue(action, out var hotkey) ? $"{title}\t{hotkey}" : title;

    private void ShowTrayMenu(int x, int y)
    {
        var items = new List<TrayMenuItem>
        {
            new(MenuText("Capture Region", HotkeyAction.Region), 1),
            new(MenuText("Capture Full Screen", HotkeyAction.FullScreen), 2),
        };
        if (ScreenCapture.GetLayout().Count > 1) items.Add(new(MenuText("Capture All Displays", HotkeyAction.AllDisplays), 3));
        items.Add(new(MenuText("Capture Front Window", HotkeyAction.Window), 4));
        items.Add(new(MenuText("Full Screen to Clipboard", HotkeyAction.FullScreenToClipboard), 5));
        items.Add(TrayMenuItem.Separator);
        items.Add(new("Screenshot History", 10));
        items.Add(new(MenuText("Clipboard History", HotkeyAction.ClipboardHistory), 11));
        items.Add(new("Open SimpleScreenShot", 12, IsDefault: true));
        items.Add(new("Settings", 13));
        if (!IsStoreBuild)
        {
            items.Add(TrayMenuItem.Separator);
            items.Add(new("Donate", Children:
            [
                new("Ko-fi…", 20),
                new("Razorpay (UPI, cards)…", 21),
                new("BlueTEXT Support…", 22),
                new($"Copy UPI ID ({SupportLinks.Upi})", 23),
            ]));
            items.Add(new(UpdateAvailable ? $"Update Available: {Settings.LatestKnownVersion}…" : "Check for Updates", 30));
        }
        items.Add(TrayMenuItem.Separator);
        items.Add(new("Quit SimpleScreenShot", 99));

        if (TrayMenu.Show(MessageWindow, x, y, items) is { } id)
            Dispatcher.TryEnqueue(() => OnTrayCommand(id));
    }

    private void OnTrayCommand(int id)
    {
        switch (id)
        {
            case 1: Capture(CaptureMode.Region, CaptureOrigin.TrayMenu); break;
            case 2: Capture(CaptureMode.FullScreen, CaptureOrigin.TrayMenu); break;
            case 3: Capture(CaptureMode.AllDisplays, CaptureOrigin.TrayMenu); break;
            case 4: Capture(CaptureMode.Window, CaptureOrigin.TrayMenu); break;
            case 5: _ = FullScreenToClipboardAsync(); break;
            case 10: MainWindow.ShowPage(MainWindow.HistoryPageKey); break;
            case 11: MainWindow.ShowPage(MainWindow.ClipboardPageKey); break;
            case 12: MainWindow.ShowPage(null); break;
            case 13: MainWindow.ShowPage(MainWindow.SettingsPageKey); break;
            case 20: OpenLink(SupportLinks.KoFi); break;
            case 21: OpenLink(SupportLinks.Razorpay); break;
            case 22: OpenLink(SupportLinks.BlueTextSupport); break;
            case 23: CopyText(SupportLinks.Upi); break;
            case 30:
                if (UpdateAvailable) OpenLink(Settings.LatestReleaseUrl ?? SupportLinks.Releases);
                else
                {
                    MainWindow.ShowPage(MainWindow.SettingsPageKey);
                    _ = CheckForUpdatesAsync(force: true);
                }
                break;
            case 99: Quit(); break;
        }
    }

    // ---------- Capturing ----------

    /// <summary>Starts a capture. Our own windows are hidden first so they don't appear in it.</summary>
    public async void Capture(CaptureMode mode, CaptureOrigin origin)
    {
        if (_overlay is not null)
        {
            WindowTools.BringToFront(WinRT.Interop.WindowNative.GetWindowHandle(_overlay));
            return;
        }
        if (_capturing) return;
        _capturing = true;
        bool restoreMain = false;
        try
        {
            // The front window must be found before our own windows move.
            IntPtr frontWindow = mode == CaptureMode.Window ? Foreground.FrontWindow() : IntPtr.Zero;
            restoreMain = MainWindow.HideForCapture();
            int delay = origin switch
            {
                CaptureOrigin.TrayMenu => 250,     // the menu fades out
                CaptureOrigin.MainWindow => 300,   // the window fades out
                _ => restoreMain ? 250 : 0,
            };
            if (delay > 0) await Task.Delay(delay);

            var layout = ScreenCapture.GetLayout();
            switch (mode)
            {
                case CaptureMode.Region:
                    StartRegion(layout, restoreMain);
                    restoreMain = false; // the overlay restores the window when it closes
                    return;
                case CaptureMode.FullScreen:
                    await FinishCaptureAsync(ScreenCapture.CaptureMonitor(ScreenCapture.MonitorUnderCursor(layout)), "Full Screen", restoreMain);
                    restoreMain = false;
                    return;
                case CaptureMode.AllDisplays:
                    await FinishCaptureAsync(ScreenCapture.CaptureAllDisplays(layout), "All Displays", restoreMain);
                    restoreMain = false;
                    return;
                case CaptureMode.Window:
                    var image = frontWindow == IntPtr.Zero ? null : ScreenCapture.CaptureWindow(frontWindow, layout);
                    if (image is null)
                    {
                        // No window to capture: select it as a region instead.
                        StartRegion(layout, restoreMain);
                        restoreMain = false;
                        return;
                    }
                    await FinishCaptureAsync(image, "Window", restoreMain);
                    restoreMain = false;
                    return;
            }
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
            MainWindow.ShowMessage("The capture failed", ex.Message, isError: true);
        }
        finally
        {
            _capturing = false;
            if (restoreMain) MainWindow.ShowAfterCapture();
        }
    }

    private void StartRegion(DesktopLayout layout, bool restoreMain)
    {
        // Win2D can't hold images larger than the graphics card's limit (usually 16384 pixels per side).
        int limit = 16384;
        try { limit = Microsoft.Graphics.Canvas.CanvasDevice.GetSharedDevice().MaximumBitmapSizeInPixels; }
        catch (Exception ex) { ErrorLog.Write(ex); }
        if (layout.VirtualBounds.Width > limit || layout.VirtualBounds.Height > limit)
            layout = new DesktopLayout([ScreenCapture.MonitorUnderCursor(layout)]);

        var image = ScreenCapture.CaptureAllDisplays(layout);
        var overlay = new OverlayWindow(this, image, layout);
        _overlay = overlay;
        overlay.Finished += () =>
        {
            _overlay = null;
            if (restoreMain && !_quitting) MainWindow.ShowAfterCapture();
        };
        overlay.Activate();
    }

    /// <summary>After a full-screen, all-displays or window capture: store it, then edit, copy or save it.</summary>
    private async Task FinishCaptureAsync(PixelBuffer image, string source, bool restoreMain)
    {
        AddToHistory(image, source);
        SetLastCapture(image, source);
        switch (Settings.AfterCapture)
        {
            case AfterCaptureBehavior.Copy:
                if (restoreMain) MainWindow.ShowAfterCapture();
                if (!CopyImage(image, out var problem)) MainWindow.ShowMessage("Could not copy", problem, isError: true);
                break;
            case AfterCaptureBehavior.Save:
                MainWindow.ShowAfterCapture();
                await SaveImageAsAsync(image, MainWindow.Hwnd);
                break;
            default:
                if (restoreMain) MainWindow.ShowAfterCapture();
                OpenEditor(image, null, null);
                break;
        }
    }

    private async Task FullScreenToClipboardAsync()
    {
        if (_capturing || _overlay is not null) return;
        _capturing = true;
        try
        {
            bool restore = MainWindow.HideForCapture();
            if (restore) await Task.Delay(250);
            var layout = ScreenCapture.GetLayout();
            var image = ScreenCapture.CaptureMonitor(ScreenCapture.MonitorUnderCursor(layout));
            if (restore) MainWindow.ShowAfterCapture();
            if (CopyImage(image, out var problem))
            {
                AddToHistory(image, "Full Screen");
                SetLastCapture(image, "Full Screen");
            }
            else MainWindow.ShowMessage("Could not copy", problem, isError: true);
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
            MainWindow.ShowMessage("The capture failed", ex.Message, isError: true);
        }
        finally
        {
            _capturing = false;
        }
    }

    public void SetLastCapture(PixelBuffer image, string source)
    {
        LastCapture = new CapturedImage(image, source, DateTimeOffset.Now);
        LastCaptureChanged?.Invoke();
    }

    /// <summary>Stores the original capture in Screenshot History (PNG encoding happens off the UI thread).</summary>
    public async void AddToHistory(PixelBuffer image, string source)
    {
        if (!Settings.HistoryEnabled) return;
        try
        {
            var now = DateTimeOffset.Now;
            int limit = Settings.HistoryLimit;
            var png = await Task.Run(() => Png.Encode(image));
            History.Add(png, image.Width, image.Height, source, limit, now);
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
        }
    }

    public void OpenEditor(PixelBuffer image, IReadOnlyList<Annotation>? annotations, Guid? historyId)
    {
        var editor = new EditorWindow(this, image, annotations, historyId);
        _openWindows.Add(editor);
        editor.Closed += (_, _) => _openWindows.Remove(editor);
        editor.Activate();
    }

    public async void OpenHistoryEntryInEditor(ScreenshotEntry entry)
    {
        try
        {
            var bytes = await File.ReadAllBytesAsync(History.PathFor(entry));
            var image = await Task.Run(() => Png.Decode(bytes));
            OpenEditor(image, null, entry.Id);
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
            MainWindow.ShowMessage("Could not open the screenshot", ex.Message, isError: true);
        }
    }

    // ---------- Copy and save ----------

    public bool CopyImage(PixelBuffer image, out string problem)
    {
        try
        {
            ClipboardAccess.SetImage(image, MessageWindow.Handle);
            problem = "";
            return true;
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
            problem = "Could not copy: " + ex.Message;
            return false;
        }
    }

    public void CopyText(string text)
    {
        try { ClipboardAccess.SetText(text, MessageWindow.Handle); }
        catch (Exception ex) { ErrorLog.Write(ex); }
    }

    public string SaveFolder => string.IsNullOrWhiteSpace(Settings.SaveFolder) ? AppPaths.DefaultSaveFolder : Settings.SaveFolder;

    /// <summary>Saves to the screenshots folder with a timestamped name, without asking. Returns the path.</summary>
    public async Task<string> SaveImageAsync(PixelBuffer image)
    {
        Directory.CreateDirectory(SaveFolder);
        var path = FileNaming.UniquePath(SaveFolder, FileNaming.Stem(DateTime.Now, Settings.FilenameFormat), FileNaming.Extension(Settings.ImageFormat));
        await ImageExport.SaveAsync(image, path, Settings.ImageFormat, Settings.JpegQuality);
        return path;
    }

    /// <summary>Asks where to save (PNG or JPEG). Returns the path, or null if cancelled or it failed.</summary>
    public async Task<string?> SaveImageAsAsync(PixelBuffer image, IntPtr owner)
    {
        try
        {
            var picker = new FileSavePicker
            {
                SuggestedStartLocation = PickerLocationId.PicturesLibrary,
                SuggestedFileName = FileNaming.Stem(DateTime.Now, Settings.FilenameFormat),
                DefaultFileExtension = FileNaming.Extension(Settings.ImageFormat),
            };
            picker.FileTypeChoices.Add("PNG image", new List<string> { ".png" });
            picker.FileTypeChoices.Add("JPEG image", new List<string> { ".jpg", ".jpeg" });
            WinRT.Interop.InitializeWithWindow.Initialize(picker, owner);
            var file = await picker.PickSaveFileAsync();
            if (file is null) return null;
            var extension = Path.GetExtension(file.Path).ToLowerInvariant();
            var format = extension is ".jpg" or ".jpeg" ? ImageFormat.Jpeg : ImageFormat.Png;
            await ImageExport.SaveAsync(image, file.Path, format, Settings.JpegQuality);
            return file.Path;
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
            MainWindow.ShowMessage("Could not save", ex.Message, isError: true);
            return null;
        }
    }

    public static void OpenLink(string url)
    {
        try { Shell.Open(url); }
        catch (Exception ex) { ErrorLog.Write(ex); }
    }

    // ---------- Clipboard history ----------

    public void UpdateClipboardListening()
    {
        bool wanted = Settings.ClipboardHistoryEnabled && Settings.OnboardingCompleted;
        if (wanted && !_listeningToClipboard) _listeningToClipboard = ClipboardAccess.Listen(MessageWindow.Handle);
        else if (!wanted && _listeningToClipboard)
        {
            ClipboardAccess.StopListening(MessageWindow.Handle);
            _listeningToClipboard = false;
        }
    }

    private void OnClipboardChanged()
    {
        // Apps often update the clipboard in several steps; read once it settles.
        _clipboardTimer?.Stop();
        _clipboardTimer?.Start();
    }

    private async void ReadClipboard()
    {
        if (!Settings.ClipboardHistoryEnabled) return;
        try
        {
            var snapshot = ClipboardAccess.Read(MessageWindow.Handle, out bool skipped);
            if (snapshot is null)
            {
                if (skipped) ClipboardStatus = "Skipped clipboard content marked private by the app that copied it.";
                return;
            }
            var now = DateTimeOffset.Now;
            if (snapshot.Files is { Count: > 0 } files) Clipboard.AddFiles(files, now);
            else if (snapshot.Png is { } png && Png.TryReadSize(png, out int w, out int h)) Clipboard.AddImage(png, w, h, now);
            else if (snapshot.Image is { } image)
            {
                var encoded = await Task.Run(() => Png.Encode(image));
                Clipboard.AddImage(encoded, image.Width, image.Height, now);
            }
            else if (snapshot.Text is { } text) Clipboard.AddText(text, now);
            ClipboardStatus = null;
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
        }
    }

    /// <summary>Copies clipboard history items back: one as it was, several together (or just their text).</summary>
    public string? CopyClipboardEntries(IReadOnlyList<ClipboardEntry> entries, bool textOnly)
    {
        if (entries.Count == 0) return null;
        try
        {
            var owner = MessageWindow.Handle;
            if (textOnly)
            {
                ClipboardAccess.SetText(Clipboard.CombinedText(entries), owner);
                return null;
            }
            if (entries.Count == 1)
            {
                var entry = entries[0];
                switch (entry.Kind)
                {
                    case ClipboardKind.Text:
                        ClipboardAccess.SetText(Clipboard.LoadText(entry) ?? entry.Preview, owner);
                        break;
                    case ClipboardKind.Files:
                        ClipboardAccess.SetFiles(entry.Files, owner);
                        break;
                    case ClipboardKind.Image:
                        var path = Clipboard.ImagePath(entry) ?? throw new FileNotFoundException("The image is missing.");
                        var png = File.ReadAllBytes(path);
                        PixelBuffer? decoded = null;
                        try { decoded = Png.Decode(png); }
                        catch (Exception ex) when (ex is NotSupportedException or InvalidDataException) { }
                        ClipboardAccess.SetPng(png, decoded, owner);
                        break;
                }
                return null;
            }
            if (entries.All(e => e.Kind == ClipboardKind.Files))
            {
                ClipboardAccess.SetFiles(entries.SelectMany(e => e.Files).ToList(), owner);
                return null;
            }
            // Mixed items: their text together, plus the first image.
            PixelBuffer? image = null;
            var firstImage = entries.FirstOrDefault(e => e.Kind == ClipboardKind.Image);
            if (firstImage is not null && Clipboard.ImagePath(firstImage) is { } imagePath && File.Exists(imagePath))
            {
                try { image = Png.Decode(File.ReadAllBytes(imagePath)); }
                catch (Exception ex) when (ex is NotSupportedException or InvalidDataException) { }
            }
            ClipboardAccess.SetTextAndImage(Clipboard.CombinedText(entries), image, owner);
            return null;
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
            return "Could not copy: " + ex.Message;
        }
    }

    // ---------- Launch at login ----------

    public async Task<bool> IsLaunchAtLoginEnabledAsync()
    {
        try
        {
            if (PackageInfo.IsPackaged)
            {
                var task = await StartupTask.GetAsync("SimpleScreenShotStartup");
                return task.State is StartupTaskState.Enabled or StartupTaskState.EnabledByPolicy;
            }
            return RunAtLogin.IsEnabled();
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
            return false;
        }
    }

    /// <summary>Turns launch at login on or off. Returns why it didn't work, or null.</summary>
    public async Task<string?> SetLaunchAtLoginAsync(bool enabled)
    {
        try
        {
            if (PackageInfo.IsPackaged)
            {
                var task = await StartupTask.GetAsync("SimpleScreenShotStartup");
                if (!enabled)
                {
                    task.Disable();
                    return null;
                }
                var state = await task.RequestEnableAsync();
                return state switch
                {
                    StartupTaskState.DisabledByUser => "It was turned off in Windows Settings → Apps → Startup. Turn it on there.",
                    StartupTaskState.DisabledByPolicy => "Your organization's settings don't allow this.",
                    _ => null,
                };
            }
            RunAtLogin.SetEnabled(enabled);
            return null;
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
            return ex.Message;
        }
    }

    // ---------- Updates ----------

    public async Task CheckForUpdatesAsync(bool force)
    {
        if (IsStoreBuild) return;
        if (!force && (!Settings.CheckForUpdates ||
                       !UpdateChecker.IsDue(Settings.LastUpdateCheck, Settings.LastUpdateCheckFailed, DateTimeOffset.Now)))
            return;
        var result = await new UpdateChecker(_http, Version).CheckAsync();
        Settings.LastUpdateCheck = DateTimeOffset.Now;
        Settings.LastUpdateCheckFailed = !result.Succeeded;
        if (result.Latest is { HasWindowsAsset: true } latest)
        {
            Settings.LatestKnownVersion = latest.Version;
            Settings.LatestReleaseUrl = latest.Url;
        }
        SaveSettings();
        UpdateStateChanged?.Invoke();
    }

    // ---------- Quit ----------

    public void Quit()
    {
        if (_quitting) return;
        _quitting = true;
        SaveSettingsNow();
        _updateTimer?.Stop();
        _firstUpdateTimer?.Stop();
        if (_listeningToClipboard) ClipboardAccess.StopListening(MessageWindow.Handle);
        Hotkeys.Dispose();
        Tray.Dispose();
        Foreground.Dispose();
        MessageWindow.Dispose();
        MainWindow.AllowClose();
        Application.Current.Exit();
    }
}
