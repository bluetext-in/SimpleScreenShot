using System.Numerics;
using Microsoft.Graphics.Canvas;
using Microsoft.Graphics.Canvas.Geometry;
using Microsoft.Graphics.Canvas.UI;
using Microsoft.Graphics.Canvas.UI.Xaml;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using SimpleScreenShot.Core;
using SimpleScreenShot.Platform;
using Windows.Foundation;
using Windows.System;

namespace SimpleScreenShot;

/// <summary>
/// The editor: the screenshot fitted to the window (never enlarged past its real size), the full tool set
/// including Crop, and Copy / Save / Save As. Annotations stay editable until the window closes.
/// </summary>
internal sealed class EditorWindow : Window
{
    private readonly AppController _app;
    private readonly AnnotationDocument _doc;
    private readonly AnnotationInteraction _interaction;
    private readonly CanvasControl _canvas;
    private readonly Canvas _chrome;
    private readonly TextBlock _status;
    private readonly TextBlock _sizeText;
    private readonly BitmapCache _cache = new();
    private readonly IntPtr _hwnd;
    private CanvasBitmap? _background;
    private bool _pointerDown;
    private bool _confirmedClose;
    private TextBox? _textEditor;
    private (PointD At, Annotation? Editing)? _textTarget;

    // View mapping, recomputed on every draw: view = offset + (image - crop origin) * viewScale.
    private double _viewScale = 1;
    private Vector2 _offset;
    private double _rasterScale = 1;

    public EditorWindow(AppController app, PixelBuffer image, IReadOnlyList<Annotation>? annotations, Guid? historyId)
    {
        _app = app;
        _doc = new AnnotationDocument(image, app.Settings.AnnotationDefaults, Win2DTextMeasurer.Instance) { HistoryEntryId = historyId };
        // Annotations made in a region selection come along and stay editable (and count as unsaved work).
        if (annotations is { Count: > 0 }) _doc.Commit(annotations.ToList());
        _interaction = new AnnotationInteraction(_doc);
        Title = $"SimpleScreenShot Editor — {image.Width} × {image.Height}";
        ExtendsContentIntoTitleBar = false;
        SystemBackdrop = new MicaBackdrop();

        var toolbar = new AnnotationToolbar(_doc, AnnotationTools.EditorTools);
        toolbar.StyleChanged += () => app.RememberAnnotationStyle(_doc);
        toolbar.ToolChosen += _ => { CommitTextEditor(); _canvas!.Focus(FocusState.Programmatic); };

        var actions = Ui.HStack(6,
            EditorButton("Copy", "\uE8C8", () => _ = CopyAsync(), "Copy with annotations (Ctrl+C)", accent: true),
            EditorButton("Save", "\uE74E", () => _ = SaveAsync(), "Save to your screenshots folder (Ctrl+S)"),
            EditorButton("Save As…", "\uE792", () => _ = SaveAsAsync(), "Choose where to save, as PNG or JPEG (Ctrl+Shift+S)"));

        var top = new Grid { Padding = new Thickness(12, 10, 12, 8), ColumnSpacing = 12 };
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        top.Children.Add(toolbar);
        actions.VerticalAlignment = VerticalAlignment.Top;
        Grid.SetColumn(actions, 1);
        top.Children.Add(actions);

        _canvas = new CanvasControl { ClearColor = Microsoft.UI.Colors.Transparent, IsTabStop = true, UseSystemFocusVisuals = false };
        _canvas.CreateResources += OnCreateResources;
        _canvas.Draw += OnDraw;
        _canvas.PointerPressed += OnPointerPressed;
        _canvas.PointerMoved += OnPointerMoved;
        _canvas.PointerReleased += OnPointerReleased;
        _canvas.PointerCaptureLost += (_, _) => FinishPointer();
        _canvas.DoubleTapped += OnDoubleTapped;
        _canvas.SizeChanged += (_, _) => _canvas.Invalidate();
        _chrome = new Canvas();
        var canvasArea = new Grid { Margin = new Thickness(12, 0, 12, 0) };
        canvasArea.Children.Add(_canvas);
        canvasArea.Children.Add(_chrome);

        _status = new TextBlock { FontSize = 12, Foreground = Ui.SecondaryText, TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center };
        _sizeText = new TextBlock { FontSize = 12, Foreground = Ui.SecondaryText, VerticalAlignment = VerticalAlignment.Center };
        var bottom = new Grid { Padding = new Thickness(14, 6, 14, 8), ColumnSpacing = 12 };
        bottom.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        bottom.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        bottom.Children.Add(_status);
        Grid.SetColumn(_sizeText, 1);
        bottom.Children.Add(_sizeText);

        var root = new Grid();
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.Children.Add(top);
        Grid.SetRow(canvasArea, 1);
        root.Children.Add(canvasArea);
        Grid.SetRow(bottom, 2);
        root.Children.Add(bottom);
        root.PreviewKeyDown += OnPreviewKeyDown;
        Content = root;

        _hwnd = WinRT.Interop.WindowNative.GetWindowHandle(this);
        AppWindow.SetIcon(AppPaths.AssetPath("AppIcon.ico"));
        double dpiScale = WindowTools.ScaleFor(_hwnd);
        AppWindow.Resize(new Windows.Graphics.SizeInt32((int)(1180 * dpiScale), (int)(800 * dpiScale)));
        AppWindow.Closing += OnClosing;
        Closed += OnClosed;

        _interaction.TextRequested += OnTextRequested;
        _interaction.Rejected += Shell.Beep;
        _doc.Changed += (_, _) => { _canvas.Invalidate(); UpdateSizeText(); };
        root.Loaded += (_, _) => _canvas.Focus(FocusState.Programmatic);
        UpdateSizeText();
    }

