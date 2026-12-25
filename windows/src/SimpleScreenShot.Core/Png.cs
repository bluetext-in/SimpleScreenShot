using System.Buffers.Binary;
using System.IO.Compression;
using System.Text;

namespace SimpleScreenShot.Core;

/// <summary>
/// A small PNG encoder (8-bit RGB or RGBA) and a decoder for the common non-interlaced 8-bit formats.
/// Used for history files and the clipboard's "PNG" format without going through WinRT.
/// </summary>
public static class Png
{
    private static readonly byte[] Signature = [137, 80, 78, 71, 13, 10, 26, 10];

    public static byte[] Encode(PixelBuffer image, CompressionLevel level = CompressionLevel.Fastest)
    {
        bool opaque = image.IsOpaque;
        int channels = opaque ? 3 : 4;
        using var output = new MemoryStream();
        output.Write(Signature);

        var header = new byte[13];
        BinaryPrimitives.WriteInt32BigEndian(header.AsSpan(0), image.Width);
        BinaryPrimitives.WriteInt32BigEndian(header.AsSpan(4), image.Height);
        header[8] = 8;                          // bit depth
        header[9] = (byte)(opaque ? 2 : 6);     // color type: RGB or RGBA
        WriteChunk(output, "IHDR", header);

        using var compressed = new MemoryStream();
        using (var zlib = new ZLibStream(compressed, level, leaveOpen: true))
        {
            int rowLength = image.Width * channels;
            var previous = new byte[rowLength];
            var current = new byte[rowLength];
            var candidates = new byte[3][];
            for (int f = 0; f < 3; f++) candidates[f] = new byte[rowLength + 1];
            var pixels = image.Pixels;

            for (int y = 0; y < image.Height; y++)
            {
                int src = y * image.Width * 4;
                if (opaque)
                {
                    for (int x = 0, d = 0; x < image.Width; x++, src += 4, d += 3)
                    {
                        current[d] = pixels[src + 2];
                        current[d + 1] = pixels[src + 1];
                        current[d + 2] = pixels[src];
                    }
                }
                else
                {
                    for (int x = 0, d = 0; x < image.Width; x++, src += 4, d += 4)
                    {
                        byte a = pixels[src + 3];
                        current[d] = PixelBuffer.Unpremultiply(pixels[src + 2], a);
                        current[d + 1] = PixelBuffer.Unpremultiply(pixels[src + 1], a);
                        current[d + 2] = PixelBuffer.Unpremultiply(pixels[src], a);
                        current[d + 3] = a;
                    }
                }

                // Pick None, Sub or Up per row by the smallest sum of absolute values (libpng's heuristic).
                long best = long.MaxValue;
                int bestFilter = 0;
                for (int filter = 0; filter < 3; filter++)
                {
                    var row = candidates[filter];
                    row[0] = (byte)filter;
                    long sum = 0;
                    for (int i = 0; i < rowLength; i++)
                    {
                        byte value = filter switch
                        {
                            1 => (byte)(current[i] - (i >= channels ? current[i - channels] : 0)),
                            2 => (byte)(current[i] - previous[i]),
                            _ => current[i],
                        };
                        row[i + 1] = value;
                        sum += value < 128 ? value : 256 - value;
                    }
                    if (sum < best) { best = sum; bestFilter = filter; }
                }
                zlib.Write(candidates[bestFilter], 0, rowLength + 1);
                (previous, current) = (current, previous);
            }
        }
        WriteChunk(output, "IDAT", compressed.GetBuffer().AsSpan(0, (int)compressed.Length));
        WriteChunk(output, "IEND", ReadOnlySpan<byte>.Empty);
        return output.ToArray();
    }

    /// <summary>Reads the width and height from a PNG header without decoding it.</summary>
    public static bool TryReadSize(ReadOnlySpan<byte> png, out int width, out int height)
    {
        width = height = 0;
        if (png.Length < 24 || !png[..8].SequenceEqual(Signature)) return false;
        width = BinaryPrimitives.ReadInt32BigEndian(png[16..]);
        height = BinaryPrimitives.ReadInt32BigEndian(png[20..]);
        return width > 0 && height > 0;
    }

