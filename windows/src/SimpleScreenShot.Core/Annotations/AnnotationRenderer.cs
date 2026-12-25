namespace SimpleScreenShot.Core;

/// <summary>
/// Drawing primitives in image pixel coordinates. The app implements this with Win2D, for the screen
/// and for exported images alike, so what you see is what gets copied.
/// </summary>
public interface IScenePainter
{
    /// <summary>A polyline with round caps and joins.</summary>
    void DrawPolyline(IReadOnlyList<PointD> points, ArgbColor color, double width);

    /// <summary>A rectangle outline with round joins.</summary>
    void DrawRectangle(RectD rect, ArgbColor color, double width);

    void DrawEllipse(RectD rect, ArgbColor color, double width);

    /// <summary>Text with its top-left corner at <paramref name="origin"/>.</summary>
    void DrawText(string text, PointD origin, ArgbColor color, double fontSize);

    /// <summary>Pixels (a blur or pixelation result) drawn over <paramref name="destination"/>.</summary>
    void DrawPatch(PixelBuffer patch, RectI destination);

    /// <summary>The outline of a blur or pixelation while it is being dragged.</summary>
    void DrawEffectOutline(RectD rect);
}

/// <summary>Draws annotations the way AnnotationRenderer.swift does.</summary>
public static class AnnotationRenderer
{
    public const double HighlighterAlpha = 0.3;
    public const double HighlighterWidthFactor = 4;

    /// <summary>Draws every annotation in order. The base image is drawn by the caller.</summary>
    public static void Render(AnnotationDocument document, IScenePainter painter)
    {
        foreach (var annotation in document.Annotations)
        {
            Render(document, annotation, painter);
        }
    }

    public static void Render(AnnotationDocument document, Annotation annotation, IScenePainter painter)
    {
        var points = annotation.Points;
        if (points.Count == 0) return;
        switch (annotation.Tool)
        {
            case AnnotationTool.Blur:
            case AnnotationTool.Pixelate:
                if (annotation.Id == document.DraggedEffectId)
                {
                    painter.DrawEffectOutline(document.BoundsOf(annotation));
                }
                else
                {
                    var patch = document.EffectPatch(annotation, out var rect);
                    if (patch is not null) painter.DrawPatch(patch, rect);
                }
                break;

            case AnnotationTool.Text:
                if (!string.IsNullOrEmpty(annotation.Text))
                    painter.DrawText(annotation.Text, points[0], annotation.Color, annotation.FontSize);
                break;

            case AnnotationTool.Rectangle:
                painter.DrawRectangle(document.BoundsOf(annotation), annotation.Color, annotation.Thickness);
                break;

            case AnnotationTool.Ellipse:
                painter.DrawEllipse(document.BoundsOf(annotation), annotation.Color, annotation.Thickness);
                break;

            case AnnotationTool.Highlighter:
                painter.DrawPolyline(points, annotation.Color.WithAlpha(HighlighterAlpha), annotation.Thickness * HighlighterWidthFactor);
                break;

            case AnnotationTool.Arrow:
                painter.DrawPolyline(points, annotation.Color, annotation.Thickness);
                var (left, tip, right) = ArrowHead(points[0], points[^1], annotation.Thickness);
                painter.DrawPolyline([left, tip, right], annotation.Color, annotation.Thickness);
                break;

            default:
                painter.DrawPolyline(points, annotation.Color, annotation.Thickness);
                break;
        }
    }

    /// <summary>The two head lines meet at the tip at 30 degrees either side, max(14, 4 x stroke) long.</summary>
    public static (PointD Left, PointD Tip, PointD Right) ArrowHead(PointD from, PointD to, double thickness)
    {
        double angle = Math.Atan2(to.Y - from.Y, to.X - from.X);
        double length = Math.Max(14, thickness * 4);
        var left = new PointD(to.X - length * Math.Cos(angle - Math.PI / 6), to.Y - length * Math.Sin(angle - Math.PI / 6));
        var right = new PointD(to.X - length * Math.Cos(angle + Math.PI / 6), to.Y - length * Math.Sin(angle + Math.PI / 6));
        return (left, to, right);
    }

    /// <summary>
    /// How much larger than nominal new annotations are made on an image shown smaller than its own size,
    /// so lines and text on a full-screen or all-displays capture don't look many times thinner than on a
    /// region capture. 1 when the image is shown at its own size or larger.
    /// </summary>
    /// <param name="devicePixelsPerImagePixel">Screen pixels used for one image pixel at the current zoom.</param>
    public static double AnnotationScale(double devicePixelsPerImagePixel)
    {
        if (!(devicePixelsPerImagePixel > 0) || !double.IsFinite(devicePixelsPerImagePixel)) return 1;
        return Math.Max(1, 1 / devicePixelsPerImagePixel);
    }
}
