using System.Runtime.InteropServices.WindowsRuntime;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using SimpleScreenShot.Core;
using SimpleScreenShot.Platform;
using Windows.System;

namespace SimpleScreenShot;

/// <summary>Capture tiles (the highlighted one is the default, Enter uses it) and the latest capture.</summary>
internal sealed class CapturePage : UserControl, IRefreshable
{
    private readonly AppController _app;
    private readonly StackPanel _tiles = new() { Orientation = Orientation.Horizontal, Spacing = 12 };
    private readonly TextBlock _displays = Ui.Note("");
    private readonly Image _preview = new() { Stretch = Stretch.Uniform, MaxHeight = 380, HorizontalAlignment = HorizontalAlignment.Left };
    private readonly TextBlock _previewInfo = Ui.Note("");
    private readonly StackPanel _previewButtons;
    private readonly TextBlock _placeholder = Ui.Note("Your latest capture appears here, ready to edit, copy or save.");
    private readonly TextBlock _status = Ui.Note("");

    public CapturePage(AppController app)
    {
        _app = app;
        _previewButtons = Ui.HStack(8,
            Ui.Button("Edit", "\uE70F", () => { if (_app.LastCapture is { } c) _app.OpenEditor(c.Image, null, null); }, accent: true),
            Ui.Button("Copy", "\uE8C8", Copy),
            Ui.Button("Save", "\uE74E", () => _ = SaveAsync(), tip: "Save to your screenshots folder"),
            Ui.Button("Save As…", "\uE792", () => _ = SaveAsAsync()));

        var content = new StackPanel { Spacing = 8, Padding = new Thickness(32, 24, 32, 32), MaxWidth = 1100, HorizontalAlignment = HorizontalAlignment.Left };
        content.Children.Add(Ui.Title("Capture"));
        content.Children.Add(Ui.Note("Choose what to capture. The highlighted tile is your default: press Enter to use it (change it in Settings → General)."));
        content.Children.Add(new ScrollViewer
        {
            Content = _tiles,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
            VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
            HorizontalScrollMode = ScrollMode.Auto,
            VerticalScrollMode = ScrollMode.Disabled,
            Margin = new Thickness(0, 12, 0, 4),
        });
        content.Children.Add(_displays);
        content.Children.Add(Ui.SectionHeader("Latest capture"));
        content.Children.Add(_placeholder);
        content.Children.Add(new Border
        {
            Child = _preview,
            CornerRadius = new CornerRadius(6),
            BorderBrush = Ui.CardStroke,
            BorderThickness = new Thickness(1),
            HorizontalAlignment = HorizontalAlignment.Left,
        });
        content.Children.Add(_previewInfo);
        content.Children.Add(_previewButtons);
        content.Children.Add(_status);

        Content = new ScrollViewer { Content = content, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };

        var enter = new KeyboardAccelerator { Key = VirtualKey.Enter };
        enter.Invoked += (_, e) =>
        {
            _app.Capture(_app.Settings.DefaultCaptureMode, CaptureOrigin.MainWindow);
            e.Handled = true;
        };
        KeyboardAccelerators.Add(enter);

        app.LastCaptureChanged += RefreshPreview;
        app.HotkeysChanged += RefreshTiles;
        Refresh();
    }

    public void Refresh()
    {
        RefreshTiles();
        RefreshPreview();
    }

    private void RefreshTiles()
    {
        _tiles.Children.Clear();
        var layout = ScreenCapture.GetLayout();
        AddTile(CaptureMode.Region, "Region", "\uE8B3", "Drag over any area, across displays too", HotkeyAction.Region);
        AddTile(CaptureMode.FullScreen, "Full Screen", "\uE7F4", "The display under the pointer", HotkeyAction.FullScreen);
        if (layout.Count > 1)
            AddTile(CaptureMode.AllDisplays, "All Displays", "\uE7F4", "Every display in one image", HotkeyAction.AllDisplays);
        AddTile(CaptureMode.Window, "Front Window", "\uE7C4", "The window you used last", HotkeyAction.Window);
        var bounds = layout.VirtualBounds;
        _displays.Text = layout.Count == 1
            ? $"1 display · {layout.Monitors[0].Bounds.Width} × {layout.Monitors[0].Bounds.Height} px"
            : $"{layout.Count} displays · {bounds.Width} × {bounds.Height} px together";
    }

    private void AddTile(CaptureMode mode, string title, string glyph, string description, HotkeyAction action)
    {
        var shortcut = _app.Hotkeys.Registered.TryGetValue(action, out var hotkey) ? hotkey.ToString() : "No shortcut";
        var text = Ui.VStack(4,
            Ui.Icon(glyph, 28),
            Ui.Text(title, 15, bold: true),
            Ui.Text(description, 12, secondary: mode != _app.Settings.DefaultCaptureMode, wrap: true),
            Ui.Text(shortcut, 12, secondary: mode != _app.Settings.DefaultCaptureMode));
        text.HorizontalAlignment = HorizontalAlignment.Left;
        var tile = new Button
        {
            Content = text,
            Width = 190,
            Height = 150,
            Padding = new Thickness(16),
            HorizontalContentAlignment = HorizontalAlignment.Left,
            VerticalContentAlignment = VerticalAlignment.Top,
        };
        if (mode == _app.Settings.DefaultCaptureMode && Ui.ThemeStyle("AccentButtonStyle") is { } accent) tile.Style = accent;
        tile.Click += (_, _) => _app.Capture(mode, CaptureOrigin.MainWindow);
        Ui.Tip(tile, $"Capture {title.ToLowerInvariant()} ({shortcut})");
        _tiles.Children.Add(tile);
    }

    private void RefreshPreview()
    {
        var capture = _app.LastCapture;
        bool has = capture is not null;
        _placeholder.Visibility = has ? Visibility.Collapsed : Visibility.Visible;
        _preview.Visibility = has ? Visibility.Visible : Visibility.Collapsed;
        _previewButtons.Visibility = has ? Visibility.Visible : Visibility.Collapsed;
        _previewInfo.Text = has ? $"{capture!.Source} · {capture.Image.Width} × {capture.Image.Height} px · {Ui.TimeText(capture.Time)}" : "";
        _status.Text = "";
        if (capture is null)
        {
            _preview.Source = null;
            return;
        }
        var small = capture.Image.Downscale(1600);
        var bitmap = new WriteableBitmap(small.Width, small.Height);
        using (var stream = bitmap.PixelBuffer.AsStream())
        {
            stream.Write(small.Pixels, 0, small.Pixels.Length);
        }
        bitmap.Invalidate();
        _preview.Source = bitmap;
    }

    private void Copy()
    {
        if (_app.LastCapture is not { } capture) return;
        _status.Text = _app.CopyImage(capture.Image, out var problem) ? "Copied to the clipboard." : problem;
    }

    private async Task SaveAsync()
    {
        if (_app.LastCapture is not { } capture) return;
        try
        {
            var path = await _app.SaveImageAsync(capture.Image);
            _status.Text = $"Saved {Path.GetFileName(path)} in {Path.GetDirectoryName(path)}.";
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
            _status.Text = "Could not save: " + ex.Message;
        }
    }

    private async Task SaveAsAsync()
    {
        if (_app.LastCapture is not { } capture) return;
        var path = await _app.SaveImageAsAsync(capture.Image, _app.MainWindow.Hwnd);
        if (path is not null) _status.Text = $"Saved {Path.GetFileName(path)}.";
    }
}
