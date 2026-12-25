namespace SimpleScreenShot.Core;

/// <summary>Blur and pixelation for redacting parts of a screenshot, computed on the CPU.</summary>
public static class ImageEffects
{
    /// <summary>Blur radius in pixels at strength 1 (the Mac app uses a Gaussian blur of radius 12).</summary>
    public const int BaseBlurRadius = 12;

    /// <summary>Pixelation block size in pixels at strength 1 (the Mac app uses 18).</summary>
    public const int BasePixelateBlock = 18;

    /// <summary>
    /// A blurred copy of <paramref name="region"/>. Three box blurs in each direction approximate a Gaussian
    /// with a standard deviation close to <paramref name="radius"/>. Pixels around the region are included
    /// (and the image edge is extended), as if the whole image were blurred and the region cut out of it.
    /// </summary>
    public static PixelBuffer Blur(PixelBuffer source, RectI region, int radius)
    {
        var target = region.Intersect(source.Bounds);
        if (target.IsEmpty) throw new ArgumentException("The blur area is outside the image.", nameof(region));
        radius = Math.Max(1, radius);
        var work = target.Inflate(radius * 3).Intersect(source.Bounds);
        var buffer = source.Crop(work);
        int w = buffer.Width, h = buffer.Height;
        var data = buffer.Pixels;

        int maxLength = Math.Max(w, h);
        var line = new int[maxLength * 4];
        var output = new int[maxLength * 4];
        for (int pass = 0; pass < 3; pass++)
        {
            for (int y = 0; y < h; y++)
            {
                int start = y * w * 4;
                for (int i = 0; i < w * 4; i++) line[i] = data[start + i];
                BoxBlurLine(line, output, w, radius);
                for (int i = 0; i < w * 4; i++) data[start + i] = (byte)output[i];
            }
        }
        for (int pass = 0; pass < 3; pass++)
        {
            for (int x = 0; x < w; x++)
            {
                for (int y = 0; y < h; y++)
                {
                    int s = (y * w + x) * 4;
                    line[y * 4] = data[s]; line[y * 4 + 1] = data[s + 1]; line[y * 4 + 2] = data[s + 2]; line[y * 4 + 3] = data[s + 3];
                }
                BoxBlurLine(line, output, h, radius);
                for (int y = 0; y < h; y++)
                {
                    int s = (y * w + x) * 4;
                    data[s] = (byte)output[y * 4]; data[s + 1] = (byte)output[y * 4 + 1];
                    data[s + 2] = (byte)output[y * 4 + 2]; data[s + 3] = (byte)output[y * 4 + 3];
                }
            }
        }
        return buffer.Crop(target.Offset(-work.X, -work.Y));
    }

    /// <summary>One box blur over <paramref name="count"/> BGRA pixels with the ends extended.</summary>
    private static void BoxBlurLine(int[] input, int[] output, int count, int radius)
    {
        int window = radius * 2 + 1;
        for (int c = 0; c < 4; c++)
        {
            int sum = 0;
            for (int i = -radius; i <= radius; i++) sum += input[Math.Clamp(i, 0, count - 1) * 4 + c];
            for (int i = 0; i < count; i++)
            {
                output[i * 4 + c] = (sum + window / 2) / window;
                int add = Math.Min(i + radius + 1, count - 1);
                int remove = Math.Max(i - radius, 0);
                sum += input[add * 4 + c] - input[remove * 4 + c];
            }
        }
    }

    /// <summary>
    /// A pixelated copy of <paramref name="region"/>. Blocks sit on a grid anchored at the image's top-left
    /// corner, so they don't shift when the area is moved or resized, and each block shows the average of
    /// all its pixels.
    /// </summary>
    public static PixelBuffer Pixelate(PixelBuffer source, RectI region, int blockSize)
    {
        var target = region.Intersect(source.Bounds);
        if (target.IsEmpty) throw new ArgumentException("The pixelation area is outside the image.", nameof(region));
        blockSize = Math.Max(2, blockSize);
        var result = new PixelBuffer(target.Width, target.Height);
        var src = source.Pixels;
        var dst = result.Pixels;
        int firstBlockX = target.X / blockSize, lastBlockX = (target.Right - 1) / blockSize;
        int firstBlockY = target.Y / blockSize, lastBlockY = (target.Bottom - 1) / blockSize;
        for (int by = firstBlockY; by <= lastBlockY; by++)
        {
            for (int bx = firstBlockX; bx <= lastBlockX; bx++)
            {
                var block = new RectI(bx * blockSize, by * blockSize, blockSize, blockSize).Intersect(source.Bounds);
                long b = 0, g = 0, r = 0, a = 0;
                for (int y = block.Y; y < block.Bottom; y++)
                {
                    int i = (y * source.Width + block.X) * 4;
                    for (int x = block.X; x < block.Right; x++, i += 4)
                    {
                        b += src[i]; g += src[i + 1]; r += src[i + 2]; a += src[i + 3];
                    }
                }
                long count = (long)block.Width * block.Height;
                byte ab = (byte)((b + count / 2) / count), ag = (byte)((g + count / 2) / count);
                byte ar = (byte)((r + count / 2) / count), aa = (byte)((a + count / 2) / count);
                var fill = block.Intersect(target);
                for (int y = fill.Y; y < fill.Bottom; y++)
                {
                    int i = ((y - target.Y) * target.Width + (fill.X - target.X)) * 4;
                    for (int x = fill.X; x < fill.Right; x++, i += 4)
                    {
                        dst[i] = ab; dst[i + 1] = ag; dst[i + 2] = ar; dst[i + 3] = aa;
                    }
                }
            }
        }
        return result;
    }
}