    /// <summary>Decodes 8-bit grayscale, RGB, palette, gray+alpha and RGBA PNGs without interlacing.</summary>
    public static PixelBuffer Decode(byte[] png)
    {
        if (png.Length < 8 || !png.AsSpan(0, 8).SequenceEqual(Signature)) throw new InvalidDataException("Not a PNG file.");
        int offset = 8, width = 0, height = 0, colorType = -1;
        byte[]? palette = null, transparency = null;
        using var idat = new MemoryStream();
        while (offset + 8 <= png.Length)
        {
            int length = BinaryPrimitives.ReadInt32BigEndian(png.AsSpan(offset));
            string type = Encoding.ASCII.GetString(png, offset + 4, 4);
            if (length < 0 || offset + 12 + length > png.Length) throw new InvalidDataException("Truncated PNG chunk.");
            var data = png.AsSpan(offset + 8, length);
            switch (type)
            {
                case "IHDR":
                    width = BinaryPrimitives.ReadInt32BigEndian(data);
                    height = BinaryPrimitives.ReadInt32BigEndian(data[4..]);
                    int bitDepth = data[8];
                    colorType = data[9];
                    int interlace = data[12];
                    if (bitDepth != 8 || interlace != 0) throw new NotSupportedException("Only 8-bit, non-interlaced PNGs are supported.");
                    break;
                case "PLTE": palette = data.ToArray(); break;
                case "tRNS": transparency = data.ToArray(); break;
                case "IDAT": idat.Write(data); break;
            }
            offset += 12 + length;
            if (type == "IEND") break;
        }
        int channels = colorType switch { 0 => 1, 2 => 3, 3 => 1, 4 => 2, 6 => 4, _ => throw new NotSupportedException($"PNG color type {colorType} is not supported.") };
        if (width <= 0 || height <= 0) throw new InvalidDataException("PNG has no size.");
        if (colorType == 3 && palette is null) throw new InvalidDataException("Palette PNG without PLTE.");

        int rowLength = width * channels;
        var raw = new byte[(rowLength + 1) * height];
        idat.Position = 0;
        using (var zlib = new ZLibStream(idat, CompressionMode.Decompress))
        {
            int read = 0;
            while (read < raw.Length)
            {
                int n = zlib.Read(raw, read, raw.Length - read);
                if (n == 0) throw new InvalidDataException("PNG image data is truncated.");
                read += n;
            }
        }

        var rgba = new byte[width * height * 4];
        var previous = new byte[rowLength];
        var current = new byte[rowLength];
        for (int y = 0; y < height; y++)
        {
            int rowStart = y * (rowLength + 1);
            int filter = raw[rowStart];
            for (int i = 0; i < rowLength; i++)
            {
                int x = raw[rowStart + 1 + i];
                int a = i >= channels ? current[i - channels] : 0;
                int b = previous[i];
                int c = i >= channels ? previous[i - channels] : 0;
                current[i] = filter switch
                {
                    0 => (byte)x,
                    1 => (byte)(x + a),
                    2 => (byte)(x + b),
                    3 => (byte)(x + ((a + b) >> 1)),
                    4 => (byte)(x + Paeth(a, b, c)),
                    _ => throw new InvalidDataException($"Unknown PNG filter {filter}."),
                };
            }
            for (int px = 0; px < width; px++)
            {
                int d = (y * width + px) * 4;
                int s = px * channels;
                switch (colorType)
                {
                    case 0: rgba[d] = rgba[d + 1] = rgba[d + 2] = current[s]; rgba[d + 3] = 255; break;
                    case 2: rgba[d] = current[s]; rgba[d + 1] = current[s + 1]; rgba[d + 2] = current[s + 2]; rgba[d + 3] = 255; break;
                    case 3:
                        int index = current[s];
                        if (index * 3 + 2 >= palette!.Length) throw new InvalidDataException("PNG palette index out of range.");
                        rgba[d] = palette[index * 3]; rgba[d + 1] = palette[index * 3 + 1]; rgba[d + 2] = palette[index * 3 + 2];
                        rgba[d + 3] = transparency is not null && index < transparency.Length ? transparency[index] : (byte)255;
                        break;
                    case 4: rgba[d] = rgba[d + 1] = rgba[d + 2] = current[s]; rgba[d + 3] = current[s + 1]; break;
                    default: rgba[d] = current[s]; rgba[d + 1] = current[s + 1]; rgba[d + 2] = current[s + 2]; rgba[d + 3] = current[s + 3]; break;
                }
            }
            (previous, current) = (current, previous);
        }
        return PixelBuffer.FromStraightRgba(width, height, rgba);
    }

    private static int Paeth(int a, int b, int c)
    {
        int p = a + b - c;
        int pa = Math.Abs(p - a), pb = Math.Abs(p - b), pc = Math.Abs(p - c);
        return pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
    }

    private static void WriteChunk(Stream output, string type, ReadOnlySpan<byte> data)
    {
        Span<byte> length = stackalloc byte[4];
        BinaryPrimitives.WriteInt32BigEndian(length, data.Length);
        output.Write(length);
        Span<byte> typeBytes = stackalloc byte[4];
        Encoding.ASCII.GetBytes(type, typeBytes);
        output.Write(typeBytes);
        output.Write(data);
        uint crc = Crc32.Update(Crc32.Update(0xFFFFFFFFu, typeBytes), data) ^ 0xFFFFFFFFu;
        Span<byte> crcBytes = stackalloc byte[4];
        BinaryPrimitives.WriteUInt32BigEndian(crcBytes, crc);
        output.Write(crcBytes);
    }
}

/// <summary>The CRC-32 used by PNG and zip (polynomial 0xEDB88320).</summary>
public static class Crc32
{
    private static readonly uint[] Table = BuildTable();

    private static uint[] BuildTable()
    {
        var table = new uint[256];
        for (uint n = 0; n < 256; n++)
        {
            uint c = n;
            for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            table[n] = c;
        }
        return table;
    }

    /// <summary>Continues a running CRC (start with 0xFFFFFFFF, finish by xor-ing with 0xFFFFFFFF).</summary>
    public static uint Update(uint crc, ReadOnlySpan<byte> data)
    {
        foreach (byte b in data) crc = Table[(crc ^ b) & 0xFF] ^ (crc >> 8);
        return crc;
    }

    public static uint Compute(ReadOnlySpan<byte> data) => Update(0xFFFFFFFFu, data) ^ 0xFFFFFFFFu;
}