    private void UpdateSizeText()
    {
        var crop = _doc.CropRect;
        _sizeText.Text = crop == _doc.Image.Bounds ? $"{crop.Width} × {crop.Height} px" : $"Cropped to {crop.Width} × {crop.Height} px";
    }

    private void OnCreateResources(CanvasControl sender, CanvasCreateResourcesEventArgs args)
    {
        _cache.Clear();
        _background?.Dispose();
        _background = BitmapCache.Create(sender, _doc.Image);
    }

    // ---------- Drawing ----------

    private void ComputeView()
    {
        var crop = _doc.CropRect;
        double width = Math.Max(1, _canvas.ActualWidth), height = Math.Max(1, _canvas.ActualHeight);
        double raster = _canvas.XamlRoot?.RasterizationScale ?? 1;
        _rasterScale = raster > 0 ? raster : 1;
        // Fit, but never larger than one image pixel per screen pixel (small captures stay sharp).
        _viewScale = Math.Min(Math.Min(width / crop.Width, height / crop.Height), 1 / _rasterScale);
        _offset = new Vector2((float)((width - crop.Width * _viewScale) / 2), (float)((height - crop.Height * _viewScale) / 2));
    }

    private Matrix3x2 ImageToView()
    {
        var crop = _doc.CropRect;
        return Matrix3x2.CreateTranslation(-crop.X, -crop.Y) * Matrix3x2.CreateScale((float)_viewScale) * Matrix3x2.CreateTranslation(_offset);
    }

    private void OnDraw(CanvasControl sender, CanvasDrawEventArgs args)
    {
        if (_background is null) return;
        ComputeView();
        var ds = args.DrawingSession;
        var crop = _doc.CropRect;
        var cropRect = new Rect(crop.X, crop.Y, crop.Width, crop.Height);
        ds.Transform = ImageToView();
        // A subtle frame so white screenshots stand out from a light window.
        float px = (float)(1 / _viewScale); // one view unit in image pixels
        ds.DrawRectangle(new Rect(crop.X - px, crop.Y - px, crop.Width + 2 * px, crop.Height + 2 * px), Ui.ToColor(new ArgbColor(60, 128, 128, 128)), px);
        var interpolation = _viewScale * _rasterScale < 0.99 ? CanvasImageInterpolation.HighQualityCubic : CanvasImageInterpolation.NearestNeighbor;
        using (ds.CreateLayer(1f, cropRect))
        {
            ds.DrawImage(_background, cropRect, cropRect, 1f, interpolation);
            AnnotationRenderer.Render(_doc, new Win2DPainter(ds, sender, _cache, 2 * px));
        }
        if (_doc.Selected is { } selected)
        {
            var bounds = _doc.BoundsOf(selected);
            using var dashed = new CanvasStrokeStyle { DashStyle = CanvasDashStyle.Dash };
            ds.DrawRectangle(Win2DPainter.ToRect(bounds.Inflate(6 * px)), Ui.ToColor(ArgbColor.SelectionBlue), 2 * px, dashed);
            float size = 10 * px;
            ds.FillRectangle(new Rect(bounds.Right - size / 2, bounds.Bottom - size / 2, size, size), Ui.ToColor(ArgbColor.SelectionBlue));
        }
        if (_interaction.CropSelection is { } cropSelection)
        {
            ds.DrawRectangle(Win2DPainter.ToRect(cropSelection), Ui.ToColor(ArgbColor.SelectionBlue), 2 * px);
        }
    }

