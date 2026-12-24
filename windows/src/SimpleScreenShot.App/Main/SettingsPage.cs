using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using SimpleScreenShot.Core;
using SimpleScreenShot.Platform;
using Windows.Storage.Pickers;
using Windows.System;

namespace SimpleScreenShot;

/// <summary>Settings, grouped like the Mac app: General, Capture, Editor, Saving, History, Shortcuts, Support, About.</summary>
internal sealed class SettingsPage : UserControl, IRefreshable
{
    private readonly AppController _app;
    private readonly StackPanel _content = new() { Spacing = 4, Padding = new Thickness(32, 24, 32, 32), MaxWidth = 900, HorizontalAlignment = HorizontalAlignment.Stretch };
    private readonly ToggleSwitch _launchAtLogin;
    private readonly TextBlock _launchProblem = Ui.Note("");
    private readonly TextBlock _updateStatus = Ui.Note("");
    private readonly TextBlock _folderText = Ui.Note("");
    private readonly List<ShortcutRecorder> _recorders = [];
    private bool _loadingLaunchState;

    public SettingsPage(AppController app)
    {
        _app = app;
        var s = app.Settings;
        _content.Children.Add(Ui.Title("Settings"));

        // ----- General -----
        _launchAtLogin = Ui.Toggle(false, on => _ = SetLaunchAtLoginAsync(on));
        var general = new List<UIElement>
        {
            Ui.SettingRow("Launch at login", _launchAtLogin, "Start SimpleScreenShot in the notification area when you sign in, so shortcuts always work."),
            _launchProblem,
            Ui.SettingRow("Default capture mode", Ui.Combo(["Region", "Full Screen", "All Displays", "Front Window"], (int)s.DefaultCaptureMode, i =>
            {
                s.DefaultCaptureMode = (CaptureMode)i;
                app.SaveSettings();
            }), "The highlighted tile on the Capture page; Enter uses it."),
        };
        if (!AppController.IsStoreBuild)
        {
            general.Add(Ui.SettingRow("Check for updates automatically", Ui.Toggle(s.CheckForUpdates, on =>
            {
                s.CheckForUpdates = on;
                app.SaveSettings();
            }), "About once a day the app asks GitHub for the latest version number. Nothing about you is sent and nothing is downloaded."));
            general.Add(Ui.HStack(12, Ui.Button("Check Now", "\uE72C", () => _ = CheckNowAsync()), _updateStatus));
        }
        AddSection("General", general.ToArray());

        // ----- Capture -----
        AddSection("Capture",
            Ui.SettingRow("Show selection dimensions", Ui.Toggle(s.ShowSelectionDimensions, on =>
            {
                s.ShowSelectionDimensions = on;
                app.SaveSettings();
            })),
            Ui.SettingRow("Enter in a region selection", Ui.Combo(["Copy and Close", "Open Editor", "Show Save Dialog"], (int)s.RegionReturn, i =>
            {
                s.RegionReturn = (RegionReturnBehavior)i;
                app.SaveSettings();
            }), "Annotations you add in the selection are included. Ctrl+C copies without closing the selection."),
            Ui.SettingRow("After other captures", Ui.Combo(["Open Editor", "Copy Immediately", "Show Save Dialog"], (int)s.AfterCapture, i =>
            {
                s.AfterCapture = (AfterCaptureBehavior)i;
                app.SaveSettings();
            }), "Front Window, Full Screen and All Displays. Full Screen to Clipboard always copies."));

        // ----- Editor -----
        var swatches = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        foreach (var (name, color) in ArgbColor.Swatches)
        {
            var swatch = new Button
            {
                Width = 24,
                Height = 24,
                MinWidth = 0,
                MinHeight = 0,
                Padding = new Thickness(0),
                CornerRadius = new CornerRadius(12),
                Background = new SolidColorBrush(Ui.ToColor(color)),
                BorderBrush = color.ToHex() == s.AnnotationColor ? Ui.Accent : Ui.CardStroke,
                BorderThickness = new Thickness(color.ToHex() == s.AnnotationColor ? 3 : 1),
            };
            Ui.Tip(swatch, name);
            var c = color;
            swatch.Click += (_, _) =>
            {
                s.AnnotationColor = c.ToHex();
                app.SaveSettings();
                foreach (var child in swatches.Children.OfType<Button>())
                {
                    bool selected = child == swatch;
                    child.BorderBrush = selected ? Ui.Accent : Ui.CardStroke;
                    child.BorderThickness = new Thickness(selected ? 3 : 1);
                }
            };
            swatches.Children.Add(swatch);
        }
        AddSection("Editor",
            Ui.SettingRow("Annotation color", swatches),
            Ui.SettingRow("Line thickness", SliderWithValue(AnnotationDocument.MinThickness, AnnotationDocument.MaxThickness, s.AnnotationThickness, "0", v =>
            {
                s.AnnotationThickness = v;
                app.SaveSettings();
            })),
            Ui.SettingRow("Text size", SliderWithValue(AnnotationDocument.MinFontSize, AnnotationDocument.MaxFontSize, s.AnnotationFontSize, "0", v =>
            {
                s.AnnotationFontSize = v;
                app.SaveSettings();
            }), "These defaults apply to new screenshots. The editor also remembers the last ones you used."));

        // ----- Saving -----
        AddSection("Saving",
            Ui.SettingRow("Default format", Ui.Combo(["PNG", "JPEG"], (int)s.ImageFormat, i =>
            {
                s.ImageFormat = (ImageFormat)i;
                app.SaveSettings();
            })),
            Ui.SettingRow("JPEG quality", SliderWithValue(10, 100, s.JpegQuality * 100, "0'%'", v =>
            {
                s.JpegQuality = v / 100;
                app.SaveSettings();
            })),
            Ui.SettingRow("File name", Ui.Combo(["Date and time", "Compact date and time", "Date only"], (int)s.FilenameFormat, i =>
            {
                s.FilenameFormat = (FilenameFormat)i;
                app.SaveSettings();
            })),
            Ui.SettingRow("Screenshots folder", Ui.HStack(8,
                Ui.Button("Choose…", null, () => _ = ChooseFolderAsync()),
                Ui.Button("Open", null, () => OpenFolder(_app.SaveFolder)),
                Ui.Button("Reset", null, () =>
                {
                    s.SaveFolder = null;
                    app.SaveSettings();
                    RefreshFolder();
                })), "Save puts screenshots here with a timestamped name."),
            _folderText);

        // ----- History -----
        AddSection("Screenshot history",
            Ui.SettingRow("Keep local screenshot history", Ui.Toggle(s.HistoryEnabled, on =>
            {
                s.HistoryEnabled = on;
                app.SaveSettings();
            }), "Keeps the original captures, without annotations or blur. Turn it off before capturing sensitive material."),
            Ui.SettingRow("Maximum screenshots", MakeNumberBox(s.HistoryLimit, 1, 1000, v =>
            {
                s.HistoryLimit = (int)v;
                app.SaveSettings();
                app.History.Prune(s.HistoryLimit);
            })),
            Ui.HStack(8,
                Ui.Button("Open Folder", "\uE838", () => OpenFolder(AppPaths.HistoryFolder)),
                Ui.Button("Clear History…", "\uE74D", () => _ = ConfirmAsync("Clear screenshot history?",
                    "All screenshots in history are deleted from this PC. Copies you saved elsewhere stay.", "Clear", () => app.History.Clear()))));

        AddSection("Clipboard history",
            Ui.SettingRow("Record clipboard history", Ui.Toggle(s.ClipboardHistoryEnabled, on =>
            {
                s.ClipboardHistoryEnabled = on;
                app.SaveSettings();
                app.UpdateClipboardListening();
            }), "Open it from the Clipboard page, the tray menu or its shortcut."),
            Ui.Button("Clear Clipboard History…", "\uE74D", () => _ = ConfirmAsync("Clear clipboard history?",
                "Every saved clipboard item is deleted from this PC.", "Clear", () => app.Clipboard.Clear())));

        // ----- Shortcuts -----
        var shortcutRows = new List<UIElement>();
        foreach (var action in HotkeyActions.All)
        {
            var recorder = new ShortcutRecorder(app, action);
            _recorders.Add(recorder);
            shortcutRows.Add(Ui.SettingRow(action.Title(), recorder));
        }
        shortcutRows.Add(Ui.Note("Click a shortcut, then press the keys you want (Esc cancels, Backspace removes it). Keep SimpleScreenShot running, and turn on Launch at login, for shortcuts to work everywhere. Print Screen usually opens the Windows Snipping Tool; to use it here, turn off \"Use the Print screen key to open screen capture\" in Windows Settings → Accessibility → Keyboard."));
        AddSection("Shortcuts", shortcutRows.ToArray());

        // ----- Support -----
        if (!AppController.IsStoreBuild)
        {
            AddSection("Support SimpleScreenShot",
                Ui.Note("SimpleScreenShot is free. If it saves you time, you can support its development."),
                Ui.HStack(8,
                    Link("Ko-fi", SupportLinks.KoFi),
                    Link("Razorpay (UPI, cards)", SupportLinks.Razorpay),
                    Link("BlueTEXT Support", SupportLinks.BlueTextSupport)),
                Ui.SettingRow($"UPI: {SupportLinks.Upi}", Ui.Button("Copy UPI ID", "\uE8C8", () => app.CopyText(SupportLinks.Upi))));
        }

        // ----- About -----
        AddSection("About",
            Ui.Text($"SimpleScreenShot {app.Version} for Windows{(AppController.IsStoreBuild ? " (Microsoft Store)" : "")}", bold: true),
            Ui.Note("Screenshots are processed on this PC and never uploaded. There is no account, analytics or tracking. The ad bar is bundled with the app, the same for everyone, and clicks aren't tracked." +
                    (AppController.IsStoreBuild ? "" : " The optional update check is the only time the app goes online.")),
            Ui.Note($"Your data: {AppPaths.DataFolder}"),
            Ui.HStack(8,
                Link("Privacy policy", SupportLinks.PrivacyPolicy),
                Link("Website", SupportLinks.Website),
                Link("GitHub", SupportLinks.GitHub),
                Link("Email", "mailto:" + SupportLinks.Email)));

        Content = new ScrollViewer { Content = _content, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        app.UpdateStateChanged += RefreshUpdateStatus;
        Refresh();
    }

    public void Refresh()
    {
        RefreshFolder();
        RefreshUpdateStatus();
        foreach (var recorder in _recorders) recorder.Refresh();
        _ = LoadLaunchStateAsync();
    }

    private void AddSection(string title, params UIElement[] rows)
    {
        _content.Children.Add(Ui.SectionHeader(title));
        _content.Children.Add(Ui.SettingsCard(rows));
    }

    private async Task LoadLaunchStateAsync()
    {
        _loadingLaunchState = true;
        _launchAtLogin.IsOn = await _app.IsLaunchAtLoginEnabledAsync();
        _loadingLaunchState = false;
    }

    private async Task SetLaunchAtLoginAsync(bool on)
    {
        if (_loadingLaunchState) return;
        var problem = await _app.SetLaunchAtLoginAsync(on);
        _launchProblem.Text = problem ?? "";
        if (problem is not null) await LoadLaunchStateAsync();
    }

    private void RefreshFolder() => _folderText.Text = _app.SaveFolder;

    private void RefreshUpdateStatus()
    {
        var s = _app.Settings;
        if (AppController.IsStoreBuild) return;
        if (_app.UpdateAvailable) _updateStatus.Text = $"Version {s.LatestKnownVersion} is available. Use the Download button at the top of the window.";
        else if (s.LastUpdateCheck is { } last)
            _updateStatus.Text = s.LastUpdateCheckFailed
                ? $"GitHub couldn't be reached ({Ui.TimeText(last)}); the app tries again in an hour."
                : $"You have the latest version ({_app.Version}). Checked {Ui.TimeText(last)}.";
        else _updateStatus.Text = $"You have version {_app.Version}.";
    }

    private async Task CheckNowAsync()
    {
        _updateStatus.Text = "Checking…";
        await _app.CheckForUpdatesAsync(force: true);
        RefreshUpdateStatus();
    }

    private async Task ChooseFolderAsync()
    {
        try
        {
            var picker = new FolderPicker { SuggestedStartLocation = PickerLocationId.PicturesLibrary };
            picker.FileTypeFilter.Add("*");
            WinRT.Interop.InitializeWithWindow.Initialize(picker, _app.MainWindow.Hwnd);
            var folder = await picker.PickSingleFolderAsync();
            if (folder is null) return;
            _app.Settings.SaveFolder = folder.Path;
            _app.SaveSettings();
            RefreshFolder();
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
        }
    }

    private static void OpenFolder(string path)
    {
        try
        {
            Directory.CreateDirectory(path);
            Shell.Open(path);
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
        }
    }

    private async Task ConfirmAsync(string title, string message, string action, Action confirmed)
    {
        if (XamlRoot is null) return;
        var dialog = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = title,
            Content = message,
            PrimaryButtonText = action,
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Close,
        };
        try
        {
            if (await dialog.ShowAsync() == ContentDialogResult.Primary) confirmed();
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
        }
    }

