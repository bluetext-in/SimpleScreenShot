namespace SimpleScreenShot.Core;

/// <summary>
/// The rectangle being selected in the region overlay, in image pixels of the frozen all-displays image.
/// Handles new selections, moving, resizing by the eight handles and arrow-key nudging, and keeps the
/// selection on the displays (it may span several). Mirrors the selection session of the Mac app.
/// </summary>
public sealed class RegionSelection
{
    /// <summary>How close (in view units) the pointer must be to a handle to grab it.</summary>
    public const double HandleReach = 8;

    private enum DragMode { None, New, Move, Resize }

    private readonly RectD _area;
    private readonly IReadOnlyList<RectI> _monitors;
    private DragMode _mode;
    private PointD _start;
    private RectD _initial;
    private int _handle = -1;

    /// <param name="imageSize">Size of the frozen image (the bounding box of all displays).</param>
    /// <param name="monitors">Display rectangles in image coordinates.</param>
    public RegionSelection(SizeI imageSize, IReadOnlyList<RectI> monitors)
    {
        _area = new RectD(0, 0, imageSize.Width, imageSize.Height);
        _monitors = monitors.Count > 0 ? monitors : [new RectI(0, 0, imageSize.Width, imageSize.Height)];
    }

    public RectD Rect { get; private set; } = RectD.Empty;

    public bool HasSelection => !Rect.IsEmpty;

    public bool IsDragging => _mode != DragMode.None;

    public IReadOnlyList<RectI> Monitors => _monitors;

    /// <summary>The selection in whole pixels, as it will be captured.</summary>
    public RectI PixelRect => Rect.ToRoundedRectI().Intersect(new RectI(0, 0, (int)_area.Width, (int)_area.Height));

    /// <summary>The display containing the whole selection, if it is on a single display.</summary>
    public RectI? SingleMonitor
    {
        get
        {
            var rect = PixelRect;
            foreach (var m in _monitors)
                if (m.Contains(rect)) return m;
            return null;
        }
    }

    /// <summary>Handle centers: 0 top-left, 1 top, 2 top-right, 3 right, 4 bottom-right, 5 bottom, 6 bottom-left, 7 left.</summary>
    public IReadOnlyList<PointD> HandlePoints
    {
        get
        {
            if (Rect.IsEmpty) return [];
            var r = Rect;
            double cx = r.X + r.Width / 2, cy = r.Y + r.Height / 2;
            return
            [
                new(r.Left, r.Top), new(cx, r.Top), new(r.Right, r.Top), new(r.Right, cy),
                new(r.Right, r.Bottom), new(cx, r.Bottom), new(r.Left, r.Bottom), new(r.Left, cy),
            ];
        }
    }

    /// <summary>The handle under the point, or -1.</summary>
    public int HandleAt(PointD point, double pixelsPerViewUnit)
    {
        double reach = HandleReach * Math.Max(pixelsPerViewUnit, 0.01);
        var handles = HandlePoints;
        for (int i = 0; i < handles.Count; i++)
        {
            if (Math.Abs(handles[i].X - point.X) <= reach && Math.Abs(handles[i].Y - point.Y) <= reach) return i;
        }
        return -1;
    }

    /// <summary>Starts a drag: resize by a handle, move from inside, or a new selection elsewhere.</summary>
    public void Begin(PointD point, double pixelsPerViewUnit)
    {
        point = ClampToArea(point);
        _start = point;
        _initial = Rect;
        _handle = HandleAt(point, pixelsPerViewUnit);
        if (_handle >= 0) _mode = DragMode.Resize;
        else if (!Rect.IsEmpty && Rect.Contains(point)) _mode = DragMode.Move;
        else
        {
            _mode = DragMode.New;
            Rect = RectD.Empty;
        }
    }

    public void Drag(PointD point)
    {
        point = ClampToArea(point);
        switch (_mode)
        {
            case DragMode.New:
                Rect = RectD.FromPoints(_start, point);
                break;
            case DragMode.Move:
                Rect = ClampInto(_initial.Offset(point.X - _start.X, point.Y - _start.Y), _area);
                break;
            case DragMode.Resize:
                double left = _initial.Left, top = _initial.Top, right = _initial.Right, bottom = _initial.Bottom;
                if (_handle is 0 or 6 or 7) left = Math.Min(point.X, right - 1);
                if (_handle is 2 or 3 or 4) right = Math.Max(point.X, left + 1);
                if (_handle is 0 or 1 or 2) top = Math.Min(point.Y, bottom - 1);
                if (_handle is 4 or 5 or 6) bottom = Math.Max(point.Y, top + 1);
                Rect = RectD.FromEdges(left, top, right, bottom);
                break;
        }
    }

