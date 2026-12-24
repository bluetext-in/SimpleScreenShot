using System.Numerics;
using System.Runtime.CompilerServices;
using Microsoft.Graphics.Canvas;
using Microsoft.Graphics.Canvas.Geometry;
using Microsoft.Graphics.Canvas.Text;
using SimpleScreenShot.Core;
using Windows.Foundation;
using Windows.Graphics.DirectX;

namespace SimpleScreenShot;

/// <summary>
/// Draws annotations with Win2D in image pixel coordinates (the caller sets the drawing session's
/// transform). Used for the screen and for exported images, so they always match.
/// </summary>
internal sealed class Win2DPainter : IScenePainter
{
    public const string FontFamily = "Segoe UI";

    private static readonly CanvasStrokeStyle RoundStroke = new()
    {
        StartCap = CanvasCapStyle.Round,
        EndCap = CanvasCapStyle.Round,
        DashCap = CanvasCapStyle.Round,
        LineJoin = CanvasLineJoin.Round,
    };

    private static readonly CanvasStrokeStyle DashedStroke = new()
    {
        DashStyle = CanvasDashStyle.Dash,
    };

    private readonly CanvasDrawingSession _ds;
    private readonly ICanvasResourceCreator _resources;
    private readonly BitmapCache _cache;
    private readonly float _outlineWidth;

    /// <param name="outlineWidth">Width in image pixels of outlines drawn for effects being dragged.</param>
    public Win2DPainter(CanvasDrawingSession session, ICanvasResourceCreator resources, BitmapCache cache, double outlineWidth)
    {
        _ds = session;
        _resources = resources;
        _cache = cache;
        _outlineWidth = (float)Math.Max(outlineWidth, 0.5);
    }

    public void DrawPolyline(IReadOnlyList<PointD> points, ArgbColor color, double width)
    {
        if (points.Count == 0) return;
        var c = Ui.ToColor(color);
        if (points.Count == 1 || points.All(p => p == points[0]))
        {
            // A dot: a zero-length line with round caps.
            var p = ToVector(points[0]);
            _ds.DrawLine(p, p, c, (float)width, RoundStroke);
            return;
        }
        using var builder = new CanvasPathBuilder(_resources);
        builder.BeginFigure(ToVector(points[0]));
        for (int i = 1; i < points.Count; i++) builder.AddLine(ToVector(points[i]));
        builder.EndFigure(CanvasFigureLoop.Open);
        using var geometry = CanvasGeometry.CreatePath(builder);
        _ds.DrawGeometry(geometry, c, (float)width, RoundStroke);
    }

    public void DrawRectangle(RectD rect, ArgbColor color, double width) =>
        _ds.DrawRectangle(ToRect(rect), Ui.ToColor(color), (float)width, RoundStroke);

    public void DrawEllipse(RectD rect, ArgbColor color, double width) =>
        _ds.DrawEllipse(new Vector2((float)rect.Center.X, (float)rect.Center.Y), (float)(rect.Width / 2), (float)(rect.Height / 2),
            Ui.ToColor(color), (float)width, RoundStroke);

    public void DrawText(string text, PointD origin, ArgbColor color, double fontSize)
    {
        using var format = TextFormat(fontSize);
        _ds.DrawText(text, ToVector(origin), Ui.ToColor(color), format);
    }

    public void DrawPatch(PixelBuffer patch, RectI destination)
    {
        var bitmap = _cache.Get(_resources, patch);
        _ds.DrawImage(bitmap, new Rect(destination.X, destination.Y, destination.Width, destination.Height),
            new Rect(0, 0, patch.Width, patch.Height));
    }

    public void DrawEffectOutline(RectD rect)
    {
        _ds.DrawRectangle(ToRect(rect), Ui.ToColor(ArgbColor.SelectionBlue), _outlineWidth, DashedStroke);
    }

    public static CanvasTextFormat TextFormat(double fontSize) => new()
    {
        FontFamily = FontFamily,
        FontSize = (float)Math.Max(1, fontSize),
        WordWrapping = CanvasWordWrapping.NoWrap,
    };

    public static Vector2 ToVector(PointD p) => new((float)p.X, (float)p.Y);

    public static Rect ToRect(RectD r) => new(r.X, r.Y, Math.Max(0, r.Width), Math.Max(0, r.Height));
}

/// <summary>GPU copies of pixel buffers (the screenshot, blur and pixelation patches), per Win2D device.</summary>
internal sealed class BitmapCache : IDisposable
{
    private ConditionalWeakTable<PixelBuffer, CanvasBitmap> _bitmaps = new();
    private readonly List<CanvasBitmap> _all = [];

