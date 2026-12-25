using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using SimpleScreenShot.Core;

namespace SimpleScreenShot;

/// <summary>
/// The slim, clearly labelled ad at the bottom of the main window, rotating every 30 seconds (paused while
/// the pointer is over it or its info is open), with "About This Ad" and "Report This Ad…". Ads are
/// bundled; nothing is downloaded or tracked. The Donate menu sits on the right (not in the Store build).
/// </summary>
internal sealed class AdBar : UserControl
{
    private readonly AdRotation _rotation = new(SponsoredAd.All(AppController.IsStoreBuild));
    private readonly Button _adButton;
    private readonly Flyout _info;
    private readonly Microsoft.UI.Dispatching.DispatcherQueueTimer _timer;

    public AdBar(AppController app)
    {
        _adButton = new Button
        {
            Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent),
            BorderThickness = new Thickness(0),
            Padding = new Thickness(6, 4, 6, 4),
            HorizontalContentAlignment = HorizontalAlignment.Left,
            HorizontalAlignment = HorizontalAlignment.Stretch,
        };
        _adButton.Click += (_, _) => { if (_rotation.Current is { } ad) AppController.OpenLink(ad.Url); };
        _adButton.PointerEntered += (_, _) => _rotation.IsPaused = true;
        _adButton.PointerExited += (_, _) => _rotation.IsPaused = _info?.IsOpen ?? false;

        var context = new MenuFlyout();
        var about = new MenuFlyoutItem { Text = "About This Ad" };
        about.Click += (_, _) => ShowInfo();
        var report = new MenuFlyoutItem { Text = "Report This Ad…" };
        report.Click += (_, _) => { if (_rotation.Current is { } ad) AppController.OpenLink(ad.ReportUrl); };
        context.Items.Add(about);
        context.Items.Add(report);
        _adButton.ContextFlyout = context;

        var reportButton = new Button { Content = "Report This Ad…" };
        reportButton.Click += (_, _) =>
        {
            _info!.Hide();
            if (_rotation.Current is { } ad) AppController.OpenLink(ad.ReportUrl);
        };
        var infoText = new TextBlock { Text = SponsoredAd.AboutText, TextWrapping = TextWrapping.WrapWholeWords, Foreground = Ui.SecondaryText };
        var reportText = new TextBlock
        {
            Text = $"To report an ad, click Report This Ad… or email {SupportLinks.Email}.",
            TextWrapping = TextWrapping.WrapWholeWords,
            Foreground = Ui.SecondaryText,
            IsTextSelectionEnabled = true,
        };
        _info = new Flyout
        {
            Content = new StackPanel
            {
                Width = 300,
                Spacing = 10,
                Children = { Ui.Text("About This Ad", 15, bold: true), infoText, reportText, reportButton },
            },
        };
        _info.Opened += (_, _) => _rotation.IsPaused = true;
        _info.Closed += (_, _) => _rotation.IsPaused = false;

        var infoButton = Ui.IconButton("\uE946", "About this ad", null, 14);
        infoButton.Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent);
        infoButton.BorderThickness = new Thickness(0);
        infoButton.Flyout = _info;

        var grid = new Grid { Padding = new Thickness(12, 4, 12, 6), ColumnSpacing = 6 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.Children.Add(_adButton);
        Grid.SetColumn(infoButton, 1);
        grid.Children.Add(infoButton);

        if (!AppController.IsStoreBuild)
        {
            var donate = new DropDownButton { Content = Ui.Label("Donate", "\uEB51"), Margin = new Thickness(8, 0, 0, 0) };
            var menu = new MenuFlyout();
            menu.Items.Add(MenuItem("Ko-fi", () => AppController.OpenLink(SupportLinks.KoFi)));
            menu.Items.Add(MenuItem("Razorpay (UPI, cards)", () => AppController.OpenLink(SupportLinks.Razorpay)));
            menu.Items.Add(MenuItem("BlueTEXT Support", () => AppController.OpenLink(SupportLinks.BlueTextSupport)));
            menu.Items.Add(new MenuFlyoutSeparator());
            menu.Items.Add(MenuItem($"Copy UPI ID ({SupportLinks.Upi})", () => app.CopyText(SupportLinks.Upi)));
            donate.Flyout = menu;
            Ui.Tip(donate, "Support SimpleScreenShot");
            Grid.SetColumn(donate, 2);
            grid.Children.Add(donate);
        }

        Content = new Border
        {
            Child = grid,
            BorderBrush = Ui.CardStroke,
            BorderThickness = new Thickness(0, 1, 0, 0),
        };

        _timer = Microsoft.UI.Dispatching.DispatcherQueue.GetForCurrentThread().CreateTimer();
        _timer.Interval = AdRotation.Interval;
        _timer.IsRepeating = true;
        _timer.Tick += (_, _) => { if (_rotation.Tick()) ShowAd(); };
        Loaded += (_, _) => _timer.Start();
        Unloaded += (_, _) => _timer.Stop();
        ShowAd();
    }

    private void ShowInfo() => _info.ShowAt(_adButton);

    private void ShowAd()
    {
        if (_rotation.Current is not { } ad)
        {
            Visibility = Visibility.Collapsed;
            return;
        }
        var pill = new Border
        {
            Child = new TextBlock { Text = "Ad", FontSize = 10, FontWeight = FontWeights.SemiBold, Foreground = Ui.SecondaryText },
            BorderBrush = Ui.SecondaryText,
            BorderThickness = new Thickness(0.5),
            CornerRadius = new CornerRadius(7),
            Padding = new Thickness(5, 0, 5, 1),
            VerticalAlignment = VerticalAlignment.Center,
        };
        UIElement mark = ad.Logo is { } logo && File.Exists(AppPaths.AssetPath(Path.Combine("Sponsors", logo)))
            ? new Image { Height = 16, Source = new BitmapImage(new Uri(AppPaths.AssetPath(Path.Combine("Sponsors", logo)))) }
            : new FontIcon { Glyph = ad.Glyph, FontSize = 14, Foreground = Ui.Accent };
        var title = new TextBlock { Text = ad.Title, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center };
        var message = new TextBlock
        {
            Text = ad.Message,
            Foreground = Ui.SecondaryText,
            TextTrimming = TextTrimming.CharacterEllipsis,
            VerticalAlignment = VerticalAlignment.Center,
        };
        _adButton.Content = Ui.HStack(8, pill, mark, title, message);
        Ui.Tip(_adButton, ad.Destination);
        AutomationProperties.SetName(_adButton, $"Advertisement: {ad.Title}. {ad.Message}");
        AutomationProperties.SetHelpText(_adButton, ad.Destination);
    }

    private static MenuFlyoutItem MenuItem(string text, Action click)
    {
        var item = new MenuFlyoutItem { Text = text };
        item.Click += (_, _) => click();
        return item;
    }
}
