namespace SimpleScreenShot.Core;

/// <summary>
/// 32-bit BGRA pixels in top-down rows with premultiplied alpha, the layout GDI captures and Win2D draw.
/// Screen captures are opaque (A = 255), where straight and premultiplied alpha are the same. Areas of an
/// all-displays capture that no display covers are fully transparent (all four bytes 0).
/// </summary>
public sealed class PixelBuffer
{
    public int Width { get; }
    public int Height { get; }
    public byte[] Pixels { get; }
    public int Stride => Width * 4;
    public SizeI Size => new(Width, Height);
    public RectI Bounds => new(0, 0, Width, Height);

    public PixelBuffer(int width, int height)
    {
        if (width <= 0 || height <= 0) throw new ArgumentOutOfRangeException(nameof(width), "An image needs at least one pixel.");
        Width = width;
        Height = height;
        Pixels = new byte[checked(width * height * 4)];
    }

    public PixelBuffer(int width, int height, byte[] pixels)
    {
        if (width <= 0 || height <= 0) throw new ArgumentOutOfRangeException(nameof(width), "An image needs at least one pixel.");
        ArgumentNullException.ThrowIfNull(pixels);
        if (pixels.Length != checked(width * height * 4))
            throw new ArgumentException($"Expected {width * height * 4} bytes for {width} x {height}, got {pixels.Length}.", nameof(pixels));
        Width = width;
        Height = height;
        Pixels = pixels;
    }

    public PixelBuffer Clone() => new(Width, Height, (byte[])Pixels.Clone());

    /// <summary>Copies the part of the image inside <paramref name="rect"/>, clipped to the image.</summary>
    public PixelBuffer Crop(RectI rect)
    {
        var clipped = rect.Intersect(Bounds);
        if (clipped.IsEmpty) throw new ArgumentException($"Crop {rect} is outside the {Width} x {Height} image.", nameof(rect));
        var result = new PixelBuffer(clipped.Width, clipped.Height);
        int rowBytes = clipped.Width * 4;
        for (int y = 0; y < clipped.Height; y++)
        {
            Buffer.BlockCopy(Pixels, ((clipped.Y + y) * Width + clipped.X) * 4, result.Pixels, y * rowBytes, rowBytes);
        }
        return result;
    }

    /// <summary>
    /// A smaller copy whose longer side is at most <paramref name="maxDimension"/> (box filter), for previews
    /// and thumbnails. Returns this image when it is already small enough.
    /// </summary>
    public PixelBuffer Downscale(int maxDimension)
    {
        int longest = Math.Max(Width, Height);
        if (maxDimension <= 0 || longest <= maxDimension) return this;
        double factor = (double)longest / maxDimension;
        int w = Math.Max(1, (int)Math.Round(Width / factor)), h = Math.Max(1, (int)Math.Round(Height / factor));
        var result = new PixelBuffer(w, h);
        var dst = result.Pixels;
        for (int y = 0; y < h; y++)
        {
            int y0 = (int)((long)y * Height / h), y1 = Math.Max(y0 + 1, (int)((long)(y + 1) * Height / h));
            for (int x = 0; x < w; x++)
            {
                int x0 = (int)((long)x * Width / w), x1 = Math.Max(x0 + 1, (int)((long)(x + 1) * Width / w));
                long b = 0, g = 0, r = 0, a = 0;
                for (int sy = y0; sy < y1; sy++)
                {
                    int i = (sy * Width + x0) * 4;
                    for (int sx = x0; sx < x1; sx++, i += 4)
                    {
                        b += Pixels[i]; g += Pixels[i + 1]; r += Pixels[i + 2]; a += Pixels[i + 3];
                    }
                }
                long count = (long)(x1 - x0) * (y1 - y0);
                int d = (y * w + x) * 4;
                dst[d] = (byte)(b / count); dst[d + 1] = (byte)(g / count); dst[d + 2] = (byte)(r / count); dst[d + 3] = (byte)(a / count);
            }
        }
        return result;
    }

    /// <summary>Copies <paramref name="source"/> into this image at (x, y), replacing pixels (no blending).</summary>
    public void CopyFrom(PixelBuffer source, int x, int y)
    {
        var target = new RectI(x, y, source.Width, source.Height).Intersect(Bounds);
        if (target.IsEmpty) return;
        int rowBytes = target.Width * 4;
        for (int row = 0; row < target.Height; row++)
        {
            int sourceOffset = ((target.Y - y + row) * source.Width + (target.X - x)) * 4;
            int targetOffset = ((target.Y + row) * Width + target.X) * 4;
            Buffer.BlockCopy(source.Pixels, sourceOffset, Pixels, targetOffset, rowBytes);
        }
    }

    /// <summary>The pixel's color with straight alpha.</summary>
    public ArgbColor GetColor(int x, int y)
    {
        int i = (y * Width + x) * 4;
        byte a = Pixels[i + 3];
        return new ArgbColor(a, Unpremultiply(Pixels[i + 2], a), Unpremultiply(Pixels[i + 1], a), Unpremultiply(Pixels[i], a));
    }

