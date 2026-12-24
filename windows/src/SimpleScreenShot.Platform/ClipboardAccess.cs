using System.Runtime.InteropServices;
using System.Text;
using SimpleScreenShot.Core;

namespace SimpleScreenShot.Platform;

/// <summary>What was on the clipboard, for clipboard history.</summary>
public sealed record ClipboardSnapshot(string? Text, PixelBuffer? Image, byte[]? Png, IReadOnlyList<string>? Files);

/// <summary>
/// Reads and writes the Windows clipboard. Images are written as CF_DIB (for every program) plus the
/// registered "PNG" format (keeps transparency for programs that read it, such as Office and browsers).
/// </summary>
public static class ClipboardAccess
{
    private static readonly uint PngFormat = Native.RegisterClipboardFormat("PNG");

    // Markers that password managers and other apps set to keep content out of clipboard history.
    private static readonly uint ExcludeFormat = Native.RegisterClipboardFormat("ExcludeClipboardContentFromMonitorProcessing");
    private static readonly uint CanIncludeInHistoryFormat = Native.RegisterClipboardFormat("CanIncludeInClipboardHistory");
    private static readonly uint ViewerIgnoreFormat = Native.RegisterClipboardFormat("Clipboard Viewer Ignore");

    /// <summary>The sequence number after our own last write, so the monitor can tell it apart.</summary>
    public static uint LastWriteSequence { get; private set; }

    public static void SetImage(PixelBuffer image, IntPtr owner)
    {
        var dib = Dib.Encode(image);
        var png = Png.Encode(image);
        Write(owner, (Native.CF_DIB, dib), (PngFormat, png));
    }

    public static void SetText(string text, IntPtr owner)
    {
        var bytes = Encoding.Unicode.GetBytes(text + "\0");
        Write(owner, (Native.CF_UNICODETEXT, bytes));
    }

    /// <summary>Puts text and an image on the clipboard together (several clipboard history items at once).</summary>
    public static void SetTextAndImage(string? text, PixelBuffer? image, IntPtr owner)
    {
        var formats = new List<(uint, byte[])>();
        if (!string.IsNullOrEmpty(text)) formats.Add((Native.CF_UNICODETEXT, Encoding.Unicode.GetBytes(text + "\0")));
        if (image is not null)
        {
            formats.Add((Native.CF_DIB, Dib.Encode(image)));
            formats.Add((PngFormat, Png.Encode(image)));
        }
        if (formats.Count > 0) Write(owner, formats.ToArray());
    }

    /// <summary>
    /// Puts PNG data back on the clipboard (clipboard history). <paramref name="decoded"/> adds a CF_DIB copy
    /// for programs that don't read PNG; pass null if the PNG couldn't be decoded.
    /// </summary>
    public static void SetPng(byte[] png, PixelBuffer? decoded, IntPtr owner)
    {
        if (decoded is not null) Write(owner, (Native.CF_DIB, Dib.Encode(decoded)), (PngFormat, png));
        else Write(owner, (PngFormat, png));
    }

    /// <summary>Starts WM_CLIPBOARDUPDATE notifications to the window (for clipboard history).</summary>
    public static bool Listen(IntPtr hwnd) => Native.AddClipboardFormatListener(hwnd);

    public static void StopListening(IntPtr hwnd) => Native.RemoveClipboardFormatListener(hwnd);

    /// <summary>Puts files on the clipboard (CF_HDROP), as Explorer's Copy does.</summary>
    public static void SetFiles(IReadOnlyList<string> paths, IntPtr owner)
    {
        // DROPFILES: pFiles (offset 20), pt (8 bytes), fNC, fWide = 1; then double-null-terminated UTF-16 paths.
        var list = Encoding.Unicode.GetBytes(string.Join('\0', paths) + "\0\0");
        var data = new byte[20 + list.Length];
        BitConverter.GetBytes(20).CopyTo(data, 0);
        BitConverter.GetBytes(1).CopyTo(data, 16);
        list.CopyTo(data, 20);
        Write(owner, (Native.CF_HDROP, data));
    }

