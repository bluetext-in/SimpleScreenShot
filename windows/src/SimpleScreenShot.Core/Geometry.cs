namespace SimpleScreenShot.Core;

/// <summary>A point in image pixels (fractions allowed while drawing).</summary>
public readonly record struct PointD(double X, double Y)
{
    public static PointD operator +(PointD a, PointD b) => new(a.X + b.X, a.Y + b.Y);
    public static PointD operator -(PointD a, PointD b) => new(a.X - b.X, a.Y - b.Y);
    public PointD Offset(double dx, double dy) => new(X + dx, Y + dy);
    public double DistanceTo(PointD other) => Math.Sqrt((X - other.X) * (X - other.X) + (Y - other.Y) * (Y - other.Y));
}

public readonly record struct SizeD(double Width, double Height);

public readonly record struct SizeI(int Width, int Height)
{
    public bool IsEmpty => Width <= 0 || Height <= 0;
}

/// <summary>A rectangle with a top-left origin, in image pixels.</summary>
public readonly record struct RectD(double X, double Y, double Width, double Height)
{
    public static readonly RectD Empty = new(0, 0, 0, 0);

    public double Left => X;
    public double Top => Y;
    public double Right => X + Width;
    public double Bottom => Y + Height;
    public bool IsEmpty => !(Width > 0) || !(Height > 0);
    public PointD Center => new(X + Width / 2, Y + Height / 2);
    public PointD TopLeft => new(X, Y);
    public PointD BottomRight => new(Right, Bottom);

    public static RectD FromPoints(PointD a, PointD b) =>
        new(Math.Min(a.X, b.X), Math.Min(a.Y, b.Y), Math.Abs(a.X - b.X), Math.Abs(a.Y - b.Y));

    public static RectD FromEdges(double left, double top, double right, double bottom) =>
        new(left, top, right - left, bottom - top);

    public bool Contains(PointD p) => p.X >= X && p.X <= Right && p.Y >= Y && p.Y <= Bottom;

    public bool Contains(RectD other) =>
        other.X >= X && other.Y >= Y && other.Right <= Right && other.Bottom <= Bottom;

    public RectD Inflate(double amount) => new(X - amount, Y - amount, Width + 2 * amount, Height + 2 * amount);

    public RectD Offset(double dx, double dy) => new(X + dx, Y + dy, Width, Height);

    public RectD Intersect(RectD other)
    {
        double left = Math.Max(X, other.X), top = Math.Max(Y, other.Y);
        double right = Math.Min(Right, other.Right), bottom = Math.Min(Bottom, other.Bottom);
        return right > left && bottom > top ? FromEdges(left, top, right, bottom) : Empty;
    }

    public bool IntersectsWith(RectD other) => !Intersect(other).IsEmpty;

    public RectD Union(RectD other)
    {
        if (IsEmpty) return other;
        if (other.IsEmpty) return this;
        return FromEdges(Math.Min(X, other.X), Math.Min(Y, other.Y),
                         Math.Max(Right, other.Right), Math.Max(Bottom, other.Bottom));
    }

    /// <summary>The smallest whole-pixel rectangle that contains this one (like CGRect.integral).</summary>
    public RectI ToEnclosingRectI()
    {
        if (IsEmpty) return RectI.Empty;
        int left = (int)Math.Floor(X), top = (int)Math.Floor(Y);
        int right = (int)Math.Ceiling(Right), bottom = (int)Math.Ceiling(Bottom);
        return RectI.FromEdges(left, top, right, bottom);
    }

    /// <summary>Rounds each edge to the nearest pixel.</summary>
    public RectI ToRoundedRectI()
    {
        if (IsEmpty) return RectI.Empty;
        int left = (int)Math.Round(X), top = (int)Math.Round(Y);
        int right = (int)Math.Round(Right), bottom = (int)Math.Round(Bottom);
        return right > left && bottom > top ? RectI.FromEdges(left, top, right, bottom) : RectI.Empty;
    }

    public override string ToString() => $"({X:0.##}, {Y:0.##}, {Width:0.##} x {Height:0.##})";
}

/// <summary>A whole-pixel rectangle with a top-left origin.</summary>
public readonly record struct RectI(int X, int Y, int Width, int Height)
{
    public static readonly RectI Empty = new(0, 0, 0, 0);

    public int Left => X;
    public int Top => Y;
    public int Right => X + Width;
    public int Bottom => Y + Height;
    public bool IsEmpty => Width <= 0 || Height <= 0;
    public SizeI Size => new(Width, Height);

    public static RectI FromEdges(int left, int top, int right, int bottom) => new(left, top, right - left, bottom - top);

    public bool Contains(int x, int y) => x >= X && x < Right && y >= Y && y < Bottom;

    public bool Contains(RectI other) => other.X >= X && other.Y >= Y && other.Right <= Right && other.Bottom <= Bottom;

    public RectI Intersect(RectI other)
    {
        int left = Math.Max(X, other.X), top = Math.Max(Y, other.Y);
        int right = Math.Min(Right, other.Right), bottom = Math.Min(Bottom, other.Bottom);
        return right > left && bottom > top ? FromEdges(left, top, right, bottom) : Empty;
    }

    public bool IntersectsWith(RectI other) => !Intersect(other).IsEmpty;

    public RectI Union(RectI other)
    {
        if (IsEmpty) return other;
        if (other.IsEmpty) return this;
        return FromEdges(Math.Min(X, other.X), Math.Min(Y, other.Y), Math.Max(Right, other.Right), Math.Max(Bottom, other.Bottom));
    }

    public RectI Inflate(int amount) => new(X - amount, Y - amount, Width + 2 * amount, Height + 2 * amount);

    public RectI Offset(int dx, int dy) => new(X + dx, Y + dy, Width, Height);

    public RectD ToRectD() => new(X, Y, Width, Height);

    public override string ToString() => $"({X}, {Y}, {Width} x {Height})";
}
