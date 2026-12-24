using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using SimpleScreenShot.Core;
using SimpleScreenShot.Platform;
using Windows.Storage.Pickers;
using Windows.System;

namespace SimpleScreenShot;

/// <summary>
/// Screenshot History: a thumbnail grid with search and multi-select (Ctrl-click, Shift-click, Ctrl+A).
/// Open in the editor, copy, save copies to a folder, show in File Explorer or delete several at once.
/// </summary>
internal sealed class HistoryPage : UserControl, IRefreshable
{
    private readonly AppController _app;
    private readonly GridView _grid;
    private readonly TextBox _search;
    private readonly TextBlock _count = Ui.Note("");
    private readonly TextBlock _empty = Ui.Note("");
    private readonly TextBlock _status = Ui.Note("");
    private readonly Button _open, _copy, _save, _show, _delete;
    private bool _dirty = true;

    public HistoryPage(AppController app)
    {
        _app = app;
        _search = new TextBox { PlaceholderText = "Search by date, size or type", Width = 280 };
        _search.TextChanged += (_, _) => Rebuild();
        _open = Ui.Button("Open in Editor", "\uE70F", OpenSelected, accent: true);
        _copy = Ui.Button("Copy", "\uE8C8", CopySelected);
        _save = Ui.Button("Save Copies…", "\uE792", () => _ = SaveSelectedAsync());
        _show = Ui.Button("Show in Folder", "\uE838", ShowSelected);
        _delete = Ui.Button("Delete", "\uE74D", () => _ = DeleteSelectedAsync());

        _grid = new GridView
        {
            SelectionMode = ListViewSelectionMode.Extended,
            IsItemClickEnabled = false,
            Margin = new Thickness(0, 8, 0, 0),
        };
        _grid.SelectionChanged += (_, _) => UpdateButtons();
        _grid.DoubleTapped += (_, _) => OpenSelected();
        _grid.KeyDown += (_, e) =>
        {
            if (e.Key == VirtualKey.Delete) { _ = DeleteSelectedAsync(); e.Handled = true; }
            else if (e.Key == VirtualKey.Enter) { OpenSelected(); e.Handled = true; }
        };

        var header = new StackPanel { Spacing = 8, Padding = new Thickness(32, 24, 32, 0) };
        header.Children.Add(Ui.Title("Screenshots"));
        header.Children.Add(Ui.Note("Your recent captures, kept on this PC as originals without annotations. Ctrl-click or Shift-click to select several."));
        var toolbar = Ui.HStack(8, _search, _open, _copy, _save, _show, _delete);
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
        var gridHost = new Border { Child = _grid, Padding = new Thickness(28, 0, 28, 16) };
        Grid.SetRow(gridHost, 1);
        root.Children.Add(gridHost);
        Content = root;

        app.History.Changed += (_, _) =>
        {
            _dirty = true;
            if (IsLoaded) Rebuild();
        };
        Loaded += (_, _) => { if (_dirty) Rebuild(); };
    }

    public void Refresh()
    {
        if (_dirty) Rebuild();
        UpdateButtons();
    }

    private void Rebuild()
    {
        _dirty = false;
        var selectedIds = Selected().Select(e => e.Id).ToHashSet();
        _grid.Items.Clear();
        var entries = _app.History.Search(_search.Text);
        foreach (var entry in entries)
        {
            var item = new GridViewItem { Tag = entry, Content = Tile(entry), Margin = new Thickness(4) };
            _grid.Items.Add(item);
            if (selectedIds.Contains(entry.Id)) _grid.SelectedItems.Add(item);
        }
        int total = _app.History.Entries.Count;
        _count.Text = total == 0 ? "" : entries.Count == total ? $"{total} screenshots" : $"{entries.Count} of {total} screenshots";
        _empty.Text = !_app.Settings.HistoryEnabled
            ? "Screenshot history is off. Turn it on in Settings → Screenshot history."
            : total == 0 ? "No screenshots yet. Captures appear here." : entries.Count == 0 ? "Nothing matches your search." : "";
        _empty.Visibility = _empty.Text.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        UpdateButtons();
    }

