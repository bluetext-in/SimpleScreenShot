using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace SimpleScreenShot.Platform;

/// <summary>Whether the app runs from an MSIX package (Microsoft Store) or was installed directly.</summary>
public static class PackageInfo
{
    private static readonly Lazy<bool> s_isPackaged = new(() =>
    {
        try
        {
            int length = 0;
            int result = Native.GetCurrentPackageFullName(ref length, null);
            return result != Native.APPMODEL_ERROR_NO_PACKAGE;
        }
        catch (EntryPointNotFoundException)
        {
            return false;
        }
    });

    public static bool IsPackaged => s_isPackaged.Value;
}

/// <summary>
/// Launch at login for the directly installed app, through the per-user Run key. (MSIX packages use a
/// StartupTask declared in Package.appxmanifest instead; the app handles that case.)
/// </summary>
public static class RunAtLogin
{
    private const string KeyPath = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string ValueName = "SimpleScreenShot";

    public static bool IsEnabled()
    {
        using var key = Registry.CurrentUser.OpenSubKey(KeyPath);
        return key?.GetValue(ValueName) is string value && value.Contains(Environment.ProcessPath ?? "\u0000", StringComparison.OrdinalIgnoreCase);
    }

    public static void SetEnabled(bool enabled)
    {
        using var key = Registry.CurrentUser.CreateSubKey(KeyPath, writable: true);
        if (enabled) key.SetValue(ValueName, $"\"{Environment.ProcessPath}\" --background");
        else key.DeleteValue(ValueName, throwOnMissingValue: false);
    }
}

/// <summary>Opening links and folders, and small window tweaks used by the overlay.</summary>
public static class Shell
{
    public static void Open(string target)
    {
        Process.Start(new ProcessStartInfo(target) { UseShellExecute = true });
    }

    public static void ShowInExplorer(string path)
    {
        if (File.Exists(path)) Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{path}\"") { UseShellExecute = true });
        else if (Directory.Exists(path)) Open(path);
    }

    public static void Beep() => Native.MessageBeep(0xFFFFFFFF);
}

/// <summary>Win32 window adjustments for WinUI windows (which are ordinary HWNDs underneath).</summary>
public static class WindowTools
{
    /// <summary>
    /// Turns a window into a borderless, always-on-top popup covering <paramref name="bounds"/> (virtual
    /// screen pixels), without a taskbar button, rounded corners or open/close animations.
    /// </summary>
    public static void MakeOverlay(IntPtr hwnd, Core.RectI bounds)
    {
        // Change only the frame-related bits: WinUI sets other styles (such as WS_EX_NOREDIRECTIONBITMAP
        // for its composition surface) that must stay.
        long style = (long)Native.GetWindowLongPtr(hwnd, Native.GWL_STYLE);
        style &= ~(Native.WS_CAPTION | Native.WS_BORDER | Native.WS_DLGFRAME | Native.WS_SYSMENU | Native.WS_THICKFRAME |
                   Native.WS_MINIMIZEBOX | Native.WS_MAXIMIZEBOX);
        style |= Native.WS_POPUP | Native.WS_CLIPCHILDREN | Native.WS_CLIPSIBLINGS;
        Native.SetWindowLongPtr(hwnd, Native.GWL_STYLE, new IntPtr(style));
        long exStyle = (long)Native.GetWindowLongPtr(hwnd, Native.GWL_EXSTYLE);
        exStyle &= ~(Native.WS_EX_APPWINDOW | Native.WS_EX_DLGMODALFRAME | Native.WS_EX_WINDOWEDGE | Native.WS_EX_CLIENTEDGE | Native.WS_EX_STATICEDGE);
        exStyle |= Native.WS_EX_TOOLWINDOW | Native.WS_EX_TOPMOST;
        Native.SetWindowLongPtr(hwnd, Native.GWL_EXSTYLE, new IntPtr(exStyle));
        int disabled = 1;
        Native.DwmSetWindowAttribute(hwnd, Native.DWMWA_TRANSITIONS_FORCEDISABLED, ref disabled, sizeof(int));
        int corner = Native.DWMWCP_DONOTROUND;
        Native.DwmSetWindowAttribute(hwnd, Native.DWMWA_WINDOW_CORNER_PREFERENCE, ref corner, sizeof(int));
        PlaceOverlay(hwnd, bounds, frameChanged: true);
    }

    /// <summary>
    /// Moves the overlay over <paramref name="bounds"/> and keeps it on top. A window that spans displays
    /// with different scaling may be resized by Windows when it moves onto them (WM_DPICHANGED), so the
    /// position is set again until it sticks.
    /// </summary>
    public static void PlaceOverlay(IntPtr hwnd, Core.RectI bounds, bool frameChanged = false)
    {
        uint flags = Native.SWP_NOACTIVATE | (frameChanged ? Native.SWP_FRAMECHANGED : 0);
        for (int attempt = 0; attempt < 3; attempt++)
        {
            Native.SetWindowPos(hwnd, Native.HWND_TOPMOST, bounds.X, bounds.Y, bounds.Width, bounds.Height, flags);
            if (Native.GetWindowRect(hwnd, out var rect) && ScreenCapture.ToRect(rect) == bounds) break;
        }
    }

    /// <summary>Hides or shows a window instantly, without the fade (DWM cloaking).</summary>
    public static void SetCloaked(IntPtr hwnd, bool cloaked)
    {
        int value = cloaked ? 1 : 0;
        Native.DwmSetWindowAttribute(hwnd, Native.DWMWA_CLOAK, ref value, sizeof(int));
    }

    public static void DisableTransitions(IntPtr hwnd)
    {
        int disabled = 1;
        Native.DwmSetWindowAttribute(hwnd, Native.DWMWA_TRANSITIONS_FORCEDISABLED, ref disabled, sizeof(int));
    }

    public static void BringToFront(IntPtr hwnd)
    {
        if (Native.IsIconic(hwnd)) Native.ShowWindow(hwnd, Native.SW_RESTORE);
        Native.ShowWindow(hwnd, Native.SW_SHOW);
        Native.BringWindowToTop(hwnd);
        Native.SetForegroundWindow(hwnd);
    }

    public static void ShowWithoutActivating(IntPtr hwnd) => Native.ShowWindow(hwnd, Native.SW_SHOWNOACTIVATE);

    public static void Hide(IntPtr hwnd) => Native.ShowWindow(hwnd, Native.SW_HIDE);

    public static bool IsVisible(IntPtr hwnd) => Native.IsWindowVisible(hwnd) && !Native.IsIconic(hwnd);

    public static double ScaleFor(IntPtr hwnd)
    {
        uint dpi = Native.GetDpiForWindow(hwnd);
        return dpi > 0 ? dpi / 96.0 : 1;
    }

    public static Core.RectI? Bounds(IntPtr hwnd) =>
        Native.GetWindowRect(hwnd, out var rect) ? ScreenCapture.ToRect(rect) : null;
}

/// <summary>One running copy per user session, using a named mutex the installer also checks.</summary>
public sealed class SingleInstance : IDisposable
{
    public const string MutexName = "BlueTEXT.SimpleScreenShot";
    private readonly Mutex _mutex;

    public SingleInstance()
    {
        _mutex = new Mutex(initiallyOwned: true, MutexName, out bool created);
        IsFirst = created;
    }

    public bool IsFirst { get; }

    public void Dispose()
    {
        if (IsFirst)
        {
            try { _mutex.ReleaseMutex(); }
            catch (ApplicationException) { }
        }
        _mutex.Dispose();
    }
}