    /// <summary>
    /// Reads the clipboard for history. Returns null if it is empty, unreadable, or marked as private by the
    /// app that copied it.
    /// </summary>
    public static ClipboardSnapshot? Read(IntPtr owner, out bool skippedAsPrivate)
    {
        skippedAsPrivate = false;
        if (!Open(owner)) return null;
        try
        {
            if (IsPrivate())
            {
                skippedAsPrivate = true;
                return null;
            }
            if (Native.IsClipboardFormatAvailable(Native.CF_HDROP))
            {
                var files = ReadFiles();
                if (files.Count > 0) return new ClipboardSnapshot(null, null, null, files);
            }
            if (PngFormat != 0 && Native.IsClipboardFormatAvailable(PngFormat) && ReadBytes(PngFormat) is { } png)
            {
                try
                {
                    if (Png.TryReadSize(png, out _, out _)) return new ClipboardSnapshot(null, null, png, null);
                }
                catch (Exception ex) when (ex is InvalidDataException or NotSupportedException) { }
            }
            foreach (var format in new[] { Native.CF_DIBV5, Native.CF_DIB })
            {
                if (Native.IsClipboardFormatAvailable(format) && ReadBytes(format) is { } dib && Dib.Decode(dib) is { } image)
                    return new ClipboardSnapshot(null, image, null, null);
            }
            if (Native.IsClipboardFormatAvailable(Native.CF_UNICODETEXT) && ReadBytes(Native.CF_UNICODETEXT) is { } textBytes)
            {
                var text = Encoding.Unicode.GetString(textBytes);
                int end = text.IndexOf('\0');
                if (end >= 0) text = text[..end];
                if (!string.IsNullOrEmpty(text)) return new ClipboardSnapshot(text, null, null, null);
            }
            return null;
        }
        finally
        {
            Native.CloseClipboard();
        }
    }

    private static bool IsPrivate()
    {
        if (ExcludeFormat != 0 && Native.IsClipboardFormatAvailable(ExcludeFormat)) return true;
        if (ViewerIgnoreFormat != 0 && Native.IsClipboardFormatAvailable(ViewerIgnoreFormat)) return true;
        if (CanIncludeInHistoryFormat != 0 && Native.IsClipboardFormatAvailable(CanIncludeInHistoryFormat) &&
            ReadBytes(CanIncludeInHistoryFormat) is { Length: >= 4 } flag && BitConverter.ToInt32(flag, 0) == 0)
            return true;
        return false;
    }

    private static List<string> ReadFiles()
    {
        var result = new List<string>();
        var drop = Native.GetClipboardData(Native.CF_HDROP);
        if (drop == IntPtr.Zero) return result;
        uint count = Native.DragQueryFile(drop, 0xFFFFFFFF, null, 0);
        for (uint i = 0; i < count && i < 10_000; i++)
        {
            uint length = Native.DragQueryFile(drop, i, null, 0);
            var buffer = new StringBuilder((int)length + 1);
            if (Native.DragQueryFile(drop, i, buffer, (uint)buffer.Capacity) > 0) result.Add(buffer.ToString());
        }
        return result;
    }

    private static byte[]? ReadBytes(uint format)
    {
        var handle = Native.GetClipboardData(format);
        if (handle == IntPtr.Zero) return null;
        var size = (long)(ulong)Native.GlobalSize(handle);
        if (size <= 0 || size > 512L * 1024 * 1024) return null;
        var pointer = Native.GlobalLock(handle);
        if (pointer == IntPtr.Zero) return null;
        try
        {
            var bytes = new byte[size];
            Marshal.Copy(pointer, bytes, 0, (int)size);
            return bytes;
        }
        finally
        {
            Native.GlobalUnlock(handle);
        }
    }

    private static void Write(IntPtr owner, params (uint Format, byte[] Data)[] formats)
    {
        if (!Open(owner)) throw new InvalidOperationException("The clipboard is in use by another app. Try again.");
        try
        {
            Native.EmptyClipboard();
            foreach (var (format, data) in formats)
            {
                if (format == 0) continue;
                var memory = Native.GlobalAlloc(Native.GMEM_MOVEABLE, (UIntPtr)(ulong)data.Length);
                if (memory == IntPtr.Zero) throw new OutOfMemoryException("Not enough memory for the clipboard.");
                var pointer = Native.GlobalLock(memory);
                if (pointer == IntPtr.Zero)
                {
                    Native.GlobalFree(memory);
                    throw new OutOfMemoryException("Not enough memory for the clipboard.");
                }
                Marshal.Copy(data, 0, pointer, data.Length);
                Native.GlobalUnlock(memory);
                // On success the clipboard owns the memory; free it only if handing it over failed.
                if (Native.SetClipboardData(format, memory) == IntPtr.Zero) Native.GlobalFree(memory);
            }
        }
        finally
        {
            Native.CloseClipboard();
            LastWriteSequence = Native.GetClipboardSequenceNumber();
        }
    }

    /// <summary>Opens the clipboard, retrying briefly because other apps hold it for a moment while they write.</summary>
    private static bool Open(IntPtr owner)
    {
        for (int attempt = 0; attempt < 10; attempt++)
        {
            if (Native.OpenClipboard(owner)) return true;
            Thread.Sleep(15);
        }
        return false;
    }
}
