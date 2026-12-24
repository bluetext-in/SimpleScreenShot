using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using SimpleScreenShot.Core;
using SimpleScreenShot.Platform;

namespace SimpleScreenShot;

/// <summary>
/// The main window: Capture, Screenshots (history), Clipboard and Settings, with the slim ad bar at the
/// bottom. Closing it hides it; the app keeps running in the notification area until Quit.
/// </summary>
internal sealed class MainWindow : Window
{
    public const string CapturePageKey = "capture";
    public const string HistoryPageKey = "history";
    public const string ClipboardPageKey = "clipboard";
    public const string SettingsPageKey = "settings";

    private readonly AppController _app;
    private readonly Grid _root;
    private readonly NavigationView _nav;
    private readonly InfoBar _message;
    private readonly InfoBar _updateBar;
    private readonly Dictionary<string, NavigationViewItem> _items = [];
    private readonly CapturePage _capturePage;
    private readonly HistoryPage _historyPage;
    private readonly ClipboardPage _clipboardPage;
    private readonly SettingsPage _settingsPage;
    private bool _allowClose;
    private bool _welcomeShown;
    private bool _sized;

    public MainWindow(AppController app)
    {
        _app = app;
        Title = "SimpleScreenShot";
        ExtendsContentIntoTitleBar = true;
        SystemBackdrop = new MicaBackdrop();

        var titleBar = new Grid { Height = 40, Padding = new Thickness(16, 0, 150, 0), Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent) };
        var icon = new Image { Width = 16, Height = 16, Source = new BitmapImage(new Uri(AppPaths.AssetPath("Square44x44Logo.targetsize-32.png"))) };
        titleBar.Children.Add(Ui.HStack(10, icon, Ui.Text("SimpleScreenShot", 12)));
        SetTitleBar(titleBar);

        _message = new InfoBar { IsOpen = false, IsClosable = true, Margin = new Thickness(16, 0, 16, 8) };
        _updateBar = new InfoBar
        {
            IsOpen = false,
            IsClosable = true,
            Severity = InfoBarSeverity.Informational,
            Title = "An update is available",
            Margin = new Thickness(16, 0, 16, 8),
        };
        var download = new Button { Content = "Download" };
        download.Click += (_, _) => AppController.OpenLink(_app.Settings.LatestReleaseUrl ?? SupportLinks.Releases);
        _updateBar.ActionButton = download;

        _capturePage = new CapturePage(app);
        _historyPage = new HistoryPage(app);
        _clipboardPage = new ClipboardPage(app);
        _settingsPage = new SettingsPage(app);

        _nav = new NavigationView
        {
            PaneDisplayMode = NavigationViewPaneDisplayMode.Left,
            IsBackButtonVisible = NavigationViewBackButtonVisible.Collapsed,
            IsPaneToggleButtonVisible = false,
            IsSettingsVisible = true,
            OpenPaneLength = 200,
        };
        AddItem("Capture", "\uE722", CapturePageKey);
        AddItem("Screenshots", "\uE81C", HistoryPageKey);
        AddItem("Clipboard", "\uE77F", ClipboardPageKey);
        _nav.SelectionChanged += (_, e) =>
        {
            if (e.IsSettingsSelected) SetContent(SettingsPageKey);
            else if (e.SelectedItem is NavigationViewItem { Tag: string key }) SetContent(key);
        };

        _root = new Grid();
        _root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        _root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        _root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        _root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        _root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        AddRow(titleBar, 0);
        AddRow(_updateBar, 1);
        AddRow(_message, 2);
        AddRow(_nav, 3);
        AddRow(new AdBar(app), 4);
        _root.Loaded += (_, _) => MaybeShowWelcome();
        Content = _root;

        Hwnd = WinRT.Interop.WindowNative.GetWindowHandle(this);
        AppWindow.SetIcon(AppPaths.AssetPath("AppIcon.ico"));
        AppWindow.Closing += (sender, args) =>
        {
            if (_allowClose) return;
            args.Cancel = true;
            sender.Hide();
        };

