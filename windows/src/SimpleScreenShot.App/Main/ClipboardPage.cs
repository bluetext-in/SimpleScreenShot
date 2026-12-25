using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using SimpleScreenShot.Core;
using Windows.System;

namespace SimpleScreenShot;

/// <summary>
/// Clipboard History: a searchable, sortable list of what you copy. Select several items to copy them back
/// together, copy their combined text, or delete them.
/// </summary>
internal sealed class ClipboardPage : UserControl, IRefreshable
{
    private readonly AppController _app;
    private readonly ListView _list;
    private readonly TextBox _search;
    private readonly ComboBox _sort;
    private readonly ToggleSwitch _enabled;
    private readonly TextBlock _count = Ui.Note("");
    private readonly TextBlock _status = Ui.Note("");
    private readonly TextBlock _empty = Ui.Note("");
    private readonly Button _copy, _copyText, _delete, _clear;
    private bool _dirty = true;

    public ClipboardPage(AppController app)
    {
        _app = app;
        _enabled = Ui.Toggle(app.Settings.ClipboardHistoryEnabled, on =>
        {
            _app.Settings.ClipboardHistoryEnabled = on;
            _app.SaveSettings();
            _app.UpdateClipboardListening();
            Rebuild();
        });
        _search = new TextBox { PlaceholderText = "Search", Width = 240 };
        _search.TextChanged += (_, _) => Rebuild();
        _sort = Ui.Combo(["Newest first", "Oldest first", "By type"], 0, _ => Rebuild(), 150);
        _copy = Ui.Button("Copy", "\uE8C8", () => Copy(textOnly: false), accent: true, tip: "Copy the selected items back to the clipboard (double-click works too)");
        _copyText = Ui.Button("Copy Text", "\uE8D2", () => Copy(textOnly: true), tip: "Copy the text of the selected items, one per line");
        _delete = Ui.Button("Delete", "\uE74D", DeleteSelected);
        _clear = Ui.Button("Clear All…", null, () => _ = ClearAsync());

        _list = new ListView { SelectionMode = ListViewSelectionMode.Extended, Margin = new Thickness(0, 8, 0, 0) };
        _list.SelectionChanged += (_, _) => UpdateButtons();
        _list.DoubleTapped += (_, _) => Copy(textOnly: false);
        _list.KeyDown += (_, e) =>
        {
            if (e.Key == VirtualKey.Delete) { DeleteSelected(); e.Handled = true; }
            else if (e.Key == VirtualKey.Enter) { Copy(textOnly: false); e.Handled = true; }
        };

        var header = new StackPanel { Spacing = 8, Padding = new Thickness(32, 24, 32, 0) };
        header.Children.Add(Ui.Title("Clipboard"));
        header.Children.Add(Ui.SettingRow("Record clipboard history", _enabled,
            "Stays on this PC. Copied passwords can end up here; items that apps mark as private are skipped. Files are kept as references, not copies."));
        var toolbar = Ui.HStack(8, _search, _sort, _copy, _copyText, _delete, _clear);
        header.Children.Add(new ScrollViewer
        {
            Content = toolbar,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
            VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
            HorizontalScrollMode = ScrollMode.Auto,
            VerticalScrollMode = ScrollMode.Disabled,
            Margin = new Thickness(0, 8, 0, 0),
        });
        header.Children.Add(Ui.HStack(16, _count, _status));
        header.Children.Add(_empty);

        var root = new Grid();
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        root.Children.Add(header);
        var listHost = new Border { Child = _list, Padding = new Thickness(20, 0, 20, 16) };
        Grid.SetRow(listHost, 1);
        root.Children.Add(listHost);
        Content = root;

        app.Clipboard.Changed += (_, _) =>
        {
            _dirty = true;
            if (IsLoaded) Rebuild();
        };
        Loaded += (_, _) => { if (_dirty) Rebuild(); };
    }

    public void Refresh()
    {
        _enabled.IsOn = _app.Settings.ClipboardHistoryEnabled;
        if (_dirty) Rebuild();
        UpdateButtons();
    }

