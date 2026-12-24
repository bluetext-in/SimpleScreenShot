using System.Diagnostics;

namespace SimpleScreenShot.Platform;

/// <summary>
/// Remembers the last window of another app that was in front, so "Capture Front Window" works from the
/// tray menu too (clicking the tray icon makes the taskbar the foreground window).
/// </summary>
public sealed class ForegroundWindowTracker : IDisposable
{
    private static readonly HashSet<string> ShellClasses = new(StringComparer.Ordinal)
    {
        "Shell_TrayWnd", "Shell_SecondaryTrayWnd", "Progman", "WorkerW", "NotifyIconOverflowWindow",
        "TopLevelWindowForOverflowXamlIsland", "XamlExplorerHostIslandWindow", "Windows.UI.Core.CoreWindow",
        "ForegroundStaging", "MultitaskingViewFrame", "TaskListThumbnailWnd",
    };

    private readonly Native.WinEventProc _callback;
    private readonly uint _ownProcess = (uint)Environment.ProcessId;
    private IntPtr _hook;

    public ForegroundWindowTracker()
    {
        _callback = OnForegroundChanged;
        // Must be created on a thread with a message loop (the UI thread).
        _hook = Native.SetWinEventHook(Native.EVENT_SYSTEM_FOREGROUND, Native.EVENT_SYSTEM_FOREGROUND, IntPtr.Zero, _callback, 0, 0,
            Native.WINEVENT_OUTOFCONTEXT | Native.WINEVENT_SKIPOWNPROCESS);
        Remember(Native.GetForegroundWindow());
    }

    public IntPtr LastExternalWindow { get; private set; }

    /// <summary>
    /// The window to capture: the current foreground window if it belongs to another app, otherwise the
    /// last one that did. Zero if there is none that can be captured.
    /// </summary>
    public IntPtr FrontWindow()
    {
        var current = Root(Native.GetForegroundWindow());
        if (IsCapturable(current)) return current;
        return IsCapturable(LastExternalWindow) ? LastExternalWindow : IntPtr.Zero;
    }

    private void OnForegroundChanged(IntPtr hook, uint eventType, IntPtr hwnd, int idObject, int idChild, uint thread, uint time)
    {
        if (idObject == 0) Remember(hwnd);
    }

    private void Remember(IntPtr hwnd)
    {
        var root = Root(hwnd);
        if (IsCapturable(root)) LastExternalWindow = root;
    }

    private static IntPtr Root(IntPtr hwnd) => hwnd == IntPtr.Zero ? IntPtr.Zero : Native.GetAncestor(hwnd, Native.GA_ROOT);

    private bool IsCapturable(IntPtr hwnd)
    {
        if (hwnd == IntPtr.Zero || !Native.IsWindow(hwnd) || !Native.IsWindowVisible(hwnd) || Native.IsIconic(hwnd)) return false;
        Native.GetWindowThreadProcessId(hwnd, out uint process);
        if (process == _ownProcess) return false;
        if (ShellClasses.Contains(ScreenCapture.ClassName(hwnd))) return false;
        // Cloaked windows (other virtual desktops, suspended apps) are not on screen.
        if (Native.DwmGetWindowAttribute(hwnd, Native.DWMWA_CLOAKED, out int cloaked, sizeof(int)) == 0 && cloaked != 0) return false;
        return ScreenCapture.WindowBounds(hwnd) is { IsEmpty: false };
    }

    public void Dispose()
    {
        if (_hook != IntPtr.Zero)
        {
            Native.UnhookWinEvent(_hook);
            _hook = IntPtr.Zero;
        }
        GC.KeepAlive(_callback);
    }

    /// <summary>For diagnostics: the process name of a window.</summary>
    public static string? ProcessName(IntPtr hwnd)
    {
        try
        {
            Native.GetWindowThreadProcessId(hwnd, out uint pid);
            return Process.GetProcessById((int)pid).ProcessName;
        }
        catch (Exception ex) when (ex is ArgumentException or InvalidOperationException)
        {
            return null;
        }
    }
}
