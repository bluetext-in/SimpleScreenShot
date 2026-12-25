using System.Numerics;
using Microsoft.Graphics.Canvas;
using Microsoft.Graphics.Canvas.Geometry;
using Microsoft.Graphics.Canvas.UI;
using Microsoft.Graphics.Canvas.UI.Xaml;
using Microsoft.UI.Input;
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
/// The region selection: one borderless, always-on-top window over every display, showing the screen as
/// it was when the capture started (frozen) and dimmed outside the selection. Drag to select (across
/// displays too), move or resize with the handles or arrow keys, annotate in place with the toolbar, then
/// press Return to copy (or edit, or save, per Settings) or Escape to cancel.
/// </summary>
internal sealed class OverlayWindow : Window
{
    private const float DimOpacity = 0.45f;
    private const double Gap = 8; // view units between the selection and the toolbar or label

    private readonly AppController _app;
    private readonly DesktopLayout _layout;
    private readonly PixelBuffer _image;
    private readonly AnnotationDocument _doc;
    private readonly AnnotationInteraction _interaction;
    private readonly RegionSelection _selection;
    private readonly CanvasControl _canvas;
    private readonly Canvas _chrome;
    private readonly Border _label;
    private readonly TextBlock _labelText;
    private readonly Border _toolbarHost;
    private readonly AnnotationToolbar _toolbar;
    private readonly TextBlock _status;
    private readonly Button _finishButton;
    private readonly CursorHost _root;
    private readonly IntPtr _hwnd;
    private readonly BitmapCache _cache = new();
    private readonly PointD _hintPoint;
    private CanvasBitmap? _background;
    private Microsoft.UI.Dispatching.DispatcherQueueTimer? _safetyTimer;
    private double _scale = 1;          // physical pixels per view unit (DIP)
    private bool _editing;              // a tool was chosen: the selection is fixed and the pointer draws
    private bool _pointerDown;
    private bool _uncloaked;
    private bool _closing;
    private bool _historySaved;
    private TextBox? _textEditor;
    private (PointD At, Annotation? Editing)? _textTarget;

