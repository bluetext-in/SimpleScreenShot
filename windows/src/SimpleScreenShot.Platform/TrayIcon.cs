using System.Runtime.InteropServices;
using SimpleScreenShot.Core;

namespace SimpleScreenShot.Platform;

/// <summary>The notification-area (system tray) icon.</summary>
public sealed class TrayIcon : IDisposable
{
    private const uint IconId = 1;
    private readonly MessageWindow _window;
    private IntPtr _icon;
    private string _tooltip;
    private bool _added;

    public TrayIcon(MessageWindow window, string tooltip)
    {
        _window = window;
        _tooltip = tooltip;
        _icon = IconFactory.CreateAppIcon(IconFactory.SmallIconSize());
        _window.TaskbarCreated += Add; // Explorer restarted: add the icon again.
        Add();
    }

    public void SetTooltip(string tooltip)
    {
        _tooltip = tooltip;
        if (!_added) return;
        var data = Data(Native.NIF_TIP | Native.NIF_SHOWTIP);
        Native.Shell_NotifyIcon(Native.NIM_MODIFY, ref data);
    }

    private void Add()
    {
        var data = Data(Native.NIF_MESSAGE | Native.NIF_ICON | Native.NIF_TIP | Native.NIF_SHOWTIP);
        Native.Shell_NotifyIcon(Native.NIM_DELETE, ref data);
        _added = Native.Shell_NotifyIcon(Native.NIM_ADD, ref data);
        if (_added)
        {
            data.uVersion = Native.NOTIFYICON_VERSION_4;
            Native.Shell_NotifyIcon(Native.NIM_SETVERSION, ref data);
        }
    }

    private Native.NOTIFYICONDATA Data(uint flags) => new()
    {
        cbSize = (uint)Marshal.SizeOf<Native.NOTIFYICONDATA>(),
        hWnd = _window.Handle,
        uID = IconId,
        uFlags = flags,
        uCallbackMessage = MessageWindow.TrayCallbackMessage,
        hIcon = _icon,
        szTip = _tooltip.Length > 127 ? _tooltip[..127] : _tooltip,
        szInfo = "",
        szInfoTitle = "",
    };

    public void Dispose()
    {
        _window.TaskbarCreated -= Add;
        if (_added)
        {
            var data = Data(0);
            Native.Shell_NotifyIcon(Native.NIM_DELETE, ref data);
            _added = false;
        }
        if (_icon != IntPtr.Zero)
        {
            Native.DestroyIcon(_icon);
            _icon = IntPtr.Zero;
        }
    }

    /// <summary>True for the events that should open the menu (left click, right click, keyboard).</summary>
    public static bool IsMenuEvent(uint trayEvent) =>
        trayEvent is Native.NIN_SELECT or Native.NIN_KEYSELECT or Native.WM_CONTEXTMENU;
}

/// <summary>One item of the tray menu. A null <see cref="Id"/> with no children is a separator.</summary>
public sealed record TrayMenuItem(string Text, int? Id = null, bool Enabled = true, bool IsDefault = false, IReadOnlyList<TrayMenuItem>? Children = null)
{
    public static TrayMenuItem Separator { get; } = new("-");
    public bool IsSeparator => Id is null && Children is null;
}

/// <summary>Shows a classic Win32 popup menu (Windows 11 draws it with rounded, modern styling).</summary>
public static class TrayMenu
{
    /// <summary>Shows the menu at the point and returns the chosen item's id, or null.</summary>
    public static int? Show(MessageWindow owner, int x, int y, IReadOnlyList<TrayMenuItem> items)
    {
        var handles = new List<IntPtr>();
        var menu = Build(items, handles);
        try
        {
            // The owner must be in front, or the menu doesn't close when you click elsewhere.
            Native.SetForegroundWindow(owner.Handle);
            int command = Native.TrackPopupMenuEx(menu, Native.TPM_RETURNCMD | Native.TPM_RIGHTBUTTON | Native.TPM_BOTTOMALIGN | Native.TPM_NONOTIFY,
                x, y, owner.Handle, IntPtr.Zero);
            Native.PostMessage(owner.Handle, Native.WM_NULL, IntPtr.Zero, IntPtr.Zero);
            return command > 0 ? command : null;
        }
        finally
        {
            // Destroying the top menu destroys its submenus too.
            Native.DestroyMenu(menu);
        }
    }

    private static IntPtr Build(IReadOnlyList<TrayMenuItem> items, List<IntPtr> handles)
    {
        var menu = Native.CreatePopupMenu();
        handles.Add(menu);
        for (int i = 0; i < items.Count; i++)
        {
            var item = items[i];
            if (item.Children is { } children)
            {
                var sub = Build(children, handles);
                Native.AppendMenu(menu, Native.MF_POPUP | (item.Enabled ? 0 : Native.MF_GRAYED), (UIntPtr)(ulong)(long)sub, item.Text);
            }
            else if (item.IsSeparator)
            {
                Native.AppendMenu(menu, Native.MF_SEPARATOR, UIntPtr.Zero, null);
            }
            else
            {
                Native.AppendMenu(menu, Native.MF_STRING | (item.Enabled ? 0 : Native.MF_GRAYED), (UIntPtr)(uint)item.Id!.Value, item.Text);
                if (item.IsDefault) Native.SetMenuDefaultItem(menu, (uint)i, 1);
            }
        }
        return menu;
    }
}

/// <summary>Creates HICONs from the app icon drawn by <see cref="IconRenderer"/>.</summary>
public static class IconFactory
{
    public static int SmallIconSize()
    {
        uint dpi = Native.GetDpiForSystem();
        int size = dpi > 0 ? Native.GetSystemMetricsForDpi(Native.SM_CXSMICON, dpi) : Native.GetSystemMetrics(Native.SM_CXSMICON);
        return size > 0 ? size : 16;
    }

    /// <summary>An HICON of the app icon at <paramref name="size"/> pixels. Free it with DestroyIcon.</summary>
    public static IntPtr CreateAppIcon(int size)
    {
        var png = Png.Encode(IconRenderer.Render(size), System.IO.Compression.CompressionLevel.Optimal);
        // Windows Vista and later accept PNG data here.
        return Native.CreateIconFromResourceEx(png, (uint)png.Length, true, 0x00030000, size, size, Native.LR_DEFAULTCOLOR);
    }
}
