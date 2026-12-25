namespace SimpleScreenShot.Core;

/// <summary>Annotation defaults from Settings: color, line thickness and text size.</summary>
public sealed record AnnotationDefaults(ArgbColor Color, double Thickness, double FontSize)
{
    public static readonly AnnotationDefaults Standard = new(ArgbColor.Red, 4, 28);
}

/// <summary>
/// A screenshot being annotated: its annotations, the crop, the current tool and style, and undo/redo.
/// Coordinates are image pixels. Mirrors AnnotationDocument.swift.
/// </summary>
public sealed class AnnotationDocument
{
    public const double MinThickness = 1, MaxThickness = 20;
    public const double MinFontSize = 10, MaxFontSize = 100;

    private readonly record struct EditingState(IReadOnlyList<Annotation> Annotations, RectI Crop);

    private readonly List<EditingState> _undo = [];
    private readonly List<EditingState> _redo = [];
    private readonly Dictionary<Guid, (RectI Rect, PixelBuffer Patch)> _effects = [];
    private AnnotationTool _tool = AnnotationTool.Select;
    private ArgbColor _color;
    private double _thickness;
    private double _fontSize;
    private Guid? _selectedId;

    public AnnotationDocument(PixelBuffer image, AnnotationDefaults? defaults = null, ITextMeasurer? measurer = null)
    {
        Image = image;
        Measurer = measurer ?? EstimatedTextMeasurer.Instance;
        CropRect = image.Bounds;
        var d = defaults ?? AnnotationDefaults.Standard;
        _color = d.Color;
        _thickness = Math.Clamp(d.Thickness, MinThickness, MaxThickness);
        _fontSize = Math.Clamp(d.FontSize, MinFontSize, MaxFontSize);
    }

    public PixelBuffer Image { get; }
    public ITextMeasurer Measurer { get; }
    public IReadOnlyList<Annotation> Annotations { get; private set; } = [];
    public RectI CropRect { get; private set; }
    public bool HasUnexportedChanges { get; private set; }
    public ulong Revision { get; private set; }
    public bool CanUndo => _undo.Count > 0;
    public bool CanRedo => _redo.Count > 0;

    /// <summary>The Screenshot History entry this image came from or was stored as, if any.</summary>
    public Guid? HistoryEntryId { get; set; }

    /// <summary>The blur or pixelation being dragged right now: drawn as an outline instead of recomputed.</summary>
    public Guid? DraggedEffectId { get; set; }

    /// <summary>Raised after anything visible changes (annotations, crop, selection, tool or style).</summary>
    public event EventHandler? Changed;

    public AnnotationTool Tool
    {
        get => _tool;
        set { if (_tool != value) { _tool = value; RaiseChanged(); } }
    }

    public ArgbColor Color
    {
        get => _color;
        set { if (_color != value) { _color = value; RaiseChanged(); } }
    }

    public double Thickness
    {
        get => _thickness;
        set { var v = Math.Clamp(value, MinThickness, MaxThickness); if (_thickness != v) { _thickness = v; RaiseChanged(); } }
    }

    public double FontSize
    {
        get => _fontSize;
        set { var v = Math.Clamp(value, MinFontSize, MaxFontSize); if (_fontSize != v) { _fontSize = v; RaiseChanged(); } }
    }

    public Guid? SelectedId
    {
        get => _selectedId;
        set { if (_selectedId != value) { _selectedId = value; RaiseChanged(); } }
    }

    public Annotation? Selected => _selectedId is { } id ? Find(id) : null;

    public Annotation? Find(Guid id) => Annotations.FirstOrDefault(a => a.Id == id);

    public RectD BoundsOf(Annotation annotation) => annotation.Bounds(Measurer);

    /// <summary>Records an edit that can be undone. <paramref name="previous"/> defaults to the current list.</summary>
    public void Commit(IReadOnlyList<Annotation> updated, IReadOnlyList<Annotation>? previous = null)
    {
        HasUnexportedChanges = true;
        Revision++;
        _undo.Add(new EditingState(previous ?? Annotations, CropRect));
        _redo.Clear();
        Annotations = updated;
        PruneEffects();
        RaiseChanged();
    }

    /// <summary>Shows an edit in progress (a drag) without an undo step.</summary>
    public void Preview(IReadOnlyList<Annotation> updated, bool markDirty = false)
    {
        if (markDirty) HasUnexportedChanges = true;
        Revision++;
        Annotations = updated;
        RaiseChanged();
    }

    public void Undo()
    {
        if (_undo.Count == 0) return;
        var previous = _undo[^1];
        _undo.RemoveAt(_undo.Count - 1);
        _redo.Add(new EditingState(Annotations, CropRect));
        Restore(previous);
    }

    public void Redo()
    {
        if (_redo.Count == 0) return;
        var next = _redo[^1];
        _redo.RemoveAt(_redo.Count - 1);
        _undo.Add(new EditingState(Annotations, CropRect));
        Restore(next);
    }

    private void Restore(EditingState state)
    {
        HasUnexportedChanges = true;
        Revision++;
        Annotations = state.Annotations;
        CropRect = state.Crop;
        _selectedId = null;
        PruneEffects();
        RaiseChanged();
    }

    public bool DeleteSelected()
    {
        if (_selectedId is not { } id || Find(id) is null) return false;
        _selectedId = null;
        Commit(Annotations.Where(a => a.Id != id).ToArray());
        return true;
    }

    /// <summary>Crops to <paramref name="rect"/> (within the current crop). Returns false if too small.</summary>
    public bool Crop(RectD rect)
    {
        var cropped = rect.ToEnclosingRectI().Intersect(CropRect);
        if (cropped.Width < 2 || cropped.Height < 2) return false;
        HasUnexportedChanges = true;
        Revision++;
        _undo.Add(new EditingState(Annotations, CropRect));
        _redo.Clear();
        CropRect = cropped;
        _selectedId = null;
        RaiseChanged();
        return true;
    }

    public void MarkExported(ulong exportedRevision)
    {
        if (Revision == exportedRevision) HasUnexportedChanges = false;
    }

    /// <summary>The pixels a blur or pixelation annotation shows, cached until it moves or changes.</summary>
    public PixelBuffer? EffectPatch(Annotation annotation, out RectI rect)
    {
        rect = BoundsOf(annotation).ToEnclosingRectI().Intersect(Image.Bounds);
        if (rect.IsEmpty || !annotation.Tool.IsEffect()) return null;
        if (_effects.TryGetValue(annotation.Id, out var cached) && cached.Rect == rect) return cached.Patch;
        double strength = Math.Max(1, annotation.EffectScale);
        var patch = annotation.Tool == AnnotationTool.Blur
            ? ImageEffects.Blur(Image, rect, (int)Math.Round(ImageEffects.BaseBlurRadius * strength))
            : ImageEffects.Pixelate(Image, rect, (int)Math.Round(ImageEffects.BasePixelateBlock * strength));
        _effects[annotation.Id] = (rect, patch);
        return patch;
    }

    private void PruneEffects()
    {
        var ids = Annotations.Select(a => a.Id).ToHashSet();
        foreach (var key in _effects.Keys.Where(k => !ids.Contains(k)).ToList()) _effects.Remove(key);
    }

    /// <summary>Tells views to redraw after an outside change (for example a new crop selection outline).</summary>
    public void NotifyChanged() => RaiseChanged();

    private void RaiseChanged() => Changed?.Invoke(this, EventArgs.Empty);
}
