namespace SimpleScreenShot.Core;

/// <summary>A display in Windows virtual-screen coordinates (physical pixels; the primary display starts at 0, 0).</summary>
public sealed record MonitorDescriptor(RectI Bounds, RectI WorkArea, double Scale, bool IsPrimary, string Name);

/// <summary>
/// The arrangement of all displays. Windows already lays displays out in physical pixels in their real
/// arrangement, so capturing the bounding box of all displays gives the stitched "all displays" image
/// directly; areas no display covers are made transparent.
/// </summary>
public sealed class DesktopLayout
{
    public DesktopLayout(IReadOnlyList<MonitorDescriptor> monitors)
    {
        if (monitors.Count == 0) throw new ArgumentException("At least one display is needed.", nameof(monitors));
        Monitors = monitors;
        var bounds = monitors[0].Bounds;
        foreach (var m in monitors.Skip(1)) bounds = bounds.Union(m.Bounds);
        VirtualBounds = bounds;
    }

    public IReadOnlyList<MonitorDescriptor> Monitors { get; }

    /// <summary>The bounding box of every display, in virtual-screen coordinates.</summary>
    public RectI VirtualBounds { get; }

    public int Count => Monitors.Count;

    public MonitorDescriptor Primary => Monitors.FirstOrDefault(m => m.IsPrimary) ?? Monitors[0];

    /// <summary>Display rectangles relative to the top-left of <see cref="VirtualBounds"/> (image coordinates).</summary>
    public IReadOnlyList<RectI> MonitorRectsInImage =>
        Monitors.Select(m => m.Bounds.Offset(-VirtualBounds.X, -VirtualBounds.Y)).ToArray();

    public RectI ToImage(RectI virtualRect) => virtualRect.Offset(-VirtualBounds.X, -VirtualBounds.Y);

    public RectI ToVirtual(RectI imageRect) => imageRect.Offset(VirtualBounds.X, VirtualBounds.Y);

    /// <summary>The display containing the point (virtual coordinates), or the nearest one.</summary>
    public MonitorDescriptor MonitorAt(int x, int y)
    {
        foreach (var m in Monitors)
            if (m.Bounds.Contains(x, y)) return m;
        return Monitors.MinBy(m => DistanceSquared(m.Bounds, x, y))!;
    }

    private static long DistanceSquared(RectI r, int x, int y)
    {
        long dx = x < r.Left ? r.Left - x : x >= r.Right ? x - r.Right + 1 : 0;
        long dy = y < r.Top ? r.Top - y : y >= r.Bottom ? y - r.Bottom + 1 : 0;
        return dx * dx + dy * dy;
    }
}
