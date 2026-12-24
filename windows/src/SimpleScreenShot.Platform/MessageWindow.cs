using System.ComponentModel;
using System.Runtime.InteropServices;

namespace SimpleScreenShot.Platform;

/// <summary>
/// A hidden top-level window that receives global hotkeys, clipboard changes, tray icon clicks and the
/// "show yourself" message a second launch sends. It must be created on the UI thread, whose message
/// loop (WinUI's) delivers its messages. It is a real top-level window (never shown) rather than a
/// message-only window, because message-only windows don't get the TaskbarCreated broadcast.
/// </summary>
public sealed class MessageWindow : IDisposable
{
    public const string ClassName = "BlueTEXT.SimpleScreenShot.MessageWindow";
    public const uint TrayCallbackMessage = Native.WM_APP + 1;

    /// <summary>Sent by a second instance to ask this one to show its main window.</summary>
    public static readonly uint ShowMainWindowMessage = Native.RegisterWindowMessage("BlueTEXT.SimpleScreenShot.ShowMainWindow");

    private static readonly uint TaskbarCreatedMessage = Native.RegisterWindowMessage("TaskbarCreated");
    private static Native.WndProc? s_classProc;
    private static readonly Dictionary<IntPtr, MessageWindow> s_windows = [];

    public MessageWindow()
    {
        var instance = Native.GetModuleHandle(null);
        if (s_classProc is null)
        {
            s_classProc = StaticWindowProc;
            var wc = new Native.WNDCLASSEX
            {
                cbSize = (uint)Marshal.SizeOf<Native.WNDCLASSEX>(),
                lpfnWndProc = Marshal.GetFunctionPointerForDelegate(s_classProc),
                hInstance = instance,
                lpszClassName = ClassName,
            };
            if (Native.RegisterClassEx(ref wc) == 0)
            {
                int error = Marshal.GetLastWin32Error();
                if (error != 1410) throw new Win32Exception(error, "Could not register the message window class."); // 1410: already registered
            }
        }
        Handle = Native.CreateWindowEx((int)Native.WS_EX_TOOLWINDOW, ClassName, "SimpleScreenShot", unchecked((int)Native.WS_POPUP),
            0, 0, 0, 0, IntPtr.Zero, IntPtr.Zero, instance, IntPtr.Zero);
        if (Handle == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error(), "Could not create the message window.");
        s_windows[Handle] = this;
    }

    public IntPtr Handle { get; private set; }

    public event Action<int>? HotkeyPressed;
    public event Action? ClipboardChanged;
    /// <summary>Tray icon event (NIN_SELECT, WM_CONTEXTMENU, ...) and the anchor point in screen pixels.</summary>
    public event Action<uint, int, int>? TrayEvent;
    public event Action? ShowMainWindowRequested;
    public event Action? TaskbarCreated;
    public event Action? DisplaysChanged;

    private static IntPtr StaticWindowProc(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam)
    {
        if (s_windows.TryGetValue(hwnd, out var window))
        {
            try
            {
                if (window.ProcessMessage(msg, wParam, lParam)) return IntPtr.Zero;
            }
            catch (Exception ex)
            {
                // Never let an exception cross into native code.
                System.Diagnostics.Debug.WriteLine(ex);
            }
        }
        return Native.DefWindowProc(hwnd, msg, wParam, lParam);
    }

    private bool ProcessMessage(uint msg, IntPtr wParam, IntPtr lParam)
    {
        switch (msg)
        {
            case Native.WM_HOTKEY:
                HotkeyPressed?.Invoke((int)wParam);
                return true;
            case Native.WM_CLIPBOARDUPDATE:
                ClipboardChanged?.Invoke();
                return true;
            case TrayCallbackMessage:
                // NOTIFYICON_VERSION_4: event in the low word of lParam, anchor x/y in wParam.
                TrayEvent?.Invoke((uint)(Native.LowWord(lParam) & 0xFFFF), Native.LowWord(wParam), Native.HighWord(wParam));
                return true;
            case Native.WM_DISPLAYCHANGE:
                DisplaysChanged?.Invoke();
                return false;
        }
        if (msg == ShowMainWindowMessage && msg != 0)
        {
            ShowMainWindowRequested?.Invoke();
            return true;
        }
        if (msg == TaskbarCreatedMessage && msg != 0)
        {
            TaskbarCreated?.Invoke();
            return true;
        }
        return false;
    }

    /// <summary>Asks a running instance to show its window. Returns false if none was found.</summary>
    public static bool SignalExistingInstance()
    {
        var existing = Native.FindWindow(ClassName, null);
        if (existing == IntPtr.Zero) return false;
        Native.GetWindowThreadProcessId(existing, out uint pid);
        Native.AllowSetForegroundWindow((int)pid);
        return Native.PostMessage(existing, ShowMainWindowMessage, IntPtr.Zero, IntPtr.Zero);
    }

    public void Dispose()
    {
        if (Handle == IntPtr.Zero) return;
        s_windows.Remove(Handle);
        Native.DestroyWindow(Handle);
        Handle = IntPtr.Zero;
    }
}
