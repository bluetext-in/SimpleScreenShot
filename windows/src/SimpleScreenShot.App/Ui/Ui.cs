using Microsoft.UI;
using Microsoft.UI.Input;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using SimpleScreenShot.Core;
using Windows.System;
using Windows.UI.Core;

namespace SimpleScreenShot;

/// <summary>Small helpers for building the C# user interface with standard WinUI controls.</summary>
internal static class Ui
{
    public static Windows.UI.Color ToColor(ArgbColor c) => ColorHelper.FromArgb(c.A, c.R, c.G, c.B);

    /// <summary>A theme brush by key, or a fallback if this Windows App SDK version doesn't have it.</summary>
    public static Brush ThemeBrush(string key, ArgbColor fallback)
    {
        try
        {
            if (Application.Current.Resources[key] is Brush brush) return brush;
        }
        catch (Exception)
        {
            // Missing key: use the fallback.
        }
        return new SolidColorBrush(ToColor(fallback));
    }

    public static Style? ThemeStyle(string key)
    {
        try
        {
            return Application.Current.Resources[key] as Style;
        }
        catch (Exception)
        {
            return null;
        }
    }

    public static Brush SecondaryText => ThemeBrush("TextFillColorSecondaryBrush", new ArgbColor(255, 110, 110, 110));
    public static Brush CardBackground => ThemeBrush("CardBackgroundFillColorDefaultBrush", new ArgbColor(16, 128, 128, 128));
    public static Brush CardStroke => ThemeBrush("CardStrokeColorDefaultBrush", new ArgbColor(40, 128, 128, 128));
    public static Brush Accent => ThemeBrush("AccentFillColorDefaultBrush", ArgbColor.Blue);

    public static FontIcon Icon(string glyph, double size = 16, double rotation = 0)
    {
        var icon = new FontIcon { Glyph = glyph, FontSize = size };
        if (rotation != 0)
        {
            icon.RenderTransformOrigin = new Windows.Foundation.Point(0.5, 0.5);
            icon.RenderTransform = new RotateTransform { Angle = rotation };
        }
        return icon;
    }

    public static TextBlock Text(string text, double size = 14, bool bold = false, bool secondary = false, bool wrap = false)
    {
        var block = new TextBlock
        {
            Text = text,
            FontSize = size,
            TextWrapping = wrap ? TextWrapping.WrapWholeWords : TextWrapping.NoWrap,
            TextTrimming = wrap ? TextTrimming.None : TextTrimming.CharacterEllipsis,
            VerticalAlignment = VerticalAlignment.Center,
        };
        if (bold) block.FontWeight = FontWeights.SemiBold;
        if (secondary) block.Foreground = SecondaryText;
        return block;
    }

    public static TextBlock Note(string text) => Text(text, 12, secondary: true, wrap: true);

    public static TextBlock Title(string text) => Text(text, 26, bold: true);

    public static TextBlock SectionHeader(string text)
    {
        var header = Text(text, 16, bold: true);
        header.Margin = new Thickness(2, 18, 0, 6);
        return header;
    }

    public static StackPanel HStack(double spacing, params UIElement[] children)
    {
        var panel = new StackPanel { Orientation = Orientation.Horizontal, Spacing = spacing };
        foreach (var child in children) panel.Children.Add(child);
        return panel;
    }

    public static StackPanel VStack(double spacing, params UIElement[] children)
    {
        var panel = new StackPanel { Orientation = Orientation.Vertical, Spacing = spacing };
        foreach (var child in children) panel.Children.Add(child);
        return panel;
    }

    /// <summary>A button with an optional icon; <paramref name="accent"/> uses the accent color (the default action).</summary>
    public static Button Button(string text, string? glyph = null, Action? click = null, bool accent = false, string? tip = null)
    {
        var button = new Button { Content = Label(text, glyph) };
        if (accent && ThemeStyle("AccentButtonStyle") is { } style) button.Style = style;
        if (click is not null) button.Click += (_, _) => click();
        if (tip is not null) Tip(button, tip);
        AutomationProperties.SetName(button, text);
        return button;
    }