    // ---------- Pointer ----------

    private PointD ImagePoint(Point view)
    {
        var crop = _doc.CropRect;
        return new PointD(crop.X + (view.X - _offset.X) / _viewScale, crop.Y + (view.Y - _offset.Y) / _viewScale);
    }

    private void OnPointerPressed(object sender, PointerRoutedEventArgs e)
    {
        var point = e.GetCurrentPoint(_canvas);
        if (!point.Properties.IsLeftButtonPressed) return;
        CommitTextEditor();
        _canvas.Focus(FocusState.Programmatic);
        ComputeView();
        double annotationScale = AnnotationRenderer.AnnotationScale(_viewScale * _rasterScale);
        if (!_interaction.PointerPressed(ImagePoint(point.Position), 1 / _viewScale, annotationScale)) return;
        _pointerDown = true;
        _canvas.CapturePointer(e.Pointer);
        _canvas.Invalidate();
        e.Handled = true;
    }

    private void OnPointerMoved(object sender, PointerRoutedEventArgs e)
    {
        if (!_pointerDown) return;
        _interaction.PointerMoved(ImagePoint(e.GetCurrentPoint(_canvas).Position));
        _canvas.Invalidate();
        e.Handled = true;
    }

    private void OnPointerReleased(object sender, PointerRoutedEventArgs e)
    {
        if (!_pointerDown) return;
        _canvas.ReleasePointerCapture(e.Pointer);
        FinishPointer();
        e.Handled = true;
    }

    private void FinishPointer()
    {
        if (!_pointerDown) return;
        _pointerDown = false;
        _interaction.PointerReleased();
        _canvas.Invalidate();
    }

    private void OnDoubleTapped(object sender, DoubleTappedRoutedEventArgs e)
    {
        _interaction.DoubleClicked(ImagePoint(e.GetPosition(_canvas)));
    }

    // ---------- Text ----------

    private void OnTextRequested(PointD at, Annotation? editing)
    {
        CommitTextEditor();
        var color = editing?.Color ?? _doc.Color;
        double fontSize = (editing?.FontSize ?? _doc.FontSize * AnnotationRenderer.AnnotationScale(_viewScale * _rasterScale)) * _viewScale;
        var box = new TextBox
        {
            Text = editing?.Text ?? "",
            FontSize = Math.Max(10, fontSize),
            FontFamily = new FontFamily(Win2DPainter.FontFamily),
            Foreground = new SolidColorBrush(Ui.ToColor(color)),
            MinWidth = 140,
            PlaceholderText = "Type, then press Enter",
        };
        box.KeyDown += (_, e) =>
        {
            if (e.Key == VirtualKey.Enter) { CommitTextEditor(); e.Handled = true; }
            else if (e.Key == VirtualKey.Escape) { CloseTextEditor(); e.Handled = true; }
        };
        // LostFocus arrives late: by then this box may already be committed and a new one open.
        box.LostFocus += (_, _) => { if (ReferenceEquals(_textEditor, box)) CommitTextEditor(); };
        _textEditor = box;
        _textTarget = (at, editing);
        var crop = _doc.CropRect;
        Canvas.SetLeft(box, _offset.X + (at.X - crop.X) * _viewScale - 6);
        Canvas.SetTop(box, _offset.Y + (at.Y - crop.Y) * _viewScale - 6);
        _chrome.Children.Add(box);
        box.Loaded += (_, _) => box.Focus(FocusState.Programmatic);
    }