    public OverlayWindow(AppController app, PixelBuffer image, DesktopLayout layout)
    {
        _app = app;
        _image = image;
        _layout = layout;
        _doc = new AnnotationDocument(image, app.Settings.AnnotationDefaults, Win2DTextMeasurer.Instance);
        _interaction = new AnnotationInteraction(_doc);
        _selection = new RegionSelection(image.Size, layout.MonitorRectsInImage);
        Title = "SimpleScreenShot Region Selection";

        // Hint text starts on the display under the pointer, where the user is looking.
        var hintMonitor = layout.ToImage(ScreenCapture.MonitorUnderCursor(layout).Bounds);
        _hintPoint = new PointD(hintMonitor.X + 24, hintMonitor.Y + 24);

        _canvas = new CanvasControl { ClearColor = Microsoft.UI.Colors.Black, IsTabStop = true, UseSystemFocusVisuals = false };
        _canvas.CreateResources += OnCreateResources;
        _canvas.Draw += OnDraw;
        _canvas.PointerPressed += OnPointerPressed;
        _canvas.PointerMoved += OnPointerMoved;
        _canvas.PointerReleased += OnPointerReleased;
        _canvas.PointerCaptureLost += (_, _) => FinishPointer();
        _canvas.DoubleTapped += OnDoubleTapped;

        _labelText = new TextBlock { Foreground = new SolidColorBrush(Microsoft.UI.Colors.White), FontSize = 13 };
        _label = new Border
        {
            Child = _labelText,
            Background = new SolidColorBrush(Ui.ToColor(new ArgbColor(204, 0, 0, 0))),
            CornerRadius = new CornerRadius(4),
            Padding = new Thickness(8, 4, 8, 4),
            IsHitTestVisible = false,
        };

        _toolbar = new AnnotationToolbar(_doc, AnnotationTools.RegionTools);
        _toolbar.ToolChosen += _ => BeginEditing();
        _toolbar.StyleChanged += () => app.RememberAnnotationStyle(_doc);
        _status = new TextBlock { FontSize = 12, Foreground = Ui.SecondaryText, VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis };
        _finishButton = ActionButton(FinishTitle(), "\uE73E", () => _ = CompleteAsync(app.Settings.RegionReturn), accent: true);
        Ui.Tip(_finishButton, $"{FinishTitle()} (Enter). Change this in Settings → Capture.");
        var actions = new Grid { ColumnSpacing = 6 };
        actions.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        for (int i = 0; i < 5; i++) actions.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        AddToRow(actions, _status, 0);
        AddToRow(actions, ActionButton("Cancel", null, Cancel), 1);
        AddToRow(actions, ActionButton("Save…", "\uE792", () => _ = CompleteAsync(RegionReturnBehavior.Save)), 2);
        AddToRow(actions, ActionButton("Edit", "\uE70F", () => _ = CompleteAsync(RegionReturnBehavior.Edit)), 3);
        AddToRow(actions, ActionButton("Copy", "\uE8C8", () => _ = CopyAsync(closeAfter: false)), 4);
        AddToRow(actions, _finishButton, 5);

        _toolbarHost = new Border
        {
            Child = Ui.VStack(8, _toolbar, actions),
            Padding = new Thickness(10),
            CornerRadius = new CornerRadius(8),
            Background = Ui.ThemeBrush("AcrylicInAppFillColorDefaultBrush", new ArgbColor(240, 243, 243, 243)),
            BorderBrush = Ui.CardStroke,
            BorderThickness = new Thickness(1),
            MaxWidth = 760,
            Visibility = Visibility.Collapsed,
        };

        // The chrome layer has no background, so clicks on its empty parts reach the canvas below.
        _chrome = new Canvas();
        _chrome.Children.Add(_label);
        _chrome.Children.Add(_toolbarHost);

        var grid = new Grid();
        grid.Children.Add(_canvas);
        grid.Children.Add(_chrome);
        _root = new CursorHost { Content = grid };
        _root.SetCursor(InputSystemCursorShape.Cross);
        _root.PreviewKeyDown += OnPreviewKeyDown;
        Content = _root;

        _hwnd = WinRT.Interop.WindowNative.GetWindowHandle(this);
        WindowTools.SetCloaked(_hwnd, true); // stay invisible until the frozen screen is drawn
        // Make WinUI's own window presenter borderless too, so it never puts a title bar back.
        if (AppWindow.Presenter is OverlappedPresenter presenter)
        {
            presenter.SetBorderAndTitleBar(false, false);
            presenter.IsResizable = false;
            presenter.IsMaximizable = false;
            presenter.IsMinimizable = false;
            presenter.IsAlwaysOnTop = true;
        }
        WindowTools.MakeOverlay(_hwnd, layout.VirtualBounds);
        AppWindow.IsShownInSwitchers = false;
        _interaction.TextRequested += OnTextRequested;
        _interaction.Rejected += Shell.Beep;
        _doc.Changed += (_, _) => _canvas.Invalidate();
        grid.Loaded += OnLoaded;
        Closed += OnClosed;

        // Never stay invisible: show after half a second even if the first frame is late.
        _safetyTimer = DispatcherQueue.CreateTimer();
        _safetyTimer.Interval = TimeSpan.FromMilliseconds(500);
        _safetyTimer.IsRepeating = false;
        _safetyTimer.Tick += (_, _) => Uncloak();
        _safetyTimer.Start();
    }

    public event Action? Finished;