    private void Rebuild()
    {
        _dirty = false;
        var selected = Selected().Select(e => e.Id).ToHashSet();
        _list.Items.Clear();
        var sort = _sort.SelectedIndex switch { 1 => ClipboardSort.Oldest, 2 => ClipboardSort.Kind, _ => ClipboardSort.Newest };
        var entries = _app.Clipboard.Query(_search.Text, sort);
        foreach (var entry in entries)
        {
            var item = new ListViewItem { Tag = entry, Content = Row(entry), Padding = new Thickness(12, 6, 12, 6) };
            _list.Items.Add(item);
            if (selected.Contains(entry.Id)) _list.SelectedItems.Add(item);
        }
        int total = _app.Clipboard.Entries.Count;
        _count.Text = total == 0 ? "" : entries.Count == total ? $"{total} items" : $"{entries.Count} of {total} items";
        _status.Text = _app.ClipboardStatus ?? "";
        _empty.Text = !_app.Settings.ClipboardHistoryEnabled ? "Clipboard history is off."
            : total == 0 ? "Nothing yet. Things you copy appear here." : entries.Count == 0 ? "Nothing matches your search." : "";
        _empty.Visibility = _empty.Text.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        UpdateButtons();
    }

    private UIElement Row(ClipboardEntry entry)
    {
        UIElement leading;
        if (entry.Kind == ClipboardKind.Image && _app.Clipboard.ImagePath(entry) is { } path && File.Exists(path))
        {
            leading = new Image
            {
                Width = 64,
                Height = 40,
                Stretch = Stretch.Uniform,
                Source = new BitmapImage { DecodePixelWidth = 128, UriSource = new Uri(path) },
            };
        }
        else
        {
            leading = new Border
            {
                Width = 64,
                Child = Ui.Icon(entry.Kind == ClipboardKind.Files ? "\uE8B7" : "\uE8D2", 20),
            };
        }
        string detail = entry.Kind switch
        {
            ClipboardKind.Text => $"{entry.CharacterCount:N0} characters",
            ClipboardKind.Image => $"Image · {entry.ImageWidth} × {entry.ImageHeight}",
            _ => entry.Files.Length == 1 ? entry.Files[0] : $"{entry.Files.Length} files",
        };
        var title = new TextBlock
        {
            Text = entry.Kind == ClipboardKind.Text ? entry.Preview.Replace('\n', ' ').Replace('\t', ' ') : entry.Title,
            MaxLines = 2,
            TextWrapping = TextWrapping.Wrap,
            TextTrimming = TextTrimming.CharacterEllipsis,
        };
        var grid = new Grid { ColumnSpacing = 12 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.Children.Add(leading);
        var text = Ui.VStack(2, title, Ui.Text($"{Ui.TimeText(entry.CopiedAt)} · {detail}", 12, secondary: true));
        Grid.SetColumn(text, 1);
        grid.Children.Add(text);
        return grid;
    }

    private List<ClipboardEntry> Selected() =>
        _list.SelectedItems.OfType<ListViewItem>().Select(i => i.Tag).OfType<ClipboardEntry>().ToList();

    private void UpdateButtons()
    {
        var selected = Selected();
        _copy.IsEnabled = selected.Count > 0;
        _copyText.IsEnabled = selected.Any(e => e.Kind != ClipboardKind.Image);
        _delete.IsEnabled = selected.Count > 0;
        _clear.IsEnabled = _app.Clipboard.Entries.Count > 0;
    }

    private void Copy(bool textOnly)
    {
        var selected = Selected();
        if (selected.Count == 0) return;
        var problem = _app.CopyClipboardEntries(selected, textOnly);
        _status.Text = problem ?? (selected.Count == 1 ? "Copied." : $"Copied {selected.Count} items.");
    }

    private void DeleteSelected()
    {
        var selected = Selected();
        if (selected.Count == 0) return;
        _app.Clipboard.Delete(selected.Select(e => e.Id));
        _status.Text = selected.Count == 1 ? "Deleted 1 item." : $"Deleted {selected.Count} items.";
    }

    private async Task ClearAsync()
    {
        if (XamlRoot is null) return;
        var dialog = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = "Clear clipboard history?",
            Content = "Every item in the list is deleted from this PC. What's on the clipboard right now stays.",
            PrimaryButtonText = "Clear",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Close,
        };
        try
        {
            if (await dialog.ShowAsync() == ContentDialogResult.Primary) _app.Clipboard.Clear();
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
        }
    }
}