    public void SetColor(int x, int y, ArgbColor color)
    {
        int i = (y * Width + x) * 4;
        Pixels[i] = Premultiply(color.B, color.A);
        Pixels[i + 1] = Premultiply(color.G, color.A);
        Pixels[i + 2] = Premultiply(color.R, color.A);
        Pixels[i + 3] = color.A;
    }

    public void Fill(ArgbColor color)
    {
        byte b = Premultiply(color.B, color.A), g = Premultiply(color.G, color.A), r = Premultiply(color.R, color.A);
        for (int i = 0; i < Pixels.Length; i += 4)
        {
            Pixels[i] = b; Pixels[i + 1] = g; Pixels[i + 2] = r; Pixels[i + 3] = color.A;
        }
    }

    public bool IsOpaque
    {
        get
        {
            for (int i = 3; i < Pixels.Length; i += 4)
                if (Pixels[i] != 255) return false;
            return true;
        }
    }

    /// <summary>Sets every alpha byte to 255 (GDI leaves alpha at 0 when it captures the screen).</summary>
    public void MakeOpaque()
    {
        for (int i = 3; i < Pixels.Length; i += 4) Pixels[i] = 255;
    }

    /// <summary>
    /// Makes everything outside <paramref name="keep"/> fully transparent and everything inside opaque.
    /// Used for all-displays captures, whose gaps between displays of different sizes stay transparent.
    /// </summary>
    public void KeepOnly(IReadOnlyList<RectI> keep)
    {
        var rects = keep.Select(r => r.Intersect(Bounds)).Where(r => !r.IsEmpty).ToArray();
        for (int y = 0; y < Height; y++)
        {
            int rowStart = y * Width * 4;
            for (int x = 0; x < Width; x++)
            {
                bool inside = false;
                foreach (var rect in rects)
                {
                    if (rect.Contains(x, y)) { inside = true; break; }
                }
                int i = rowStart + x * 4;
                if (inside) Pixels[i + 3] = 255;
                else { Pixels[i] = 0; Pixels[i + 1] = 0; Pixels[i + 2] = 0; Pixels[i + 3] = 0; }
            }
        }
    }

    /// <summary>A copy composited onto an opaque background, for JPEG and clipboard bitmaps without alpha.</summary>
    public PixelBuffer FlattenOnto(ArgbColor background)
    {
        var result = new PixelBuffer(Width, Height);
        var src = Pixels;
        var dst = result.Pixels;
        for (int i = 0; i < src.Length; i += 4)
        {
            int a = src[i + 3];
            int inverse = 255 - a;
            dst[i] = (byte)(src[i] + (background.B * inverse + 127) / 255);
            dst[i + 1] = (byte)(src[i + 1] + (background.G * inverse + 127) / 255);
            dst[i + 2] = (byte)(src[i + 2] + (background.R * inverse + 127) / 255);
            dst[i + 3] = 255;
        }
        return result;
    }

    /// <summary>Straight-alpha RGBA bytes (PNG order).</summary>
    public byte[] ToStraightRgba()
    {
        var rgba = new byte[Pixels.Length];
        for (int i = 0; i < Pixels.Length; i += 4)
        {
            byte a = Pixels[i + 3];
            rgba[i] = Unpremultiply(Pixels[i + 2], a);
            rgba[i + 1] = Unpremultiply(Pixels[i + 1], a);
            rgba[i + 2] = Unpremultiply(Pixels[i], a);
            rgba[i + 3] = a;
        }
        return rgba;
    }

    public static PixelBuffer FromStraightRgba(int width, int height, byte[] rgba)
    {
        var image = new PixelBuffer(width, height);
        var p = image.Pixels;
        for (int i = 0; i < p.Length; i += 4)
        {
            byte a = rgba[i + 3];
            p[i] = Premultiply(rgba[i + 2], a);
            p[i + 1] = Premultiply(rgba[i + 1], a);
            p[i + 2] = Premultiply(rgba[i], a);
            p[i + 3] = a;
        }
        return image;
    }

    /// <summary>Converts premultiplied BGRA (Win2D render targets) into straight BGRA, in place.</summary>
    public static void UnpremultiplyInPlace(byte[] bgra)
    {
        for (int i = 0; i < bgra.Length; i += 4)
        {
            byte a = bgra[i + 3];
            if (a == 255) continue;
            bgra[i] = Unpremultiply(bgra[i], a);
            bgra[i + 1] = Unpremultiply(bgra[i + 1], a);
            bgra[i + 2] = Unpremultiply(bgra[i + 2], a);
        }
    }

    public static byte Premultiply(byte value, byte alpha) =>
        alpha == 255 ? value : (byte)((value * alpha + 127) / 255);

    public static byte Unpremultiply(byte value, byte alpha) =>
        alpha == 255 ? value : alpha == 0 ? (byte)0 : (byte)Math.Min(255, (value * 255 + alpha / 2) / alpha);
}