    private string FinishTitle() => _app.Settings.RegionReturn switch
    {
        RegionReturnBehavior.Edit => "Open in Editor",
        RegionReturnBehavior.Save => "Save…",
        _ => "Copy & Close",
    };

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        UpdateScale();
        if (_canvas.XamlRoot is { } root) root.Changed += (_, _) => { UpdateScale(); LayoutChrome(); _canvas.Invalidate(); };
        LayoutChrome();
        _canvas.Focus(FocusState.Programmatic);
    }

    private void UpdateScale()
    {
        double scale = _canvas.XamlRoot?.RasterizationScale ?? 0;
        _scale = scale > 0 ? scale : WindowTools.ScaleFor(_hwnd);
    }

    private void OnCreateResources(CanvasControl sender, CanvasCreateResourcesEventArgs args)
    {
        _cache.Clear();
        _background?.Dispose();
        _background = BitmapCache.Create(sender, _image);
    }

    // ---------- Drawing ----------

    private void OnDraw(CanvasControl sender, CanvasDrawEventArgs args)
    {
        var ds = args.DrawingSession;
        if (_background is null) return;
        float toView = (float)(1 / _scale);
        ds.Transform = Matrix3x2.CreateScale(toView);
        var full = new Rect(0, 0, _image.Width, _image.Height);
        ds.DrawImage(_background, full, full);
        ds.FillRectangle(full, Ui.ToColor(new ArgbColor((byte)(DimOpacity * 255), 0, 0, 0)));

        var selection = _selection.Rect;
        if (!selection.IsEmpty)
        {
            var clip = Win2DPainter.ToRect(selection);
            using (ds.CreateLayer(1f, clip))
            {
                ds.DrawImage(_background, clip, clip);
                AnnotationRenderer.Render(_doc, new Win2DPainter(ds, sender, _cache, 2 * _scale));
                DrawAnnotationSelection(ds);
            }
            float px = (float)_scale; // one view unit in image pixels
            ds.DrawRectangle(clip, Ui.ToColor(ArgbColor.SelectionBlue), 2 * px);
            if (!_editing)
            {
                float size = 9 * px;
                foreach (var handle in _selection.HandlePoints)
                {
                    var r = new Rect(handle.X - size / 2, handle.Y - size / 2, size, size);
                    ds.FillRectangle(r, Microsoft.UI.Colors.White);
                    ds.DrawRectangle(r, Ui.ToColor(new ArgbColor(160, 0, 0, 0)), px);
                }
            }
        }

        if (!_uncloaked) DispatcherQueue.TryEnqueue(Uncloak);
    }

    private void DrawAnnotationSelection(CanvasDrawingSession ds)
    {
        if (_doc.Selected is not { } selected) return;
        float px = (float)_scale;
        var bounds = _doc.BoundsOf(selected).Inflate(6 * px);
        using var dashed = new CanvasStrokeStyle { DashStyle = CanvasDashStyle.Dash };
        ds.DrawRectangle(Win2DPainter.ToRect(bounds), Ui.ToColor(ArgbColor.SelectionBlue), 2 * px, dashed);
        var b = _doc.BoundsOf(selected);
        float size = 10 * px;
        ds.FillRectangle(new Rect(b.Right - size / 2, b.Bottom - size / 2, size, size), Ui.ToColor(ArgbColor.SelectionBlue));
    }

    private void Uncloak()
    {
        if (_uncloaked || _closing) return;
        _uncloaked = true;
        _safetyTimer?.Stop();
        // Activating may have moved or resized the window; put it back over every display first.
        WindowTools.PlaceOverlay(_hwnd, _layout.VirtualBounds);
        WindowTools.SetCloaked(_hwnd, false);
        WindowTools.BringToFront(_hwnd);
        _canvas.Focus(FocusState.Programmatic);
    }

    /// <summary>Places the size label and the toolbar next to the selection, on a display.</summary>
    private void LayoutChrome()
    {
        var selection = _selection.Rect;
        string action = _app.Settings.RegionReturn switch
        {
            RegionReturnBehavior.Edit => "edit",
            RegionReturnBehavior.Save => "save",
            _ => "copy",
        };
        if (selection.IsEmpty)
        {
            _labelText.Text = "Drag to select a region · Esc to cancel";
            PlaceInView(_label, _hintPoint);
            _label.Visibility = Visibility.Visible;
            _toolbarHost.Visibility = Visibility.Collapsed;
            return;
        }
        var size = _selection.PixelRect.Size;
        _labelText.Text = _app.Settings.ShowSelectionDimensions
            ? $"{size.Width} × {size.Height} px · Enter to {action} · Esc to cancel"
            : $"Enter to {action} · Esc to cancel";
        _label.Visibility = Visibility.Visible;
        _label.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
        var labelSize = new SizeD(_label.DesiredSize.Width * _scale, _label.DesiredSize.Height * _scale);
        PlaceInView(_label, _selection.LabelOrigin(labelSize, Gap * _scale));

        if (_pointerDown && !_editing)
        {
            _toolbarHost.Visibility = Visibility.Collapsed;
            return;
        }
        _toolbarHost.Visibility = Visibility.Visible;
        _toolbarHost.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
        var toolbarSize = new SizeD(_toolbarHost.DesiredSize.Width * _scale, _toolbarHost.DesiredSize.Height * _scale);
        PlaceInView(_toolbarHost, _selection.ToolbarOrigin(toolbarSize, Gap * _scale));
    }

    private void PlaceInView(FrameworkElement element, PointD imagePoint)
    {
        Canvas.SetLeft(element, imagePoint.X / _scale);
        Canvas.SetTop(element, imagePoint.Y / _scale);
    }

    // ---------- Pointer ----------

    private PointD ImagePoint(PointerRoutedEventArgs e)
    {
        var p = e.GetCurrentPoint(_canvas).Position;
        return new PointD(p.X * _scale, p.Y * _scale);
    }

    private void OnPointerPressed(object sender, PointerRoutedEventArgs e)
    {
        var point = e.GetCurrentPoint(_canvas);
        if (!point.Properties.IsLeftButtonPressed) return;
        CommitTextEditor();
        _canvas.Focus(FocusState.Programmatic);
        var p = ImagePoint(e);
        if (_editing)
        {
            _interaction.BoundsOverride = _selection.Rect;
            double annotationScale = 1; // the overlay shows the image at its real size
            if (!_interaction.PointerPressed(p, _scale, annotationScale)) return;
        }
        else
        {
            _selection.Begin(p, _scale);
        }
        _pointerDown = true;
        _canvas.CapturePointer(e.Pointer);
        LayoutChrome();
        _canvas.Invalidate();
        e.Handled = true;
    }

    private void OnPointerMoved(object sender, PointerRoutedEventArgs e)
    {
        if (!_pointerDown) return;
        var p = ImagePoint(e);
        if (_editing) _interaction.PointerMoved(p);
        else
        {
            _selection.Drag(p);
            LayoutChrome();
        }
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
        if (_editing) _interaction.PointerReleased();
        else _selection.End();
        LayoutChrome();
        _canvas.Invalidate();
    }

    private void OnDoubleTapped(object sender, DoubleTappedRoutedEventArgs e)
    {
        if (!_editing) return;
        var p = e.GetPosition(_canvas);
        _interaction.DoubleClicked(new PointD(p.X * _scale, p.Y * _scale));
    }

    private void BeginEditing()
    {
        if (_selection.Rect.IsEmpty) return;
        _editing = true;
        _interaction.BoundsOverride = _selection.Rect;
        _root.SetCursor(_doc.Tool == AnnotationTool.Select ? InputSystemCursorShape.Arrow : InputSystemCursorShape.Cross);
        LayoutChrome();
        _canvas.Invalidate();
        _canvas.Focus(FocusState.Programmatic);
    }

    // ---------- Text annotations ----------

    private void OnTextRequested(PointD at, Annotation? editing)
    {
        CommitTextEditor();
        double fontSize = (editing?.FontSize ?? _doc.FontSize) / _scale;
        var color = editing?.Color ?? _doc.Color;
        var box = new TextBox
        {
            Text = editing?.Text ?? "",
            FontSize = Math.Max(8, fontSize),
            FontFamily = new FontFamily(Win2DPainter.FontFamily),
            Foreground = new SolidColorBrush(Ui.ToColor(color)),
            MinWidth = 120,
            PlaceholderText = "Type, then press Enter",
            AcceptsReturn = false,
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
        _chrome.Children.Add(box);
        PlaceInView(box, at.Offset(-6 * _scale, -6 * _scale));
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
        _canvas.Focus(FocusState.Programmatic);
    }

    // ---------- Keyboard ----------

    private void OnPreviewKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (_textEditor is not null) return; // the text box handles its own keys
        bool ctrl = Ui.CtrlDown, shift = Ui.ShiftDown, alt = Ui.AltDown;
        switch (e.Key)
        {
            case VirtualKey.Escape:
                if (_pointerDown)
                {
                    // Escape while dragging abandons the drag; Escape again closes the selection.
                    if (_editing) _interaction.CancelDrag();
                    else _selection.CancelDrag();
                    _pointerDown = false;
                    _canvas.ReleasePointerCaptures();
                    LayoutChrome();
                    _canvas.Invalidate();
                }
                else Cancel();
                break;
            case VirtualKey.Enter:
                _ = CompleteAsync(_app.Settings.RegionReturn);
                break;
            case VirtualKey.C when ctrl && !alt && !shift:
                _ = CopyAsync(closeAfter: false);
                break;
            case VirtualKey.S when ctrl:
                _ = CompleteAsync(RegionReturnBehavior.Save);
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
            case VirtualKey.Left:
            case VirtualKey.Right:
            case VirtualKey.Up:
            case VirtualKey.Down:
                if (_editing || !_selection.HasSelection) { Shell.Beep(); break; }
                int step = shift ? 10 : 1;
                int dx = e.Key == VirtualKey.Left ? -step : e.Key == VirtualKey.Right ? step : 0;
                int dy = e.Key == VirtualKey.Up ? -step : e.Key == VirtualKey.Down ? step : 0;
                if (!_selection.Nudge(dx, dy, resize: alt)) Shell.Beep();
                LayoutChrome();
                _canvas.Invalidate();
                break;
            default:
                return;
        }
        e.Handled = true;
    }

    // ---------- Finishing ----------

    private RectI SelectedPixels() => _selection.PixelRect;

    private PixelBuffer? RenderSelection()
    {
        var rect = SelectedPixels();
        if (rect.IsEmpty)
        {
            Shell.Beep();
            SetStatus("Drag to select a region first.");
            return null;
        }
        try
        {
            return ImageExport.Render(_doc, rect);
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
            SetStatus(ex.Message);
            return null;
        }
    }

    private void SaveToHistoryOnce()
    {
        if (_historySaved) return;
        var rect = SelectedPixels();
        if (rect.IsEmpty) return;
        _historySaved = true;
        _app.AddToHistory(_image.Crop(rect), "Region");
    }

    private async Task CopyAsync(bool closeAfter)
    {
        CommitTextEditor();
        if (RenderSelection() is not { } image) return;
        if (!_app.CopyImage(image, out var problem))
        {
            SetStatus(problem);
            return;
        }
        SaveToHistoryOnce();
        _app.SetLastCapture(image, "Region");
        _doc.MarkExported(_doc.Revision);
        if (closeAfter) CloseOverlay();
        else SetStatus($"Copied {image.Width} × {image.Height}.");
        await Task.CompletedTask;
    }

    private async Task CompleteAsync(RegionReturnBehavior behavior)
    {
        CommitTextEditor();
        switch (behavior)
        {
            case RegionReturnBehavior.Edit:
                var rect = SelectedPixels();
                if (rect.IsEmpty) { Shell.Beep(); return; }
                SaveToHistoryOnce();
                // The editor gets the unannotated area plus the annotations, which stay editable there.
                var annotations = _doc.Annotations.Select(a => a.Moved(-rect.X, -rect.Y)).ToList();
                CloseOverlay();
                _app.OpenEditor(_image.Crop(rect), annotations, null);
                break;

            case RegionReturnBehavior.Save:
                if (RenderSelection() is not { } toSave) return;
                SaveToHistoryOnce();
                var path = await _app.SaveImageAsAsync(toSave, _hwnd);
                if (path is null) { _canvas.Focus(FocusState.Programmatic); return; }
                _app.SetLastCapture(toSave, "Region");
                CloseOverlay();
                break;

            default:
                await CopyAsync(closeAfter: true);
                break;
        }
    }

    private void Cancel() => CloseOverlay();

    private void SetStatus(string text) => _status.Text = text;

    private void CloseOverlay()
    {
        if (_closing) return;
        _closing = true;
        Close();
    }

    private void OnClosed(object sender, WindowEventArgs args)
    {
        _closing = true;
        _canvas.RemoveFromVisualTree();
        _cache.Dispose();
        _background?.Dispose();
        _background = null;
        Finished?.Invoke();
    }

    private static Button ActionButton(string text, string? glyph, Action click, bool accent = false)
    {
        var button = Ui.Button(text, glyph, click, accent);
        button.IsTabStop = false;
        button.AllowFocusOnInteraction = false;
        return button;
    }

    private static void AddToRow(Grid grid, FrameworkElement element, int column)
    {
        Grid.SetColumn(element, column);
        grid.Children.Add(element);
    }
}
