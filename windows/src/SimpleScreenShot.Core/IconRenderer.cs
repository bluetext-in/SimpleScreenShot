namespace SimpleScreenShot.Core;

/// <summary>
/// Draws the SimpleScreenShot icon: a blue gradient rounded square with white viewfinder corners and a
/// center dot. Geometry and colors follow Tools/MakeIcon.swift (relative to the rounded square). macOS
/// insets the square to 80% of the canvas and adds a drop shadow; Windows icons fill more of the canvas
/// and have no shadow, so <paramref name="bodyFraction"/> defaults to 0.9.
/// Shapes are drawn with signed distance fields, which gives smooth edges without a graphics library, so
/// the same code makes the .ico and MSIX images at build time and the tray icon at run time.
/// </summary>
public static class IconRenderer
{
    private static readonly (double R, double G, double B) Top = (0.30, 0.66, 1.0);
    private static readonly (double R, double G, double B) Bottom = (0.04, 0.36, 0.92);

    public static PixelBuffer Render(int size, double bodyFraction = 0.9) => RenderOnCanvas(size, size, size, bodyFraction);

    /// <summary>The icon (<paramref name="iconSize"/> pixels) centered on a transparent canvas, for tiles and splash screens.</summary>
    public static PixelBuffer RenderOnCanvas(int width, int height, int iconSize, double bodyFraction = 0.9)
    {
        var image = new PixelBuffer(width, height);
        double s = iconSize;
        double body = s * bodyFraction;
        // Small icons keep at least half a pixel of margin so the edge stays smooth.
        body = Math.Min(body, s - 1);
        double cx = width / 2.0, cy = height / 2.0;
        double half = body / 2;
        double corner = body * 0.225;
        double top = cy - half;

        double stroke = Math.Max(body * 0.045, 1.25);
        double finder = body * 0.25;
        double arm = Math.Max(body * 0.12, stroke * 1.6);
        double dot = Math.Max(body * 0.04, 0.9);

        var segments = new List<(double Ax, double Ay, double Bx, double By)>();
        foreach (var (sx, sy) in new[] { (-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0) })
        {
            double px = cx + sx * finder, py = cy + sy * finder;
            segments.Add((px - sx * arm, py, px, py));
            segments.Add((px, py, px, py - sy * arm));
        }

        for (int y = 0; y < height; y++)
        {
            for (int x = 0; x < width; x++)
            {
                double px = x + 0.5, py = y + 0.5;
                double bodyCoverage = Coverage(RoundedBox(px - cx, py - cy, half, half, corner));
                if (bodyCoverage <= 0) continue;

                // Vertical gradient, light at the top, plus a soft white glow over the top half.
                double t = Math.Clamp((py - top) / body, 0, 1);
                double r = Top.R + (Bottom.R - Top.R) * t;
                double g = Top.G + (Bottom.G - Top.G) * t;
                double b = Top.B + (Bottom.B - Top.B) * t;
                double glow = 0.22 * Math.Clamp(1 - t * 2, 0, 1);
                r += (1 - r) * glow; g += (1 - g) * glow; b += (1 - b) * glow;

                double mark = 0;
                foreach (var seg in segments)
                    mark = Math.Max(mark, Coverage(Capsule(px, py, seg.Ax, seg.Ay, seg.Bx, seg.By) - stroke / 2));
                mark = Math.Max(mark, Coverage(Math.Sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy)) - dot));
                mark *= 0.96;
                r += (1 - r) * mark; g += (1 - g) * mark; b += (1 - b) * mark;

                image.SetColor(x, y, new ArgbColor(
                    ToByte(bodyCoverage), ToByte(r), ToByte(g), ToByte(b)));
            }
        }
        return image;
    }

    private static byte ToByte(double value) => (byte)Math.Clamp(Math.Round(value * 255), 0, 255);

    /// <summary>Pixel coverage from a signed distance in pixels (negative inside).</summary>
    private static double Coverage(double distance) => Math.Clamp(0.5 - distance, 0, 1);

    private static double RoundedBox(double x, double y, double halfWidth, double halfHeight, double radius)
    {
        double qx = Math.Abs(x) - (halfWidth - radius);
        double qy = Math.Abs(y) - (halfHeight - radius);
        double outside = Math.Sqrt(Math.Max(qx, 0) * Math.Max(qx, 0) + Math.Max(qy, 0) * Math.Max(qy, 0));
        return outside + Math.Min(Math.Max(qx, qy), 0) - radius;
    }

    private static double Capsule(double px, double py, double ax, double ay, double bx, double by)
    {
        double pax = px - ax, pay = py - ay, bax = bx - ax, bay = by - ay;
        double lengthSquared = bax * bax + bay * bay;
        double h = lengthSquared > 0 ? Math.Clamp((pax * bax + pay * bay) / lengthSquared, 0, 1) : 0;
        double dx = pax - bax * h, dy = pay - bay * h;
        return Math.Sqrt(dx * dx + dy * dy);
    }
}

/// <summary>Writes Windows .ico files with PNG-compressed images (supported since Windows Vista).</summary>
public static class IcoWriter
{
    public static byte[] Write(IReadOnlyList<(int Size, byte[] Png)> images)
    {
        using var stream = new MemoryStream();
        using var writer = new BinaryWriter(stream);
        writer.Write((ushort)0);              // reserved
        writer.Write((ushort)1);              // type: icon
        writer.Write((ushort)images.Count);
        int offset = 6 + 16 * images.Count;
        foreach (var (size, png) in images)
        {
            writer.Write((byte)(size >= 256 ? 0 : size));
            writer.Write((byte)(size >= 256 ? 0 : size));
            writer.Write((byte)0);            // palette colors
            writer.Write((byte)0);            // reserved
            writer.Write((ushort)1);          // planes
            writer.Write((ushort)32);         // bits per pixel
            writer.Write(png.Length);
            writer.Write(offset);
            offset += png.Length;
        }
        foreach (var (_, png) in images) writer.Write(png);
        writer.Flush();
        return stream.ToArray();
    }
}
