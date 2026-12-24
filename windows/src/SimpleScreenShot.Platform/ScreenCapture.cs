using System.Runtime.InteropServices;
using System.Text;
using SimpleScreenShot.Core;

namespace SimpleScreenShot.Platform;

/// <summary>
/// Captures the screen with GDI. The app is per-monitor DPI aware (see app.manifest), so all coordinates
/// are physical pixels in the virtual screen, and one BitBlt of the bounding box of every display gives
/// the displays stitched in their real arrangement.
/// </summary>
public static class ScreenCapture
{
    public static DesktopLayout GetLayout()
    {
        var monitors = new List<MonitorDescriptor>();
        Native.MonitorEnumProc callback = (IntPtr handle, IntPtr hdc, ref Native.RECT rect, IntPtr data) =>
        {
            var info = new Native.MONITORINFOEX { cbSize = Marshal.SizeOf<Native.MONITORINFOEX>(), szDevice = "" };
            if (Native.GetMonitorInfo(handle, ref info))
            {
                double scale = 1;
                if (Native.GetDpiForMonitor(handle, 0, out uint dpiX, out _) == 0 && dpiX > 0) scale = dpiX / 96.0;
                monitors.Add(new MonitorDescriptor(ToRect(info.rcMonitor), ToRect(info.rcWork), scale,
                    (info.dwFlags & Native.MONITORINFOF_PRIMARY) != 0, info.szDevice ?? ""));
            }
            return true;
        };
        Native.EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, callback, IntPtr.Zero);
        GC.KeepAlive(callback);
        if (monitors.Count == 0)
        {
            // Should not happen; fall back to the virtual screen metrics.
            var bounds = new RectI(Native.GetSystemMetrics(Native.SM_XVIRTUALSCREEN), Native.GetSystemMetrics(Native.SM_YVIRTUALSCREEN),
                Native.GetSystemMetrics(Native.SM_CXVIRTUALSCREEN), Native.GetSystemMetrics(Native.SM_CYVIRTUALSCREEN));
            monitors.Add(new MonitorDescriptor(bounds, bounds, 1, true, "Display"));
        }
        // Primary first, then left to right, top to bottom, so "Display 1" is stable.
        return new DesktopLayout(monitors.OrderByDescending(m => m.IsPrimary).ThenBy(m => m.Bounds.X).ThenBy(m => m.Bounds.Y).ToList());
    }

    /// <summary>Copies a rectangle of the virtual screen. Pixels come back opaque.</summary>
    public static PixelBuffer CaptureRect(RectI rect)
    {
        if (rect.IsEmpty) throw new ArgumentException("Nothing to capture.", nameof(rect));
        IntPtr screen = Native.GetDC(IntPtr.Zero);
        if (screen == IntPtr.Zero) throw new InvalidOperationException("Could not access the screen.");
        IntPtr memory = IntPtr.Zero, bitmap = IntPtr.Zero, previous = IntPtr.Zero;
        try
        {
            memory = Native.CreateCompatibleDC(screen);
            var info = new Native.BITMAPINFO
            {
                bmiHeader = new Native.BITMAPINFOHEADER
                {
                    biSize = (uint)Marshal.SizeOf<Native.BITMAPINFOHEADER>(),
                    biWidth = rect.Width,
                    biHeight = -rect.Height, // top-down rows
                    biPlanes = 1,
                    biBitCount = 32,
                    biCompression = 0,
                },
            };
            bitmap = Native.CreateDIBSection(screen, ref info, 0, out IntPtr bits, IntPtr.Zero, 0);
            if (bitmap == IntPtr.Zero || bits == IntPtr.Zero)
                throw new OutOfMemoryException($"Could not allocate a {rect.Width} x {rect.Height} capture.");
            previous = Native.SelectObject(memory, bitmap);
            // CAPTUREBLT includes layered windows such as menus and tooltips.
            if (!Native.BitBlt(memory, 0, 0, rect.Width, rect.Height, screen, rect.X, rect.Y, Native.SRCCOPY | Native.CAPTUREBLT))
                throw new InvalidOperationException($"Screen capture failed (error {Marshal.GetLastWin32Error()}).");
            var image = new PixelBuffer(rect.Width, rect.Height);
            Marshal.Copy(bits, image.Pixels, 0, image.Pixels.Length);
            image.MakeOpaque();
            return image;
        }
        finally
        {
            if (previous != IntPtr.Zero) Native.SelectObject(memory, previous);
            if (bitmap != IntPtr.Zero) Native.DeleteObject(bitmap);
            if (memory != IntPtr.Zero) Native.DeleteDC(memory);
            Native.ReleaseDC(IntPtr.Zero, screen);
        }
    }

    /// <summary>Every display in one image laid out like the real arrangement; gaps stay transparent.</summary>
    public static PixelBuffer CaptureAllDisplays(DesktopLayout layout)
    {
        var image = CaptureRect(layout.VirtualBounds);
        if (layout.Count > 1) image.KeepOnly(layout.MonitorRectsInImage);
        return image;
    }

    /// <summary>The display under the mouse pointer.</summary>
    public static MonitorDescriptor MonitorUnderCursor(DesktopLayout layout)
    {
        Native.GetCursorPos(out var point);
        return layout.MonitorAt(point.X, point.Y);
    }

    public static PixelBuffer CaptureMonitor(MonitorDescriptor monitor) => CaptureRect(monitor.Bounds);

    /// <summary>The visible bounds of a window (without the invisible resize border Windows 10/11 add).</summary>
    public static RectI? WindowBounds(IntPtr hwnd)
    {
        if (hwnd == IntPtr.Zero || !Native.IsWindow(hwnd)) return null;
        if (Native.DwmGetWindowAttribute(hwnd, Native.DWMWA_EXTENDED_FRAME_BOUNDS, out Native.RECT frame, Marshal.SizeOf<Native.RECT>()) == 0)
        {
            var r = ToRect(frame);
            if (!r.IsEmpty) return r;
        }
        return Native.GetWindowRect(hwnd, out var rect) ? ToRect(rect) : null;
    }

    /// <summary>Captures what is visible of a window, clipped to the displays.</summary>
    public static PixelBuffer? CaptureWindow(IntPtr hwnd, DesktopLayout layout)
    {
        if (WindowBounds(hwnd) is not { } bounds) return null;
        var visible = bounds.Intersect(layout.VirtualBounds);
        if (visible.IsEmpty) return null;
        var image = CaptureRect(visible);
        // Keep only the parts on a display (a window can hang into a gap between displays).
        var onDisplays = layout.Monitors.Select(m => m.Bounds.Intersect(visible).Offset(-visible.X, -visible.Y)).Where(r => !r.IsEmpty).ToList();
        if (onDisplays.Count > 0 && !(onDisplays.Count == 1 && onDisplays[0] == new RectI(0, 0, visible.Width, visible.Height)))
            image.KeepOnly(onDisplays);
        return image;
    }

    internal static RectI ToRect(Native.RECT r) => RectI.FromEdges(r.Left, r.Top, r.Right, r.Bottom);

    internal static string ClassName(IntPtr hwnd)
    {
        var buffer = new StringBuilder(256);
        return Native.GetClassName(hwnd, buffer, buffer.Capacity) > 0 ? buffer.ToString() : "";
    }
}
