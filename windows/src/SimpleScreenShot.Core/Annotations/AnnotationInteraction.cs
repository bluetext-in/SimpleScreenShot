namespace SimpleScreenShot.Core;

/// <summary>
/// Turns pointer input (in image pixels) into annotation edits: drawing, selecting, moving, resizing,
/// erasing, cropping and placing text. The window converts pointer positions and draws; this class holds
/// the rules, so they are the same in the region selection and the editor. Mirrors the mouse handling of
/// AnnotationCanvasView in the Mac app.
/// </summary>
public sealed class AnnotationInteraction
{
    private readonly AnnotationDocument _doc;
    private PointD? _start;
    private IReadOnlyList<Annotation> _initial = [];
    private Guid? _activeId;
    private bool _didDrag;
    private bool _resizing;
    private double _unit = 1;
    private double _annotationScale = 1;

    public AnnotationInteraction(AnnotationDocument document)
    {
        _doc = document;
    }

    public AnnotationDocument Document => _doc;

    /// <summary>The crop rectangle being dragged with the Crop tool, in image pixels.</summary>
    public RectD? CropSelection { get; private set; }

    public bool IsDragging => _start is not null;

    /// <summary>
    /// The Text tool needs text: the position (image pixels) and, when editing, the annotation. The window
    /// shows a text box and then calls <see cref="CommitText"/>.
    /// </summary>
    public event Action<PointD, Annotation?>? TextRequested;

    /// <summary>Something was refused (a crop or blur too small to keep): the window beeps.</summary>
    public event Action? Rejected;

    /// <summary>
    /// Limits drawing to this area instead of the crop (the region overlay sets it to the selection, so
    /// annotations stay inside it and presses outside it are ignored).
    /// </summary>
    public RectD? BoundsOverride { get; set; }

    /// <summary>The area pointer positions are kept inside while dragging: the override or the current crop.</summary>
    public RectD DrawingBounds => BoundsOverride ?? _doc.CropRect.ToRectD();

    /// <param name="point">Pointer position in image pixels.</param>
    /// <param name="pixelsPerViewUnit">Image pixels per view unit, so click targets keep their size on screen.</param>
    /// <param name="annotationScale">Growth for new strokes, text and effects on images shown shrunk (at least 1).</param>
    /// <returns>True if the press started something (the window should capture the pointer).</returns>
    public bool PointerPressed(PointD point, double pixelsPerViewUnit, double annotationScale)
    {
        _unit = pixelsPerViewUnit > 0 && double.IsFinite(pixelsPerViewUnit) ? pixelsPerViewUnit : 1;
        _annotationScale = annotationScale >= 1 && double.IsFinite(annotationScale) ? annotationScale : 1;
        var tool = _doc.Tool;
        // A crop may start beside the image, which makes cropping right up to an edge easy; other tools
        // start only on the image.
        if (tool != AnnotationTool.Crop && !DrawingBounds.Contains(point)) return false;
        point = Clamp(point);
        _start = point;
        _initial = _doc.Annotations;
        _didDrag = false;
        _resizing = false;
        _activeId = null;

        switch (tool)
        {
            case AnnotationTool.Select:
            case AnnotationTool.Eraser:
                if (tool == AnnotationTool.Select && _doc.Selected is { } selected)
                {
                    var bounds = _doc.BoundsOf(selected);
                    double tolerance = 10 * _unit;
                    if (Math.Abs(point.X - bounds.Right) <= tolerance && Math.Abs(point.Y - bounds.Bottom) <= tolerance)
                    {
                        _activeId = selected.Id;
                        _resizing = true;
                        return true;
                    }
                }
                var hit = HitTest(point);
                _doc.SelectedId = hit?.Id;
                if (tool == AnnotationTool.Eraser)
                {
                    _doc.DeleteSelected();
                    _start = null;
                }
                else
                {
                    _activeId = hit?.Id;
                }
                return true;

            case AnnotationTool.Crop:
                CropSelection = new RectD(point.X, point.Y, 0, 0);
                _doc.NotifyChanged();
                return true;

            case AnnotationTool.Text:
                _start = null;
                TextRequested?.Invoke(point, null);
                return true;

            default:
                var annotation = Make(tool, [point, point]);
                _activeId = annotation.Id;
                _doc.SelectedId = null;
                _doc.Preview([.. _initial, annotation]);
                return true;
        }
    }

    public void PointerMoved(PointD rawPoint)
    {
        if (_start is not { } start) return;
        var point = Clamp(rawPoint);
        if (_doc.Tool == AnnotationTool.Crop)
        {
            CropSelection = RectD.FromPoints(start, point);
            _doc.NotifyChanged();
            return;
        }
        if (_activeId is not { } id) return;
        var list = _doc.Annotations.ToArray();
        int index = Array.FindIndex(list, a => a.Id == id);
        if (index < 0) return;
        var current = list[index];

        if (_doc.Tool == AnnotationTool.Select)
        {
            var original = _initial.FirstOrDefault(a => a.Id == id);
            if (original is null) return;
            list[index] = _resizing ? Resize(original, start, point) : MoveWithinImage(original, point.X - start.X, point.Y - start.Y);
            if (original.Tool.IsEffect()) _doc.DraggedEffectId = id;
        }
        else if (_doc.Tool.IsFreehand())
        {
            var last = current.Points[^1];
            if (last.DistanceTo(point) < 0.5 * _unit) return;
            list[index] = current with { Points = [.. current.Points, point] };
        }
        else
        {
            list[index] = current with { Points = [start, point] };
            if (current.Tool.IsEffect()) _doc.DraggedEffectId = id;
        }
        _didDrag = true;
        _doc.Preview(list, markDirty: true);
    }