    /// <summary>An icon-only button with a tooltip and an accessible name.</summary>
    public static Button IconButton(string glyph, string name, Action? click = null, double size = 16)
    {
        var button = new Button { Content = Icon(glyph, size), Padding = new Thickness(8, 6, 8, 6) };
        if (click is not null) button.Click += (_, _) => click();
        Tip(button, name);
        AutomationProperties.SetName(button, name);
        return button;
    }

    public static UIElement Label(string text, string? glyph)
    {
        if (glyph is null) return new TextBlock { Text = text };
        return HStack(8, Icon(glyph, 14), new TextBlock { Text = text, VerticalAlignment = VerticalAlignment.Center });
    }

    public static void Tip(DependencyObject element, string text) => ToolTipService.SetToolTip(element, text);

    /// <summary>A rounded card like the ones in Windows Settings.</summary>
    public static Border Card(UIElement content, double padding = 16) => new()
    {
        Child = content,
        Padding = new Thickness(padding),
        CornerRadius = new CornerRadius(8),
        Background = CardBackground,
        BorderBrush = CardStroke,
        BorderThickness = new Thickness(1),
    };

    /// <summary>A settings row: label (and optional description) on the left, control on the right.</summary>
    public static Grid SettingRow(string label, UIElement control, string? description = null)
    {
        var grid = new Grid { ColumnSpacing = 16, MinHeight = 40 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var text = VStack(2, Text(label));
        if (description is not null) text.Children.Add(Note(description));
        text.VerticalAlignment = VerticalAlignment.Center;
        grid.Children.Add(text);
        if (control is FrameworkElement element) element.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn((FrameworkElement)control, 1);
        grid.Children.Add(control);
        return grid;
    }

    /// <summary>Several settings rows in one card, separated by thin lines.</summary>
    public static Border SettingsCard(params UIElement[] rows)
    {
        var panel = new StackPanel { Spacing = 0 };
        for (int i = 0; i < rows.Length; i++)
        {
            if (i > 0) panel.Children.Add(new Border { Height = 1, Background = CardStroke, Margin = new Thickness(0, 10, 0, 10) });
            panel.Children.Add(rows[i]);
        }
        return Card(panel);
    }

    public static ComboBox Combo(IEnumerable<string> items, int selected, Action<int> changed, double width = 200)
    {
        var combo = new ComboBox { MinWidth = width };
        foreach (var item in items) combo.Items.Add(item);
        combo.SelectedIndex = Math.Clamp(selected, 0, Math.Max(0, combo.Items.Count - 1));
        combo.SelectionChanged += (_, _) => { if (combo.SelectedIndex >= 0) changed(combo.SelectedIndex); };
        return combo;
    }

    public static ToggleSwitch Toggle(bool on, Action<bool> changed)
    {
        var toggle = new ToggleSwitch { IsOn = on, OnContent = "On", OffContent = "Off" };
        toggle.Toggled += (_, _) => changed(toggle.IsOn);
        return toggle;
    }

    public static bool IsDown(VirtualKey key) =>
        InputKeyboardSource.GetKeyStateForCurrentThread(key).HasFlag(CoreVirtualKeyStates.Down);

    public static bool CtrlDown => IsDown(VirtualKey.Control);
    public static bool ShiftDown => IsDown(VirtualKey.Shift);
    public static bool AltDown => IsDown(VirtualKey.Menu);
    public static bool WinDown => IsDown(VirtualKey.LeftWindows) || IsDown(VirtualKey.RightWindows);

    public static string TimeText(DateTimeOffset time)
    {
        var local = time.LocalDateTime;
        var today = DateTime.Today;
        if (local.Date == today) return "Today " + local.ToString("t");
        if (local.Date == today.AddDays(-1)) return "Yesterday " + local.ToString("t");
        return local.ToString("g");
    }
}

/// <summary>A container that can set the mouse pointer shape (UIElement.ProtectedCursor is protected).</summary>
internal sealed class CursorHost : UserControl
{
    public void SetCursor(InputSystemCursorShape shape)
    {
        ProtectedCursor = InputSystemCursor.Create(shape);
    }
}
