using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using ToggleButton = Microsoft.UI.Xaml.Controls.Primitives.ToggleButton;
using Microsoft.UI.Xaml.Media;
using SimpleScreenShot.Core;

namespace SimpleScreenShot;

/// <summary>
/// The annotation tools, colors, stroke and text size, and undo/redo, laid out like the Mac app's toolbar.
/// Used inside the region selection and in the editor window. Controls don't take keyboard focus, so
/// Return, Escape and the arrow keys keep working on the canvas.
/// </summary>
internal sealed class AnnotationToolbar : UserControl
{
    private readonly AnnotationDocument _doc;
    private readonly Dictionary<AnnotationTool, ToggleButton> _toolButtons = [];
    private readonly List<(Button Button, ArgbColor Color)> _swatches = [];
    private readonly Button _undo;
    private readonly Button _redo;
    private readonly Slider _stroke;
    private readonly Slider _textSize;
    private bool _updating;

    public AnnotationToolbar(AnnotationDocument document, IReadOnlyList<AnnotationTool> tools)
    {
        _doc = document;

        var toolRow = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 2 };
        foreach (var tool in tools)
        {
            var button = new ToggleButton
            {
                Content = Ui.VStack(2, Ui.Icon(tool.Glyph(), 16, tool.GlyphRotation()), CaptionText(tool.Caption())),
                Padding = new Thickness(4, 5, 4, 4),
                MinWidth = 50,
                IsTabStop = false,
                AllowFocusOnInteraction = false,
            };
            ((StackPanel)button.Content).HorizontalAlignment = HorizontalAlignment.Center;
            Ui.Tip(button, tool.Hint());
            AutomationProperties.SetName(button, tool.Caption());
            var chosen = tool;
            button.Click += (_, _) =>
            {
                _doc.Tool = chosen;
                ToolChosen?.Invoke(chosen);
                Refresh();
            };
            _toolButtons[tool] = button;
            toolRow.Children.Add(button);
        }

        var styleRow = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        foreach (var (name, color) in ArgbColor.Swatches)
        {
            var swatch = new Button
            {
                Width = 22,
                Height = 22,
                Padding = new Thickness(0),
                MinWidth = 0,
                MinHeight = 0,
                CornerRadius = new CornerRadius(11),
                Background = new SolidColorBrush(Ui.ToColor(color)),
                BorderBrush = Ui.CardStroke,
                BorderThickness = new Thickness(1),
                IsTabStop = false,
                AllowFocusOnInteraction = false,
                VerticalAlignment = VerticalAlignment.Center,
            };
            Ui.Tip(swatch, $"{name} annotation color");
            AutomationProperties.SetName(swatch, $"{name} annotation color");
            var c = color;
            swatch.Click += (_, _) =>
            {
                _doc.Color = c;
                StyleChanged?.Invoke();
                Refresh();
            };
            _swatches.Add((swatch, color));
            styleRow.Children.Add(swatch);
        }

        _stroke = MakeSlider(AnnotationDocument.MinThickness, AnnotationDocument.MaxThickness, _doc.Thickness, "Line thickness", v =>
        {
            _doc.Thickness = v;
            StyleChanged?.Invoke();
        });
        _textSize = MakeSlider(AnnotationDocument.MinFontSize, AnnotationDocument.MaxFontSize, _doc.FontSize, "Text size for the Text tool", v =>
        {
            _doc.FontSize = v;
            StyleChanged?.Invoke();
        });
        styleRow.Children.Add(Spacer(6));
        styleRow.Children.Add(CaptionText("Stroke", 12));
        styleRow.Children.Add(_stroke);
        styleRow.Children.Add(CaptionText("Text", 12));
        styleRow.Children.Add(_textSize);

        _undo = SmallIconButton("\uE7A7", "Undo (Ctrl+Z)", () => _doc.Undo());
        _redo = SmallIconButton("\uE7A6", "Redo (Ctrl+Y)", () => _doc.Redo());
        styleRow.Children.Add(Spacer(6));
        styleRow.Children.Add(_undo);
        styleRow.Children.Add(_redo);

        Content = new StackPanel
        {
            Spacing = 6,
            Children =
            {
                new ScrollViewer
                {
                    Content = toolRow,
                    HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
                    VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
                    HorizontalScrollMode = ScrollMode.Auto,
                    VerticalScrollMode = ScrollMode.Disabled,
                },
                new ScrollViewer
                {
                    Content = styleRow,
                    HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
                    VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
                    HorizontalScrollMode = ScrollMode.Auto,
                    VerticalScrollMode = ScrollMode.Disabled,
                },
            },
        };

        _doc.Changed += OnDocumentChanged;
        Unloaded += (_, _) => _doc.Changed -= OnDocumentChanged;
        Refresh();
    }

    /// <summary>A tool button was clicked (the region selection starts editing).</summary>
    public event Action<AnnotationTool>? ToolChosen;

    /// <summary>The color, stroke or text size changed (to remember them as defaults).</summary>
    public event Action? StyleChanged;

    private void OnDocumentChanged(object? sender, EventArgs e) => Refresh();

    public void Refresh()
    {
        _updating = true;
        foreach (var (tool, button) in _toolButtons) button.IsChecked = tool == _doc.Tool;
        foreach (var (button, color) in _swatches)
        {
            bool selected = color == _doc.Color;
            button.BorderThickness = new Thickness(selected ? 3 : 1);
            button.BorderBrush = selected ? Ui.Accent : Ui.CardStroke;
        }
        _undo.IsEnabled = _doc.CanUndo;
        _redo.IsEnabled = _doc.CanRedo;
        if (Math.Abs(_stroke.Value - _doc.Thickness) > 0.01) _stroke.Value = _doc.Thickness;
        if (Math.Abs(_textSize.Value - _doc.FontSize) > 0.01) _textSize.Value = _doc.FontSize;
        _updating = false;
    }

    private Slider MakeSlider(double min, double max, double value, string tip, Action<double> changed)
    {
        var slider = new Slider
        {
            Minimum = min,
            Maximum = max,
            Value = value,
            StepFrequency = 1,
            Width = 80,
            IsTabStop = false,
            AllowFocusOnInteraction = false,
            VerticalAlignment = VerticalAlignment.Center,
        };
        Ui.Tip(slider, tip);
        AutomationProperties.SetName(slider, tip);
        slider.ValueChanged += (_, e) =>
        {
            if (!_updating) changed(e.NewValue);
        };
        return slider;
    }

    private static Button SmallIconButton(string glyph, string name, Action click)
    {
        var button = Ui.IconButton(glyph, name, click, 14);
        button.IsTabStop = false;
        button.AllowFocusOnInteraction = false;
        button.VerticalAlignment = VerticalAlignment.Center;
        return button;
    }

    private static TextBlock CaptionText(string text, double size = 11) => new()
    {
        Text = text,
        FontSize = size,
        HorizontalAlignment = HorizontalAlignment.Center,
        VerticalAlignment = VerticalAlignment.Center,
    };

    private static Border Spacer(double width) => new() { Width = width };
}