    private void CommitTextEditor()
    {
        if (_textEditor is not { } box || _textTarget is not { } target) return;
        var text = box.Text;
        CloseTextEditor();
        _interaction.CommitText(target.At, text, target.Editing);
    }

    private void CloseTextEditor()
    {
        if (_textEditor is null) return;
        var box = _textEditor;
        _textEditor = null;
        _textTarget = null;
        _chrome.Children.Remove(box);
    }

    // ---------- Keyboard ----------

    private void OnPreviewKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (_textEditor is not null) return;
        bool ctrl = Ui.CtrlDown, shift = Ui.ShiftDown;
        switch (e.Key)
        {
            case VirtualKey.C when ctrl:
                _ = CopyAsync();
                break;
            case VirtualKey.S when ctrl && shift:
                _ = SaveAsAsync();
                break;
            case VirtualKey.S when ctrl:
                _ = SaveAsync();
                break;
            case VirtualKey.Z when ctrl && shift:
            case VirtualKey.Y when ctrl:
                _doc.Redo();
                break;
            case VirtualKey.Z when ctrl:
                _doc.Undo();
                break;
            case VirtualKey.Delete:
            case VirtualKey.Back:
                if (!_doc.DeleteSelected()) return;
                break;
            case VirtualKey.Escape:
                if (_pointerDown) { _interaction.CancelDrag(); _pointerDown = false; }
                else if (_doc.SelectedId is not null) _doc.SelectedId = null;
                else return;
                break;
            default:
                return;
        }
        e.Handled = true;
    }

    // ---------- Export ----------

    private PixelBuffer? Render()
    {
        try
        {
            return ImageExport.Render(_doc, _doc.CropRect);
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
            _status.Text = ex.Message;
            return null;
        }
    }

    private Task CopyAsync()
    {
        CommitTextEditor();
        var revision = _doc.Revision;
        if (Render() is not { } image) return Task.CompletedTask;
        if (_app.CopyImage(image, out var problem))
        {
            _doc.MarkExported(revision);
            _status.Text = $"Copied {image.Width} × {image.Height} to the clipboard.";
        }
        else _status.Text = problem;
        return Task.CompletedTask;
    }

    private async Task SaveAsync()
    {
        CommitTextEditor();
        var revision = _doc.Revision;
        if (Render() is not { } image) return;
        try
        {
            var path = await _app.SaveImageAsync(image);
            _doc.MarkExported(revision);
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
        CommitTextEditor();
        var revision = _doc.Revision;
        if (Render() is not { } image) return;
        var path = await _app.SaveImageAsAsync(image, _hwnd);
        if (path is null) return;
        _doc.MarkExported(revision);
        _status.Text = $"Saved {Path.GetFileName(path)}.";
    }

    // ---------- Closing ----------

    private async void OnClosing(AppWindow sender, AppWindowClosingEventArgs args)
    {
        if (_confirmedClose || !_doc.HasUnexportedChanges || Content?.XamlRoot is null) return;
        args.Cancel = true;
        var dialog = new ContentDialog
        {
            XamlRoot = Content.XamlRoot,
            Title = "Close without copying or saving?",
            Content = _doc.HistoryEntryId is not null || _app.Settings.HistoryEnabled
                ? "Your annotations will be lost. The screenshot itself stays in Screenshot History."
                : "Your annotations and this screenshot will be lost.",
            PrimaryButtonText = "Close",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Close,
        };
        try
        {
            if (await dialog.ShowAsync() == ContentDialogResult.Primary)
            {
                _confirmedClose = true;
                Close();
            }
        }
        catch (Exception ex)
        {
            // A dialog may already be open; close anyway rather than trap the user.
            ErrorLog.Write(ex);
        }
    }

    private void OnClosed(object sender, WindowEventArgs args)
    {
        _canvas.RemoveFromVisualTree();
        _cache.Dispose();
        _background?.Dispose();
        _background = null;
    }

    private static Button EditorButton(string text, string glyph, Action click, string tip, bool accent = false)
    {
        var button = Ui.Button(text, glyph, click, accent, tip);
        button.IsTabStop = false;
        button.AllowFocusOnInteraction = false;
        return button;
    }
}