        app.UpdateStateChanged += RefreshUpdateBar;
        RefreshUpdateBar();
        _nav.SelectedItem = _items[CapturePageKey];
    }

    public IntPtr Hwnd { get; }

    public bool IsShown => AppWindow.IsVisible && WindowTools.IsVisible(Hwnd);

    /// <summary>Shows the window (on the given page) and brings it to the front.</summary>
    public void ShowPage(string? key)
    {
        if (key is not null) Navigate(key);
        if (!_sized)
        {
            _sized = true;
            double scale = WindowTools.ScaleFor(Hwnd);
            AppWindow.Resize(new Windows.Graphics.SizeInt32((int)(1040 * scale), (int)(740 * scale)));
        }
        Activate();
        WindowTools.BringToFront(Hwnd);
        if (_root.IsLoaded) MaybeShowWelcome();
    }

    public void Navigate(string key)
    {
        if (key == SettingsPageKey) _nav.SelectedItem = _nav.SettingsItem;
        else if (_items.TryGetValue(key, out var item)) _nav.SelectedItem = item;
    }

    /// <summary>Hides the window for a capture. Returns true if it was showing (so it comes back after).</summary>
    public bool HideForCapture()
    {
        if (!IsShown) return false;
        AppWindow.Hide();
        return true;
    }

    /// <summary>Brings the window back after a capture, showing the latest capture.</summary>
    public void ShowAfterCapture()
    {
        Navigate(CapturePageKey);
        AppWindow.Show();
        WindowTools.BringToFront(Hwnd);
    }

    public void ShowMessage(string title, string message, bool isError)
    {
        _message.Title = title;
        _message.Message = message;
        _message.Severity = isError ? InfoBarSeverity.Error : InfoBarSeverity.Informational;
        _message.IsOpen = true;
        if (!IsShown) ShowPage(null);
    }

    /// <summary>Lets the window really close (when quitting).</summary>
    public void AllowClose() => _allowClose = true;

    private void AddItem(string text, string glyph, string key)
    {
        var item = new NavigationViewItem { Content = text, Icon = new FontIcon { Glyph = glyph }, Tag = key };
        _items[key] = item;
        _nav.MenuItems.Add(item);
    }

    private void AddRow(FrameworkElement element, int row)
    {
        Grid.SetRow(element, row);
        _root.Children.Add(element);
    }

    private void SetContent(string key)
    {
        UserControl page = key switch
        {
            HistoryPageKey => _historyPage,
            ClipboardPageKey => _clipboardPage,
            SettingsPageKey => _settingsPage,
            _ => _capturePage,
        };
        if (page is IRefreshable refreshable) refreshable.Refresh();
        _nav.Content = page;
    }

    private void RefreshUpdateBar()
    {
        if (_app.UpdateAvailable)
        {
            _updateBar.Message = $"SimpleScreenShot {_app.Settings.LatestKnownVersion} is available (you have {_app.Version}).";
            _updateBar.IsOpen = true;
        }
        else
        {
            _updateBar.IsOpen = false;
        }
    }

    /// <summary>The first-run guide. Clipboard history starts recording only after Get Started.</summary>
    private async void MaybeShowWelcome()
    {
        if (_welcomeShown || _app.Settings.OnboardingCompleted || _root.XamlRoot is null) return;
        _welcomeShown = true;
        var keepClipboard = new CheckBox
        {
            Content = "Keep a clipboard history (stays on this PC, can be turned off in Settings)",
            IsChecked = _app.Settings.ClipboardHistoryEnabled,
        };
        var region = _app.Settings.HotkeyFor(HotkeyAction.Region)?.ToString() ?? "your shortcut";
        var content = Ui.VStack(12,
            Ui.Text("Capture a region, a window or your whole screen, mark it up, then copy or save it. Everything stays on this PC: no account, no upload, no tracking.", wrap: true),
            Ui.Text($"Press {region} to select a region (change shortcuts in Settings). SimpleScreenShot keeps running in the notification area next to the clock when you close this window; right-click its icon for everything.", wrap: true),
            keepClipboard);
        var dialog = new ContentDialog
        {
            XamlRoot = _root.XamlRoot,
            Title = "Welcome to SimpleScreenShot",
            Content = content,
            PrimaryButtonText = "Get Started",
            DefaultButton = ContentDialogButton.Primary,
        };
        try
        {
            await dialog.ShowAsync();
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
        }
        _app.Settings.OnboardingCompleted = true;
        _app.Settings.ClipboardHistoryEnabled = keepClipboard.IsChecked == true;
        _app.SaveSettingsNow();
        _app.UpdateClipboardListening();
        _settingsPage.Refresh();
    }
}

/// <summary>Pages that reload their content when shown.</summary>
internal interface IRefreshable
{
    void Refresh();
}
