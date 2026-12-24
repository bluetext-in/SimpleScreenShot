using System.Buffers.Binary;

namespace SimpleScreenShot.Core;

/// <summary>
/// Device-independent bitmaps as the Windows clipboard stores them (CF_DIB / CF_DIBV5): a
/// BITMAPINFOHEADER (or V4/V5 header) followed by the pixel rows, without a file header.
/// </summary>
public static class Dib
{
    private const int BiRgb = 0;
    private const int BiBitfields = 3;

    /// <summary>
    /// A 24-bit bottom-up CF_DIB. Transparent areas are flattened onto white, because many programs ignore
    /// the alpha byte of 32-bit clipboard bitmaps and would show them black. The clipboard's "PNG" format
    /// keeps the transparency for programs that read it.
    /// </summary>
    public static byte[] Encode(PixelBuffer image)
    {
        var flat = image.IsOpaque ? image : image.FlattenOnto(ArgbColor.White);
        int stride = (image.Width * 3 + 3) & ~3;
        var data = new byte[40 + stride * image.Height];
        var span = data.AsSpan();
        BinaryPrimitives.WriteInt32LittleEndian(span, 40);                 // biSize
        BinaryPrimitives.WriteInt32LittleEndian(span[4..], image.Width);   // biWidth
        BinaryPrimitives.WriteInt32LittleEndian(span[8..], image.Height);  // biHeight (positive: bottom-up)
        BinaryPrimitives.WriteInt16LittleEndian(span[12..], 1);            // biPlanes
        BinaryPrimitives.WriteInt16LittleEndian(span[14..], 24);           // biBitCount
        BinaryPrimitives.WriteInt32LittleEndian(span[16..], BiRgb);        // biCompression
        BinaryPrimitives.WriteInt32LittleEndian(span[20..], stride * image.Height); // biSizeImage
        BinaryPrimitives.WriteInt32LittleEndian(span[24..], 3780);         // 96 DPI in pixels per meter
        BinaryPrimitives.WriteInt32LittleEndian(span[28..], 3780);
        var pixels = flat.Pixels;
        for (int y = 0; y < image.Height; y++)
        {
            int src = y * image.Width * 4;
            int dst = 40 + (image.Height - 1 - y) * stride;
            for (int x = 0; x < image.Width; x++, src += 4, dst += 3)
            {
                data[dst] = pixels[src];
                data[dst + 1] = pixels[src + 1];
                data[dst + 2] = pixels[src + 2];
            }
        }
        return data;
    }

    /// <summary>Decodes 24- and 32-bit CF_DIB or CF_DIBV5 data. Returns null for formats it doesn't handle.</summary>
    public static PixelBuffer? Decode(ReadOnlySpan<byte> dib)
    {
        if (dib.Length < 40) return null;
        int headerSize = BinaryPrimitives.ReadInt32LittleEndian(dib);
        if (headerSize < 40 || headerSize > dib.Length) return null;
        int width = BinaryPrimitives.ReadInt32LittleEndian(dib[4..]);
        int rawHeight = BinaryPrimitives.ReadInt32LittleEndian(dib[8..]);
        int bitCount = BinaryPrimitives.ReadInt16LittleEndian(dib[14..]);
        int compression = BinaryPrimitives.ReadInt32LittleEndian(dib[16..]);
        int colorsUsed = BinaryPrimitives.ReadInt32LittleEndian(dib[32..]);
        bool topDown = rawHeight < 0;
        int height = Math.Abs(rawHeight);
        if (width <= 0 || height <= 0 || width > 65535 || height > 65535) return null;
        if (bitCount != 24 && bitCount != 32) return null;
        if (compression != BiRgb && compression != BiBitfields) return null;

        uint redMask = 0x00FF0000, greenMask = 0x0000FF00, blueMask = 0x000000FF, alphaMask = 0;
        int pixelOffset = headerSize;
        if (compression == BiBitfields)
        {
            if (headerSize >= 52)
            {
                redMask = BinaryPrimitives.ReadUInt32LittleEndian(dib[40..]);
                greenMask = BinaryPrimitives.ReadUInt32LittleEndian(dib[44..]);
                blueMask = BinaryPrimitives.ReadUInt32LittleEndian(dib[48..]);
                if (headerSize >= 56) alphaMask = BinaryPrimitives.ReadUInt32LittleEndian(dib[52..]);
            }
            else
            {
                if (dib.Length < 52) return null;
                redMask = BinaryPrimitives.ReadUInt32LittleEndian(dib[40..]);
                greenMask = BinaryPrimitives.ReadUInt32LittleEndian(dib[44..]);
                blueMask = BinaryPrimitives.ReadUInt32LittleEndian(dib[48..]);
                pixelOffset += 12;
            }
        }
        else if (bitCount == 32 && headerSize >= 56)
        {
            // V4/V5 headers carry an alpha mask even for BI_RGB.
            alphaMask = BinaryPrimitives.ReadUInt32LittleEndian(dib[52..]);
        }
        if (colorsUsed > 0 && colorsUsed < 4096) pixelOffset += colorsUsed * 4;

        int stride = ((width * bitCount + 31) / 32) * 4;
        if ((long)pixelOffset + (long)stride * height > dib.Length) return null;

        var image = new PixelBuffer(width, height);
        var dst = image.Pixels;
        bool anyAlpha = false;
        for (int y = 0; y < height; y++)
        {
            int row = pixelOffset + (topDown ? y : height - 1 - y) * stride;
            int d = y * width * 4;
            for (int x = 0; x < width; x++, d += 4)
            {
                if (bitCount == 24)
                {
                    int s = row + x * 3;
                    dst[d] = dib[s]; dst[d + 1] = dib[s + 1]; dst[d + 2] = dib[s + 2]; dst[d + 3] = 255;
                }
                else
                {
                    uint value = BinaryPrimitives.ReadUInt32LittleEndian(dib[(row + x * 4)..]);
                    dst[d + 2] = Extract(value, redMask);
                    dst[d + 1] = Extract(value, greenMask);
                    dst[d] = Extract(value, blueMask);
                    byte a = alphaMask != 0 ? Extract(value, alphaMask) : (byte)((value >> 24) & 0xFF);
                    dst[d + 3] = a;
                    if (a != 0) anyAlpha = true;
                }
            }
        }
        if (bitCount == 32)
        {
            if (!anyAlpha)
            {
                // A 32-bit bitmap whose alpha bytes are all zero is really "BGRX": treat it as opaque.
                image.MakeOpaque();
            }
            else
            {
                // Clipboard DIBs carry straight alpha; PixelBuffer stores premultiplied.
                for (int i = 0; i < dst.Length; i += 4)
                {
                    byte a = dst[i + 3];
                    dst[i] = PixelBuffer.Premultiply(dst[i], a);
                    dst[i + 1] = PixelBuffer.Premultiply(dst[i + 1], a);
                    dst[i + 2] = PixelBuffer.Premultiply(dst[i + 2], a);
                }
            }
        }
        return image;
    }

    private static byte Extract(uint value, uint mask)
    {
        if (mask == 0) return 0;
        int shift = System.Numerics.BitOperations.TrailingZeroCount(mask);
        uint max = mask >> shift;
        uint component = (value & mask) >> shift;
        return max == 255 ? (byte)component : (byte)(component * 255 / max);
    }
}