    public CanvasBitmap Get(ICanvasResourceCreator resources, PixelBuffer pixels)
    {
        if (_bitmaps.TryGetValue(pixels, out var existing)) return existing;
        var bitmap = Create(resources, pixels);
        _bitmaps.AddOrUpdate(pixels, bitmap);
        _all.Add(bitmap);
        return bitmap;
    }

    public static CanvasBitmap Create(ICanvasResourceCreator resources, PixelBuffer pixels) =>
        CanvasBitmap.CreateFromBytes(resources, pixels.Pixels, pixels.Width, pixels.Height,
            DirectXPixelFormat.B8G8R8A8UIntNormalized, 96f, CanvasAlphaMode.Premultiplied);

    /// <summary>Drops every bitmap (after the device was lost, or when the window closes).</summary>
    public void Clear()
    {
        foreach (var bitmap in _all) bitmap.Dispose();
        _all.Clear();
        _bitmaps = new ConditionalWeakTable<PixelBuffer, CanvasBitmap>();
    }

    public void Dispose() => Clear();
}

/// <summary>Measures text annotations with DirectWrite, so selection boxes and hit tests fit the drawn text.</summary>
internal sealed class Win2DTextMeasurer : ITextMeasurer
{
    public static readonly Win2DTextMeasurer Instance = new();
    private readonly Dictionary<(string, double), SizeD> _cache = [];

    public SizeD Measure(string text, double fontSize)
    {
        if (string.IsNullOrEmpty(text)) return new SizeD(0, fontSize * 1.33);
        if (_cache.TryGetValue((text, fontSize), out var cached)) return cached;
        try
        {
            using var format = Win2DPainter.TextFormat(fontSize);
            using var layout = new CanvasTextLayout(CanvasDevice.GetSharedDevice(), text, format, 100_000f, 100_000f);
            var bounds = layout.LayoutBounds;
            var size = new SizeD(bounds.Width, bounds.Height);
            if (_cache.Count > 500) _cache.Clear();
            _cache[(text, fontSize)] = size;
            return size;
        }
        catch (Exception ex)
        {
            ErrorLog.Write(ex);
            return EstimatedTextMeasurer.Instance.Measure(text, fontSize);
        }
    }
}

/// <summary>Renders finished images (screenshot plus annotations) and encodes them.</summary>
internal static class ImageExport
{
    /// <summary>The part of the document's image inside <paramref name="rect"/>, with its annotations, as pixels.</summary>
    public static PixelBuffer Render(AnnotationDocument document, RectI rect)
    {
        rect = rect.Intersect(document.Image.Bounds);
        if (rect.IsEmpty) throw new InvalidOperationException("There is nothing to export.");
        if (document.Annotations.Count == 0) return document.Image.Crop(rect);

        var device = CanvasDevice.GetSharedDevice();
        int maxSize = device.MaximumBitmapSizeInPixels;
        if (rect.Width > maxSize || rect.Height > maxSize)
            throw new InvalidOperationException($"The image is larger than your graphics card can draw ({maxSize} pixels per side).");

        using var cache = new BitmapCache();
        using var target = new CanvasRenderTarget(device, rect.Width, rect.Height, 96f);
        using (var ds = target.CreateDrawingSession())
        {
            ds.Clear(Microsoft.UI.Colors.Transparent);
            ds.Transform = Matrix3x2.CreateTranslation(-rect.X, -rect.Y);
            using (var background = BitmapCache.Create(device, document.Image.Crop(rect)))
            {
                ds.DrawImage(background, new Rect(rect.X, rect.Y, rect.Width, rect.Height), new Rect(0, 0, rect.Width, rect.Height));
            }
            AnnotationRenderer.Render(document, new Win2DPainter(ds, device, cache, 1));
        }
        return new PixelBuffer(rect.Width, rect.Height, target.GetPixelBytes());
    }

    /// <summary>Writes a PNG or JPEG file. JPEG has no transparency, so transparent areas become white.</summary>
    public static async Task SaveAsync(PixelBuffer image, string path, ImageFormat format, double jpegQuality)
    {
        if (format == ImageFormat.Png)
        {
            var png = await Task.Run(() => Png.Encode(image, System.IO.Compression.CompressionLevel.Optimal));
            await File.WriteAllBytesAsync(path, png);
            return;
        }
        var flat = image.IsOpaque ? image : image.FlattenOnto(ArgbColor.White);
        using var bitmap = BitmapCache.Create(CanvasDevice.GetSharedDevice(), flat);
        using var file = File.Create(path);
        await bitmap.SaveAsync(file.AsRandomAccessStream(), CanvasBitmapFileFormat.Jpeg, (float)Math.Clamp(jpegQuality, 0.1, 1.0));
    }
}
