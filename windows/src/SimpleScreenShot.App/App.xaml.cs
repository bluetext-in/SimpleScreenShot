using Microsoft.UI.Xaml;
using SimpleScreenShot.Platform;

namespace SimpleScreenShot;

public partial class App : Application
{
    private SingleInstance? _instance;
    private bool _started;

    public App()
    {
        InitializeComponent();
        UnhandledException += OnUnhandledException;
        TaskScheduler.UnobservedTaskException += (_, e) =>
        {
            ErrorLog.Write(e.Exception);
            e.SetObserved();
        };
        // A tray app keeps running when its windows close; Quit in the tray menu exits it.
        DispatcherShutdownMode = DispatcherShutdownMode.OnExplicitShutdown;
    }

    protected override void OnLaunched(Microsoft.UI.Xaml.LaunchActivatedEventArgs args)
    {
        _instance = new SingleInstance();
        if (!_instance.IsFirst)
        {
            // Already running: ask that copy to show its window, then leave.
            MessageWindow.SignalExistingInstance();
            Exit();
            return;
        }
        try
        {
            AppController.Start(StartedInBackground());
            _started = true;
        }
        catch (Exception ex)
        {
            // Without a tray icon or window the app would be invisible yet block every later launch.
            ErrorLog.Write(ex);
            _instance.Dispose();
            Exit();
        }
    }

    /// <summary>True when Windows started the app at login (Run key argument or MSIX startup task).</summary>
    private static bool StartedInBackground()
    {
        if (Environment.GetCommandLineArgs().Any(a => a.Equals("--background", StringComparison.OrdinalIgnoreCase))) return true;
        try
        {
            var activation = Microsoft.Windows.AppLifecycle.AppInstance.GetCurrent().GetActivatedEventArgs();
            return activation.Kind == Microsoft.Windows.AppLifecycle.ExtendedActivationKind.StartupTask;
        }
        catch (Exception)
        {
            return false;
        }
    }

    private void OnUnhandledException(object sender, Microsoft.UI.Xaml.UnhandledExceptionEventArgs e)
    {
        ErrorLog.Write(e.Exception);
        // Once running, keep the tray app alive; the error is logged for diagnosis. During startup, let it
        // end so the next launch can try again.
        e.Handled = _started;
    }
}

/// <summary>Appends unexpected errors to %LOCALAPPDATA%\BlueTEXT\SimpleScreenShot\errors.log.</summary>
internal static class ErrorLog
{
    public static void Write(Exception? exception)
    {
        if (exception is null) return;
        try
        {
            Directory.CreateDirectory(AppPaths.DataFolder);
            var path = Path.Combine(AppPaths.DataFolder, "errors.log");
            if (File.Exists(path) && new FileInfo(path).Length > 1_000_000) File.Delete(path);
            File.AppendAllText(path, $"[{DateTimeOffset.Now:u}] {exception}{Environment.NewLine}{Environment.NewLine}");
        }
        catch (Exception)
        {
            // Logging must never throw.
        }
    }
}

/// <summary>Where the app keeps its data (redirected into the package folder for the Store build).</summary>
internal static class AppPaths
{
    public static string DataFolder { get; } =
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "BlueTEXT", "SimpleScreenShot");

    public static string SettingsFile => Path.Combine(DataFolder, "settings.json");
    public static string HistoryFolder => Path.Combine(DataFolder, "History");
    public static string ClipboardFolder => Path.Combine(DataFolder, "ClipboardHistory");

    public static string DefaultSaveFolder { get; } =
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), "SimpleScreenShot");

    public static string AssetPath(string name) => Path.Combine(AppContext.BaseDirectory, "Assets", name);
}