    private static HyperlinkButton Link(string text, string url) => new() { Content = text, NavigateUri = new Uri(url) };

    private static StackPanel SliderWithValue(double min, double max, double value, string format, Action<double> changed)
    {
        var label = new TextBlock { Width = 44, VerticalAlignment = VerticalAlignment.Center, Text = value.ToString(format) };
        var slider = new Slider { Minimum = min, Maximum = max, Value = value, StepFrequency = 1, Width = 200, VerticalAlignment = VerticalAlignment.Center };
        slider.ValueChanged += (_, e) =>
        {
            label.Text = e.NewValue.ToString(format);
            changed(e.NewValue);
        };
        return Ui.HStack(8, slider, label);
    }

    private static NumberBox MakeNumberBox(double value, double min, double max, Action<double> changed)
    {
        var box = new NumberBox
        {
            Value = value,
            Minimum = min,
            Maximum = max,
            SmallChange = 10,
            LargeChange = 100,
            SpinButtonPlacementMode = NumberBoxSpinButtonPlacementMode.Compact,
            Width = 140,
        };
        box.ValueChanged += (_, e) =>
        {
            if (!double.IsNaN(e.NewValue)) changed(Math.Clamp(Math.Round(e.NewValue), min, max));
        };
        return box;
    }
}

