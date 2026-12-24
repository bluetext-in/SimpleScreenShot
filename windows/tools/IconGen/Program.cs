using System.IO.Compression;
using SimpleScreenShot.Core;

// Writes the Windows icon set (AppIcon.ico and the MSIX tile images) into the app's Assets folder.
// The drawing is IconRenderer, which follows Tools/MakeIcon.swift. Run from the repository root:
//   dotnet run --project windows/tools/IconGen
var repoWindows = FindWindowsFolder();
var assets = Path.Combine(repoWindows, "src", "SimpleScreenShot.App", "Assets");
Directory.CreateDirectory(assets);

byte[] Png(PixelBuffer image) => SimpleScreenShot.Core.Png.Encode(image, CompressionLevel.SmallestSize);

void Write(string name, PixelBuffer image)
{
    File.WriteAllBytes(Path.Combine(assets, name), Png(image));
    Console.WriteLine($"  {name} ({image.Width} x {image.Height})");
}

// .ico for the executable, window and installer.
var icoSizes = new[] { 16, 20, 24, 32, 40, 48, 64, 256 };
var ico = IcoWriter.Write(icoSizes.Select(size => (size, Png(IconRenderer.Render(size)))).ToList());
File.WriteAllBytes(Path.Combine(assets, "AppIcon.ico"), ico);
Console.WriteLine($"  AppIcon.ico ({string.Join(", ", icoSizes)})");

// App list / taskbar icon: plated scales plus target sizes (also unplated, for the taskbar).
foreach (var (scale, size) in new[] { (100, 44), (125, 55), (150, 66), (200, 88), (400, 176) })
    Write($"Square44x44Logo.scale-{scale}.png", IconRenderer.Render(size));
foreach (var size in new[] { 16, 24, 32, 48, 256 })
{
    Write($"Square44x44Logo.targetsize-{size}.png", IconRenderer.Render(size));
    Write($"Square44x44Logo.targetsize-{size}_altform-unplated.png", IconRenderer.Render(size));
}

// Start menu tiles, store logo and splash screen: the icon centered on a transparent canvas.
foreach (var (scale, factor) in new[] { (100, 1), (200, 2) })
{
    Write($"Square150x150Logo.scale-{scale}.png", IconRenderer.RenderOnCanvas(150 * factor, 150 * factor, 100 * factor));
    Write($"Wide310x150Logo.scale-{scale}.png", IconRenderer.RenderOnCanvas(310 * factor, 150 * factor, 100 * factor));
    Write($"StoreLogo.scale-{scale}.png", IconRenderer.Render(50 * factor));
    Write($"SplashScreen.scale-{scale}.png", IconRenderer.RenderOnCanvas(620 * factor, 300 * factor, 160 * factor));
}
Console.WriteLine($"Wrote icons to {assets}");

static string FindWindowsFolder()
{
    var dir = new DirectoryInfo(AppContext.BaseDirectory);
    while (dir is not null)
    {
        var candidate = Path.Combine(dir.FullName, "windows", "src", "SimpleScreenShot.Core");
        if (Directory.Exists(candidate)) return Path.Combine(dir.FullName, "windows");
        if (dir.Name == "windows" && Directory.Exists(Path.Combine(dir.FullName, "src", "SimpleScreenShot.Core"))) return dir.FullName;
        dir = dir.Parent;
    }
    var cwd = Directory.GetCurrentDirectory();
    return Directory.Exists(Path.Combine(cwd, "windows")) ? Path.Combine(cwd, "windows") : cwd;
}