    private UIElement Tile(ScreenshotEntry entry)
    {
        var image = new Image
        {
            Width = 200,
            Height = 120,
            Stretch = Stretch.Uniform,
            Source = new BitmapImage { DecodePixelWidth = 400, UriSource = new Uri(_app.History.PathFor(entry)) },
        };
        var panel = Ui.VStack(4,
            new Border { Child = image, CornerRadius = new CornerRadius(4), Background = Ui.CardBackground },
            Ui.Text(Ui.TimeText(entry.CreatedAt), 12),
            Ui.Text($"{entry.Source} · {entry.SizeText}", 11, secondary: true));
        panel.Width = 200;
        panel.Margin = new Thickness(4);
        Ui.Tip(panel, $"{entry.Source}, {entry.SizeText} px, {entry.CreatedAt.LocalDateTime:f}");
        return panel;
    }

    private List<ScreenshotEntry> Selected() =>
        _grid.SelectedItems.OfType<GridViewItem>().Select(i => i.Tag).OfType<ScreenshotEntry>().ToList();

    private void UpdateButtons()
    {
        int count = Selected().Count;
        _open.IsEnabled = count == 1;
        _copy.IsEnabled = count == 1;
        _save.IsEnabled = count > 0;
        _show.IsEnabled = count > 0;
        _delete.IsEnabled = count > 0;
    }

    private void OpenSelected()
    {
        if (Selected() is [var entry]) _app.OpenHistoryEntryInEditor(entry);
    }

    private void CopySelected()
    {
        if (Selected() is not [var entry]) return;
        try
        {
            var image = Png.Decode(File.ReadAllBytes(_app.History.PathFor(entry)));
            _status.Text = _app.CopyImage(image, out var problem) ? "Copied to the clipboard." : problem;
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
            _status.Text = "Could not copy: " + ex.Message;
        }
    }

    private void ShowSelected()
    {
        var entries = Selected();
        if (entries.Count == 0) return;
        try { Shell.ShowInExplorer(_app.History.PathFor(entries[0])); }
        catch (Exception ex) { ErrorLog.Write(ex); }
    }

    private async Task SaveSelectedAsync()
    {
        var entries = Selected();
        if (entries.Count == 0) return;
        try
        {
            var picker = new FolderPicker { SuggestedStartLocation = PickerLocationId.PicturesLibrary };
            picker.FileTypeFilter.Add("*");
            WinRT.Interop.InitializeWithWindow.Initialize(picker, _app.MainWindow.Hwnd);
            var folder = await picker.PickSingleFolderAsync();
            if (folder is null) return;
            foreach (var entry in entries)
            {
                var stem = FileNaming.Stem(entry.CreatedAt.LocalDateTime, _app.Settings.FilenameFormat);
                File.Copy(_app.History.PathFor(entry), FileNaming.UniquePath(folder.Path, stem, ".png"));
            }
            _status.Text = entries.Count == 1 ? $"Saved a copy in {folder.Path}." : $"Saved {entries.Count} copies in {folder.Path}.";
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
            _status.Text = "Could not save: " + ex.Message;
        }
    }

    private async Task DeleteSelectedAsync()
    {
        var entries = Selected();
        if (entries.Count == 0 || XamlRoot is null) return;
        var dialog = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = entries.Count == 1 ? "Delete this screenshot?" : $"Delete {entries.Count} screenshots?",
            Content = "They're removed from Screenshot History. Copies you saved elsewhere are not affected.",
            PrimaryButtonText = "Delete",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Close,
        };
        try
        {
            if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
            _app.History.Delete(entries.Select(e => e.Id));
            _status.Text = entries.Count == 1 ? "Deleted 1 screenshot." : $"Deleted {entries.Count} screenshots.";
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
        }
    }
}