/// <summary>
/// Records a global shortcut: click, then press a key combination. While recording, all shortcuts are
/// suspended so pressing an existing one doesn't start a capture.
/// </summary>
internal sealed class ShortcutRecorder : UserControl
{
    private readonly AppController _app;
    private readonly HotkeyAction _action;
    private readonly Button _button;
    private readonly Button _clear;
    private readonly TextBlock _problem;
    private bool _recording;
    private bool _suppressClick;

    public ShortcutRecorder(AppController app, HotkeyAction action)
    {
        _app = app;
        _action = action;
        _button = new Button { MinWidth = 170, HorizontalContentAlignment = HorizontalAlignment.Center };
        _button.Click += (_, _) =>
        {
            // Enter or Space recorded as a key also "clicks" the button; don't start recording again.
            if (_suppressClick) { _suppressClick = false; return; }
            StartRecording();
        };
        _button.PreviewKeyDown += OnKeyDown;
        _button.KeyUp += OnKeyUp;
        _button.LostFocus += (_, _) => StopRecording();
        _clear = Ui.IconButton("\uE711", $"Remove the {action.Title()} shortcut", () =>
        {
            _problem!.Text = _app.SetHotkey(_action, null) ?? "";
            Refresh();
        }, 12);
        _problem = new TextBlock { FontSize = 12, Foreground = Ui.ThemeBrush("SystemFillColorCriticalBrush", new ArgbColor(255, 196, 43, 28)), TextWrapping = TextWrapping.WrapWholeWords, MaxWidth = 260 };
        Content = Ui.VStack(4, Ui.HStack(6, _button, _clear), _problem);
        Refresh();
    }

