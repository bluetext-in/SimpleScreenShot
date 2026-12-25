namespace SimpleScreenShot.Core;

public enum AnnotationTool
{
    Select, Arrow, Line, Rectangle, Ellipse, Pen, Highlighter, Text, Blur, Pixelate, Eraser, Crop,
}

/// <summary>Captions, tooltips and icons for the tools, matching the Mac app's wording.</summary>
public static class AnnotationTools
{
    /// <summary>Tools in the region selection toolbar. The selection itself is the crop there.</summary>
    public static IReadOnlyList<AnnotationTool> RegionTools { get; } =
    [
        AnnotationTool.Select, AnnotationTool.Arrow, AnnotationTool.Line, AnnotationTool.Rectangle,
        AnnotationTool.Ellipse, AnnotationTool.Pen, AnnotationTool.Highlighter, AnnotationTool.Text,
        AnnotationTool.Blur, AnnotationTool.Pixelate, AnnotationTool.Eraser,
    ];

    /// <summary>Tools in the editor window.</summary>
    public static IReadOnlyList<AnnotationTool> EditorTools { get; } = [.. RegionTools, AnnotationTool.Crop];

    public static string Caption(this AnnotationTool tool) => tool switch
    {
        AnnotationTool.Select => "Select",
        AnnotationTool.Arrow => "Arrow",
        AnnotationTool.Line => "Line",
        AnnotationTool.Rectangle => "Box",
        AnnotationTool.Ellipse => "Oval",
        AnnotationTool.Pen => "Pen",
        AnnotationTool.Highlighter => "Marker",
        AnnotationTool.Text => "Text",
        AnnotationTool.Blur => "Blur",
        AnnotationTool.Pixelate => "Pixelate",
        AnnotationTool.Eraser => "Erase",
        AnnotationTool.Crop => "Crop",
        _ => tool.ToString(),
    };

    public static string Hint(this AnnotationTool tool) => tool switch
    {
        AnnotationTool.Select => "Select: click an annotation to move, resize or delete it",
        AnnotationTool.Arrow => "Arrow: drag to draw an arrow",
        AnnotationTool.Line => "Line: drag to draw a straight line",
        AnnotationTool.Rectangle => "Box: drag to draw a rectangle",
        AnnotationTool.Ellipse => "Oval: drag to draw an ellipse",
        AnnotationTool.Pen => "Pen: draw freehand",
        AnnotationTool.Highlighter => "Marker: highlight an area with a translucent stroke",
        AnnotationTool.Text => "Text: click to add a text label",
        AnnotationTool.Blur => "Blur: drag over private information to blur it",
        AnnotationTool.Pixelate => "Pixelate: drag over private information to pixelate it",
        AnnotationTool.Eraser => "Erase: click an annotation to remove it",
        AnnotationTool.Crop => "Crop: drag to keep only part of the image",
        _ => tool.ToString(),
    };

    /// <summary>Segoe Fluent Icons / Segoe MDL2 Assets glyph.</summary>
    public static string Glyph(this AnnotationTool tool) => tool switch
    {
        AnnotationTool.Select => "\uE7C9",
        AnnotationTool.Arrow => "\uE72A",
        AnnotationTool.Line => "\uE738",
        AnnotationTool.Rectangle => "\uE739",
        AnnotationTool.Ellipse => "\uEA3A",
        AnnotationTool.Pen => "\uE76D",
        AnnotationTool.Highlighter => "\uE7E6",
        AnnotationTool.Text => "\uE8D2",
        AnnotationTool.Blur => "\uE727",
        AnnotationTool.Pixelate => "\uECA5",
        AnnotationTool.Eraser => "\uE75C",
        AnnotationTool.Crop => "\uE7A8",
        _ => "\uE70F",
    };

    /// <summary>Rotation for the glyph, so the arrow and line point diagonally like the Mac symbols.</summary>
    public static double GlyphRotation(this AnnotationTool tool) =>
        tool is AnnotationTool.Arrow or AnnotationTool.Line ? -45 : 0;

    public static bool IsEffect(this AnnotationTool tool) => tool is AnnotationTool.Blur or AnnotationTool.Pixelate;

    public static bool IsFreehand(this AnnotationTool tool) => tool is AnnotationTool.Pen or AnnotationTool.Highlighter;

    /// <summary>Tools that create an annotation by dragging.</summary>
    public static bool IsDragShape(this AnnotationTool tool) => tool is AnnotationTool.Arrow or AnnotationTool.Line
        or AnnotationTool.Rectangle or AnnotationTool.Ellipse or AnnotationTool.Pen or AnnotationTool.Highlighter
        or AnnotationTool.Blur or AnnotationTool.Pixelate;
}

/// <summary>One annotation in image pixel coordinates. Immutable: edits make a changed copy.</summary>
public sealed record Annotation
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public AnnotationTool Tool { get; init; }
    public IReadOnlyList<PointD> Points { get; init; } = [];
    public ArgbColor Color { get; init; } = ArgbColor.Red;
    public double Thickness { get; init; } = 4;
    public double FontSize { get; init; } = 28;
    public string Text { get; init; } = "";

    /// <summary>
    /// How much stronger than nominal a blur or pixelation is. Like stroke width and text size, it grows on
    /// captures the editor shows shrunk (full screen, all displays), so effects stay visible there.
    /// </summary>
    public double EffectScale { get; init; } = 1;

    /// <summary>The rectangle around the points (for text, the first point and the measured text size).</summary>
    public RectD Bounds(ITextMeasurer measurer)
    {
        if (Points.Count == 0) return RectD.Empty;
        double minX = Points[0].X, maxX = minX, minY = Points[0].Y, maxY = minY;
        for (int i = 1; i < Points.Count; i++)
        {
            var p = Points[i];
            minX = Math.Min(minX, p.X); maxX = Math.Max(maxX, p.X);
            minY = Math.Min(minY, p.Y); maxY = Math.Max(maxY, p.Y);
        }
        if (Tool == AnnotationTool.Text)
        {
            var size = measurer.Measure(Text, FontSize);
            maxX = Math.Max(maxX, minX + size.Width);
            maxY = Math.Max(maxY, minY + size.Height);
        }
        return RectD.FromEdges(minX, minY, maxX, maxY);
    }

    public Annotation Moved(double dx, double dy) => this with { Points = Points.Select(p => p.Offset(dx, dy)).ToArray() };
}

/// <summary>Measures text annotations. The app supplies a DirectWrite-based one.</summary>
public interface ITextMeasurer
{
    SizeD Measure(string text, double fontSize);
}

/// <summary>A rough measurer for tests and as a fallback (Segoe UI averages about 0.55 em per character).</summary>
public sealed class EstimatedTextMeasurer : ITextMeasurer
{
    public static readonly EstimatedTextMeasurer Instance = new();

    public SizeD Measure(string text, double fontSize)
    {
        if (string.IsNullOrEmpty(text)) return new SizeD(0, fontSize * 1.33);
        var lines = text.Split('\n');
        double widest = lines.Max(l => l.Length) * fontSize * 0.55;
        return new SizeD(widest, lines.Length * fontSize * 1.33);
    }
}