    /// <summary>Ends the drag. A click that made no real selection leaves nothing selected.</summary>
    public void End()
    {
        if (_mode == DragMode.New && (Rect.Width < 2 || Rect.Height < 2)) Rect = RectD.Empty;
        _mode = DragMode.None;
        _handle = -1;
    }

    /// <summary>Abandons a drag in progress (Escape): the selection goes back to what it was before it.</summary>
    public void CancelDrag()
    {
        if (_mode == DragMode.None) return;
        Rect = _initial;
        _mode = DragMode.None;
        _handle = -1;
    }

    /// <summary>Selects a rectangle directly (for example a whole display).</summary>
    public void Select(RectD rect) => Rect = ClampInto(rect, _area).Intersect(_area);

    public void Clear()
    {
        Rect = RectD.Empty;
        _mode = DragMode.None;
    }

    /// <summary>
    /// Arrow keys: move by <paramref name="dx"/>/<paramref name="dy"/>, or with <paramref name="resize"/> grow from
    /// the bottom-right corner. A selection on one display stays on it; one across displays stays within
    /// all of them. Returns false (beep) when nothing can change.
    /// </summary>
    public bool Nudge(int dx, int dy, bool resize)
    {
        if (Rect.IsEmpty) return false;
        var bounds = SingleMonitor is { } single ? single.ToRectD() : _area;
        RectD target;
        if (resize)
        {
            double width = Math.Clamp(Rect.Width + dx, 2, Math.Max(2, bounds.Right - Rect.Left));
            double height = Math.Clamp(Rect.Height + dy, 2, Math.Max(2, bounds.Bottom - Rect.Top));
            target = new RectD(Rect.X, Rect.Y, width, height);
        }
        else
        {
            target = ClampInto(Rect.Offset(dx, dy), bounds);
        }
        if (target == Rect || !_monitors.Any(m => m.ToRectD().IntersectsWith(target))) return false;
        Rect = target;
        return true;
    }

    private PointD ClampToArea(PointD p) => new(Math.Clamp(p.X, _area.Left, _area.Right), Math.Clamp(p.Y, _area.Top, _area.Bottom));

    private static RectD ClampInto(RectD rect, RectD bounds)
    {
        double x = rect.Width >= bounds.Width ? bounds.X : Math.Clamp(rect.X, bounds.Left, bounds.Right - rect.Width);
        double y = rect.Height >= bounds.Height ? bounds.Y : Math.Clamp(rect.Y, bounds.Top, bounds.Bottom - rect.Height);
        return new RectD(x, y, Math.Min(rect.Width, bounds.Width), Math.Min(rect.Height, bounds.Height));
    }

    /// <summary>
    /// Where to put a toolbar of <paramref name="toolbar"/> size (image pixels) for the selection: below its
    /// bottom-right corner if there is room on that display, otherwise above it, otherwise inside it.
    /// Always on a display, never in a gap between displays.
    /// </summary>
    public PointD ToolbarOrigin(SizeD toolbar, double gap)
    {
        var rect = Rect.IsEmpty ? new RectD(0, 0, 1, 1) : Rect;
        var corner = new PointD(Math.Max(rect.Left, rect.Right - 1), Math.Max(rect.Top, rect.Bottom - 1));
        var monitor = MonitorContaining(corner) ?? MonitorContaining(rect.Center) ?? _monitors[0].ToRectD();
        double x = Math.Clamp(rect.Right - toolbar.Width, monitor.Left + gap, Math.Max(monitor.Left + gap, monitor.Right - toolbar.Width - gap));
        double y;
        if (rect.Bottom + gap + toolbar.Height <= monitor.Bottom - gap) y = rect.Bottom + gap;
        else if (rect.Top - gap - toolbar.Height >= monitor.Top + gap) y = rect.Top - gap - toolbar.Height;
        else y = Math.Max(monitor.Top + gap, Math.Min(rect.Bottom, monitor.Bottom) - toolbar.Height - gap);
        return new PointD(x, y);
    }

    /// <summary>Where the size label goes: just above the selection's top-left corner, or inside it.</summary>
    public PointD LabelOrigin(SizeD label, double gap)
    {
        var rect = Rect;
        var monitor = MonitorContaining(new PointD(rect.Left + 0.5, rect.Top + 0.5)) ?? MonitorContaining(rect.Center) ?? _monitors[0].ToRectD();
        double x = Math.Clamp(rect.Left, monitor.Left + gap, Math.Max(monitor.Left + gap, monitor.Right - label.Width - gap));
        double y = rect.Top - gap - label.Height >= monitor.Top ? rect.Top - gap - label.Height : rect.Top + gap;
        return new PointD(x, y);
    }

    private RectD? MonitorContaining(PointD point)
    {
        foreach (var m in _monitors)
        {
            var r = m.ToRectD();
            if (point.X >= r.Left && point.X < r.Right && point.Y >= r.Top && point.Y < r.Bottom) return r;
        }
        return null;
    }
}