    public void Refresh()
    {
        if (_recording) return;
        var hotkey = _app.Settings.HotkeyFor(_action);
        _button.Content = hotkey?.ToString() ?? "Record Shortcut";
        _clear.Visibility = hotkey is null ? Visibility.Collapsed : Visibility.Visible;
        _problem.Text = _app.Hotkeys.Problems.TryGetValue(_action, out var problem) ? problem : "";
    }

    private void StartRecording()
    {
        if (_recording) return;
        _recording = true;
        _app.SuspendHotkeys();
        _button.Content = "Press keys… (Esc cancels)";
        _problem.Text = "";
    }

    private void StopRecording()
    {
        if (!_recording) return;
        _recording = false;
        _app.ResumeHotkeys();
        Refresh();
    }

    private void OnKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (!_recording) return;
        e.Handled = true;
        var key = e.Key;
        var modifiers = CurrentModifiers();
        if (key == VirtualKey.Escape && modifiers == HotkeyModifiers.None)
        {
            StopRecording();
            return;
        }
        if ((key == VirtualKey.Back || key == VirtualKey.Delete) && modifiers == HotkeyModifiers.None)
        {
            _recording = false;
            _problem.Text = _app.SetHotkey(_action, null) ?? "";
            Refresh();
            return;
        }
        if (KeyNames.IsModifier((int)key))
        {
            _button.Content = modifiers == HotkeyModifiers.None ? "Press keys… (Esc cancels)" : ModifierText(modifiers) + "…";
            return;
        }
        if (key is VirtualKey.Enter or VirtualKey.Space) _suppressClick = true;
        Finish(new Hotkey(modifiers, (int)key));
    }

    private void OnKeyUp(object sender, KeyRoutedEventArgs e)
    {
        // Print Screen only sends a key-up.
        if (_recording && e.Key == VirtualKey.Snapshot)
        {
            e.Handled = true;
            Finish(new Hotkey(CurrentModifiers(), (int)VirtualKey.Snapshot));
        }
    }

    private void Finish(Hotkey hotkey)
    {
        _recording = false;
        var problem = _app.SetHotkey(_action, hotkey);
        Refresh();
        if (problem is not null) _problem.Text = problem;
    }

    private static HotkeyModifiers CurrentModifiers()
    {
        var modifiers = HotkeyModifiers.None;
        if (Ui.CtrlDown) modifiers |= HotkeyModifiers.Control;
        if (Ui.AltDown) modifiers |= HotkeyModifiers.Alt;
        if (Ui.ShiftDown) modifiers |= HotkeyModifiers.Shift;
        if (Ui.WinDown) modifiers |= HotkeyModifiers.Windows;
        return modifiers;
    }

    private static string ModifierText(HotkeyModifiers modifiers)
    {
        var parts = new List<string>();
        if (modifiers.HasFlag(HotkeyModifiers.Control)) parts.Add("Ctrl");
        if (modifiers.HasFlag(HotkeyModifiers.Alt)) parts.Add("Alt");
        if (modifiers.HasFlag(HotkeyModifiers.Shift)) parts.Add("Shift");
        if (modifiers.HasFlag(HotkeyModifiers.Windows)) parts.Add("Win");
        return string.Join('+', parts) + "+";
    }
}