    public void PointerReleased()
    {
        if (_doc.Tool == AnnotationTool.Crop && CropSelection is { } selection)
        {
            CropSelection = null;
            _start = null;
            if (selection.Width >= 2 && selection.Height >= 2) _doc.Crop(selection);
            else { Rejected?.Invoke(); _doc.NotifyChanged(); }
            return;
        }
        if (_start is null || _activeId is not { } id)
        {
            _start = null;
            return;
        }
        if (_didDrag)
        {
            var current = _doc.Find(id);
            var bounds = current is null ? RectD.Empty : _doc.BoundsOf(current);
            if (current is not null && current.Tool.IsEffect() && (bounds.Width < 2 || bounds.Height < 2))
            {
                _doc.Preview(_initial);
                Rejected?.Invoke();
            }
            else
            {
                _doc.DraggedEffectId = null;
                _doc.Commit(_doc.Annotations, _initial);
            }
        }
        else if (_doc.Tool != AnnotationTool.Select)
        {
            // A click without a drag adds nothing.
            _doc.Preview(_initial);
        }
        _activeId = null;
        _doc.DraggedEffectId = null;
        _start = null;
        _didDrag = false;
        _resizing = false;
        _doc.NotifyChanged();
    }

    /// <summary>Abandons a drag in progress (Escape while dragging, or the pointer capture was lost).</summary>
    public void CancelDrag()
    {
        if (_start is null && CropSelection is null) return;
        if (_activeId is not null) _doc.Preview(_initial);
        _activeId = null;
        _doc.DraggedEffectId = null;
        _start = null;
        _didDrag = false;
        CropSelection = null;
        _doc.NotifyChanged();
    }

    /// <summary>Double-clicking a text annotation with the Select tool edits its text.</summary>
    public bool DoubleClicked(PointD point)
    {
        if (_doc.Tool != AnnotationTool.Select) return false;
        var hit = HitTest(point);
        if (hit is null || hit.Tool != AnnotationTool.Text || hit.Points.Count == 0) return false;
        TextRequested?.Invoke(hit.Points[0], hit);
        return true;
    }

    /// <summary>Adds a text annotation at <paramref name="at"/>, or changes the text of <paramref name="editing"/>.</summary>
    public void CommitText(PointD at, string text, Annotation? editing)
    {
        if (string.IsNullOrWhiteSpace(text)) return;
        text = text.Replace("\r\n", "\n").Replace('\r', '\n');
        if (editing is not null)
        {
            var list = _doc.Annotations.ToArray();
            int index = Array.FindIndex(list, a => a.Id == editing.Id);
            if (index < 0 || list[index].Text == text) return;
            list[index] = list[index] with { Text = text };
            _doc.Commit(list);
            return;
        }
        var annotation = Make(AnnotationTool.Text, [at]) with { Text = text };
        _doc.Commit([.. _doc.Annotations, annotation]);
        _doc.SelectedId = annotation.Id;
    }

    /// <summary>The topmost annotation within 12 view units of <paramref name="point"/>.</summary>
    public Annotation? HitTest(PointD point)
    {
        double reach = 12 * _unit;
        for (int i = _doc.Annotations.Count - 1; i >= 0; i--)
        {
            var annotation = _doc.Annotations[i];
            if (_doc.BoundsOf(annotation).Inflate(reach).Contains(point)) return annotation;
        }
        return null;
    }

    private Annotation Make(AnnotationTool tool, PointD[] points) => new()
    {
        Tool = tool,
        Points = points,
        Color = _doc.Color,
        Thickness = _doc.Thickness * _annotationScale,
        FontSize = _doc.FontSize * _annotationScale,
        EffectScale = _annotationScale,
    };

    private PointD Clamp(PointD p)
    {
        var b = DrawingBounds;
        return new PointD(Math.Clamp(p.X, b.Left, b.Right), Math.Clamp(p.Y, b.Top, b.Bottom));
    }

    private Annotation MoveWithinImage(Annotation original, double dx, double dy)
    {
        if (original.Tool.IsEffect())
        {
            // Blur and pixelation only work on pixels that exist, so they stay inside the image.
            var bounds = _doc.BoundsOf(original);
            dx = Math.Clamp(dx, -bounds.Left, _doc.Image.Width - bounds.Right);
            dy = Math.Clamp(dy, -bounds.Top, _doc.Image.Height - bounds.Bottom);
        }
        return original.Moved(dx, dy);
    }

    /// <summary>Scales the annotation from its top-left corner as the bottom-right handle is dragged.</summary>
    private Annotation Resize(Annotation original, PointD start, PointD point)
    {
        var bounds = _doc.BoundsOf(original);
        double sx = Math.Max(0.05, (bounds.Width + point.X - start.X) / Math.Max(bounds.Width, 1));
        double sy = Math.Max(0.05, (bounds.Height + point.Y - start.Y) / Math.Max(bounds.Height, 1));
        var points = original.Points.Select(p =>
        {
            double x = bounds.Left + (p.X - bounds.Left) * sx;
            double y = bounds.Top + (p.Y - bounds.Top) * sy;
            // A vertical or horizontal line has no width (or height) to scale; let the drag tilt it.
            if (bounds.Width == 0 && bounds.Height > 0) x += (p.Y - bounds.Top) / bounds.Height * Math.Max(point.X - start.X, 0);
            if (bounds.Height == 0 && bounds.Width > 0) y += (p.X - bounds.Left) / bounds.Width * Math.Max(point.Y - start.Y, 0);
            return new PointD(x, y);
        }).ToArray();
        var resized = original with { Points = points };
        if (original.Tool == AnnotationTool.Text) resized = resized with { FontSize = Math.Max(1, original.FontSize * sy) };
        return resized;
    }
}
