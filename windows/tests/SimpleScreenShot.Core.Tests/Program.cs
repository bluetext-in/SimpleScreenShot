using System.Text;
using SimpleScreenShot.Core;

// Checks for the platform-independent core: dotnet run --project windows/tests/SimpleScreenShot.Core.Tests -c Release
var tests = new List<(string Name, Action Run)>();
void Test(string name, Action run) => tests.Add((name, run));

// ---------- Geometry ----------
Test("RectD.FromPoints normalizes and ToEnclosingRectI rounds outward", () =>
{
    var r = RectD.FromPoints(new PointD(10.6, 20.2), new PointD(2.4, 5.9));
    Check.Equal(new RectD(2.4, 5.9, 8.2, 14.3).ToString(), r.ToString());
    Check.Equal(new RectI(2, 5, 9, 16), r.ToEnclosingRectI());
    Check.Equal(new RectI(2, 6, 9, 14), r.ToRoundedRectI());
    Check.True(new RectD(0, 0, 10, 10).Intersect(new RectD(20, 20, 5, 5)).IsEmpty);
    Check.Equal(new RectI(0, 0, 25, 25), new RectI(0, 0, 10, 10).Union(new RectI(20, 20, 5, 5)));
});

// ---------- PixelBuffer ----------
Test("Crop, CopyFrom and KeepOnly", () =>
{
    var image = Pattern(8, 6);
    var crop = image.Crop(new RectI(2, 1, 3, 2));
    Check.Equal(image.GetColor(2, 1), crop.GetColor(0, 0));
    Check.Equal(image.GetColor(4, 2), crop.GetColor(2, 1));
    var canvas = new PixelBuffer(10, 10);
    canvas.CopyFrom(crop, 8, 9); // clipped at the edge
    Check.Equal(crop.GetColor(0, 0), canvas.GetColor(8, 9));
    var all = Pattern(6, 4);
    all.KeepOnly([new RectI(0, 0, 3, 4)]);
    Check.Equal((byte)255, all.GetColor(2, 3).A);
    Check.Equal(ArgbColor.Transparent, all.GetColor(3, 0));
    Check.False(all.IsOpaque);
});

Test("FlattenOnto composites transparent areas onto white", () =>
{
    var image = new PixelBuffer(2, 1);
    image.SetColor(0, 0, new ArgbColor(0, 0, 0, 0));
    image.SetColor(1, 0, new ArgbColor(128, 255, 0, 0));
    var flat = image.FlattenOnto(ArgbColor.White);
    Check.Equal(ArgbColor.White, flat.GetColor(0, 0));
    var half = flat.GetColor(1, 0);
    Check.Equal((byte)255, half.R);
    Check.InRange(half.G, 125, 129);
});

Test("Downscale keeps the aspect ratio and averages", () =>
{
    var image = new PixelBuffer(400, 100);
    image.Fill(ArgbColor.FromRgb(200, 100, 50));
    var small = image.Downscale(100);
    Check.Equal(100, small.Width);
    Check.Equal(25, small.Height);
    Check.Equal(ArgbColor.FromRgb(200, 100, 50), small.GetColor(50, 10));
    Check.True(ReferenceEquals(image, image.Downscale(400)));
});

Test("Interaction bounds override keeps drawing inside the region selection", () =>
{
    var doc = new AnnotationDocument(Pattern(500, 500));
    var ui = new AnnotationInteraction(doc) { BoundsOverride = new RectD(100, 100, 200, 200) };
    doc.Tool = AnnotationTool.Line;
    Check.False(ui.PointerPressed(new PointD(50, 50), 1, 1));
    ui.PointerPressed(new PointD(150, 150), 1, 1);
    ui.PointerMoved(new PointD(450, 150));
    ui.PointerReleased();
    Check.Equal(new PointD(300, 150), doc.Annotations.Single().Points[1]);
});

// ---------- PNG ----------
Test("PNG round trip (opaque and transparent)", () =>
{
    var opaque = Pattern(37, 23);
    var decoded = Png.Decode(Png.Encode(opaque));
    Check.SamePixels(opaque, decoded);

    var alpha = Pattern(16, 9);
    alpha.SetColor(3, 4, new ArgbColor(0, 0, 0, 0));
    alpha.SetColor(5, 5, new ArgbColor(200, 10, 20, 30));
    var png = Png.Encode(alpha);
    Check.True(Png.TryReadSize(png, out int w, out int h) && w == 16 && h == 9);
    Check.Equal((byte)6, png[25]); // color type RGBA
    var back = Png.Decode(png);
    Check.Equal(ArgbColor.Transparent, back.GetColor(3, 4));
    var px = back.GetColor(5, 5);
    Check.Equal((byte)200, px.A);
    Check.InRange(px.R, 9, 11);
    Check.InRange(px.B, 29, 31);
});

Test("CRC-32 matches the PNG IEND chunk", () =>
{
    Check.Equal(0xAE426082u, Crc32.Compute("IEND"u8));
});

// ---------- DIB ----------
Test("CF_DIB round trip and BGRX decoding", () =>
{
    var image = Pattern(13, 7);
    var dib = Dib.Encode(image);
    Check.Equal(40 + ((13 * 3 + 3) & ~3) * 7, dib.Length);
    Check.SamePixels(image, Dib.Decode(dib)!);

    // 32-bit top-down BI_RGB with all-zero alpha bytes is treated as opaque.
    var raw = new byte[40 + 2 * 1 * 4];
    BitConverter.GetBytes(40).CopyTo(raw, 0);
    BitConverter.GetBytes(2).CopyTo(raw, 4);
    BitConverter.GetBytes(-1).CopyTo(raw, 8);
    BitConverter.GetBytes((short)1).CopyTo(raw, 12);
    BitConverter.GetBytes((short)32).CopyTo(raw, 14);
    raw[40] = 10; raw[41] = 20; raw[42] = 30; raw[43] = 0;
    raw[44] = 1; raw[45] = 2; raw[46] = 3; raw[47] = 0;
    var decoded = Dib.Decode(raw)!;
    Check.Equal(new ArgbColor(255, 30, 20, 10), decoded.GetColor(0, 0));
    Check.Equal(new ArgbColor(255, 3, 2, 1), decoded.GetColor(1, 0));
    Check.Equal<PixelBuffer?>(null, Dib.Decode(new byte[10]));
});

Test("CF_DIB keeps transparency out by flattening onto white", () =>
{
    var image = new PixelBuffer(1, 1);
    image.SetColor(0, 0, ArgbColor.Transparent);
    Check.Equal(ArgbColor.White, Dib.Decode(Dib.Encode(image))!.GetColor(0, 0));
});

// ---------- Effects ----------
Test("Blur leaves a flat area alone and softens an edge", () =>
{
    var flat = new PixelBuffer(40, 40);
    flat.Fill(ArgbColor.FromRgb(90, 120, 150));
    var blurredFlat = ImageEffects.Blur(flat, new RectI(5, 5, 20, 20), 6);
    Check.Equal(20, blurredFlat.Width);
    Check.Equal(ArgbColor.FromRgb(90, 120, 150), blurredFlat.GetColor(10, 10));

    var edge = new PixelBuffer(60, 20);
    for (int y = 0; y < 20; y++)
        for (int x = 0; x < 60; x++)
            edge.SetColor(x, y, x < 30 ? ArgbColor.Black : ArgbColor.White);
    var blurred = ImageEffects.Blur(edge, new RectI(20, 0, 20, 20), 4);
    var left = blurred.GetColor(9, 10).R;   // x = 29, just left of the edge
    var right = blurred.GetColor(10, 10).R; // x = 30
    Check.InRange(left, 60, 200);
    Check.InRange(right, 60, 200);
    Check.Equal((byte)255, blurred.GetColor(10, 10).A);
});

Test("Pixelate fills blocks on an image-anchored grid with their average", () =>
{
    var image = new PixelBuffer(36, 36);
    for (int y = 0; y < 36; y++)
        for (int x = 0; x < 36; x++)
            image.SetColor(x, y, (x + y) % 2 == 0 ? ArgbColor.Black : ArgbColor.White);
    var region = new RectI(10, 10, 20, 20);
    var result = ImageEffects.Pixelate(image, region, 18);
    // Image pixel (17,17) and (12,12) are in the same 18x18 block: same color, about mid gray.
    var a = result.GetColor(17 - 10, 17 - 10);
    var b = result.GetColor(12 - 10, 12 - 10);
    Check.Equal(a, b);
    Check.InRange(a.R, 120, 135);
    // (18,18) starts the next block.
    var moved = ImageEffects.Pixelate(image, new RectI(11, 11, 20, 20), 18);
    Check.Equal(result.GetColor(17 - 10, 17 - 10), moved.GetColor(17 - 11, 17 - 11));
});

// ---------- Icon ----------
Test("App icon: white dot in the middle, transparent corners, blue body", () =>
{
    var icon = IconRenderer.Render(64);
    var center = icon.GetColor(32, 32);
    Check.True(center.R > 230 && center.G > 230 && center.B > 230, $"center {center}");
    Check.Equal((byte)0, icon.GetColor(0, 0).A);
    var body = icon.GetColor(32, 50);
    Check.True(body.B > 200 && body.R < 120 && body.A == 255, $"body {body}");
    var small = IconRenderer.Render(16);
    Check.Equal((byte)255, small.GetColor(8, 12).A);
    var ico = IcoWriter.Write([(16, Png.Encode(small)), (256, Png.Encode(IconRenderer.Render(256)))]);
    Check.Equal((ushort)1, BitConverter.ToUInt16(ico, 2));
    Check.Equal((ushort)2, BitConverter.ToUInt16(ico, 4));
    Check.Equal((byte)0, ico[6 + 16]); // 256 is stored as 0
    int offset = BitConverter.ToInt32(ico, 6 + 12);
    Check.Equal((byte)137, ico[offset]); // PNG signature
});

// ---------- Annotation document ----------
Test("Commit, undo, redo and crop", () =>
{
    var doc = new AnnotationDocument(Pattern(100, 80));
    var a = new Annotation { Tool = AnnotationTool.Line, Points = [new(1, 1), new(20, 20)] };
    doc.Commit([a]);
    Check.True(doc.CanUndo);
    Check.True(doc.HasUnexportedChanges);
    Check.True(doc.Crop(new RectD(10.5, 10.5, 30, 20)));
    Check.Equal(new RectI(10, 10, 31, 21), doc.CropRect);
    doc.Undo();
    Check.Equal(new RectI(0, 0, 100, 80), doc.CropRect);
    doc.Undo();
    Check.Equal(0, doc.Annotations.Count);
    doc.Redo();
    Check.Equal(1, doc.Annotations.Count);
    Check.False(doc.Crop(new RectD(0, 0, 1, 50)));
    var revision = doc.Revision;
    doc.MarkExported(revision);
    Check.False(doc.HasUnexportedChanges);
});

Test("Effect patches are cached until the annotation changes", () =>
{
    var doc = new AnnotationDocument(Pattern(80, 60));
    var blur = new Annotation { Tool = AnnotationTool.Blur, Points = [new(10, 10), new(40.2, 30.7)] };
    doc.Commit([blur]);
    var first = doc.EffectPatch(blur, out var rect);
    Check.Equal(new RectI(10, 10, 31, 21), rect);
    Check.True(ReferenceEquals(first, doc.EffectPatch(blur, out _)));
    var moved = blur.Moved(5, 0);
    doc.Commit([moved]);
    Check.False(ReferenceEquals(first, doc.EffectPatch(moved, out _)));
});

// ---------- Interaction ----------
Test("Dragging with the arrow tool adds one undoable arrow", () =>
{
    var doc = new AnnotationDocument(Pattern(200, 100));
    var ui = new AnnotationInteraction(doc);
    doc.Tool = AnnotationTool.Arrow;
    Check.True(ui.PointerPressed(new PointD(10, 10), 1, 1));
    ui.PointerMoved(new PointD(50, 40));
    ui.PointerMoved(new PointD(300, 60)); // clamped to the image
    ui.PointerReleased();
    Check.Equal(1, doc.Annotations.Count);
    var arrow = doc.Annotations[0];
    Check.Equal(2, arrow.Points.Count);
    Check.Equal(new PointD(200, 60), arrow.Points[1]);
    Check.Equal(ArgbColor.Red, arrow.Color);
    doc.Undo();
    Check.Equal(0, doc.Annotations.Count);
});

Test("A click without a drag adds nothing; pressing outside the image does nothing", () =>
{
    var doc = new AnnotationDocument(Pattern(50, 50));
    var ui = new AnnotationInteraction(doc);
    doc.Tool = AnnotationTool.Rectangle;
    ui.PointerPressed(new PointD(10, 10), 1, 1);
    ui.PointerReleased();
    Check.Equal(0, doc.Annotations.Count);
    Check.False(doc.CanUndo);
    Check.False(ui.PointerPressed(new PointD(-5, 10), 1, 1));
});

Test("Pen strokes collect points and annotation scale grows strokes", () =>
{
    var doc = new AnnotationDocument(Pattern(400, 400));
    var ui = new AnnotationInteraction(doc);
    doc.Tool = AnnotationTool.Pen;
    ui.PointerPressed(new PointD(10, 10), 2, 3);
    ui.PointerMoved(new PointD(10.2, 10)); // too close to count
    ui.PointerMoved(new PointD(30, 30));
    ui.PointerMoved(new PointD(60, 30));
    ui.PointerReleased();
    var pen = doc.Annotations.Single();
    Check.Equal(4, pen.Points.Count);
    Check.Equal(12.0, pen.Thickness);
    Check.Equal(84.0, pen.FontSize);
    Check.Equal(3.0, pen.EffectScale);
});

Test("Select moves and resizes; eraser deletes", () =>
{
    var doc = new AnnotationDocument(Pattern(300, 300));
    var ui = new AnnotationInteraction(doc);
    var box = new Annotation { Tool = AnnotationTool.Rectangle, Points = [new(100, 100), new(150, 140)] };
    doc.Commit([box]);
    doc.Tool = AnnotationTool.Select;
    ui.PointerPressed(new PointD(120, 100), 1, 1);
    Check.Equal<Guid?>(box.Id, doc.SelectedId);
    ui.PointerMoved(new PointD(130, 110));
    ui.PointerReleased();
    Check.Equal(new PointD(110, 110), doc.Annotations[0].Points[0]);
    // Grab the bottom-right handle (160, 150) and drag it 50 px right.
    ui.PointerPressed(new PointD(161, 151), 1, 1);
    ui.PointerMoved(new PointD(211, 151));
    ui.PointerReleased();
    var bounds = doc.BoundsOf(doc.Annotations[0]);
    Check.Near(110, bounds.Left);
    Check.Near(210, bounds.Right);
    Check.Near(150, bounds.Bottom);
    doc.Tool = AnnotationTool.Eraser;
    ui.PointerPressed(new PointD(150, 130), 1, 1);
    ui.PointerReleased();
    Check.Equal(0, doc.Annotations.Count);
});

Test("Crop by dragging; too small is refused", () =>
{
    var doc = new AnnotationDocument(Pattern(100, 100));
    var ui = new AnnotationInteraction(doc);
    int refused = 0;
    ui.Rejected += () => refused++;
    doc.Tool = AnnotationTool.Crop;
    ui.PointerPressed(new PointD(-20, 10), 1, 1); // may start beside the image
    ui.PointerMoved(new PointD(40, 60));
    Check.True(ui.CropSelection is not null);
    ui.PointerReleased();
    Check.Equal(new RectI(0, 10, 40, 50), doc.CropRect);
    ui.PointerPressed(new PointD(5, 20), 1, 1);
    ui.PointerMoved(new PointD(6, 20));
    ui.PointerReleased();
    Check.Equal(1, refused);
});

Test("Tiny blur areas are refused", () =>
{
    var doc = new AnnotationDocument(Pattern(100, 100));
    var ui = new AnnotationInteraction(doc);
    bool refused = false;
    ui.Rejected += () => refused = true;
    doc.Tool = AnnotationTool.Blur;
    ui.PointerPressed(new PointD(10, 10), 1, 1);
    ui.PointerMoved(new PointD(11, 40));
    ui.PointerReleased();
    Check.True(refused);
    Check.Equal(0, doc.Annotations.Count);
});

Test("Text tool asks for text, double-click edits it", () =>
{
    var doc = new AnnotationDocument(Pattern(300, 200));
    var ui = new AnnotationInteraction(doc);
    PointD? asked = null;
    Annotation? editing = null;
    ui.TextRequested += (p, a) => { asked = p; editing = a; };
    doc.Tool = AnnotationTool.Text;
    ui.PointerPressed(new PointD(40, 50), 1, 1);
    Check.Equal<PointD?>(new PointD(40, 50), asked);
    ui.CommitText(asked!.Value, "Hello", null);
    var text = doc.Annotations.Single();
    Check.Equal("Hello", text.Text);
    Check.Equal(28.0, text.FontSize);
    doc.Tool = AnnotationTool.Select;
    Check.True(ui.DoubleClicked(new PointD(45, 55)));
    Check.Equal(text.Id, editing!.Id);
    ui.CommitText(asked.Value, "Hello there", editing);
    Check.Equal("Hello there", doc.Annotations.Single().Text);
    ui.CommitText(new PointD(1, 1), "   ", null);
    Check.Equal(1, doc.Annotations.Count);
});

// ---------- Renderer ----------
Test("Renderer draws arrows, highlighter and effects like the Mac app", () =>
{
    var doc = new AnnotationDocument(Pattern(200, 200));
    var arrow = new Annotation { Tool = AnnotationTool.Arrow, Points = [new(0, 100), new(100, 100)], Thickness = 5 };
    var marker = new Annotation { Tool = AnnotationTool.Highlighter, Points = [new(0, 0), new(50, 0)], Thickness = 4, Color = ArgbColor.Yellow };
    var blur = new Annotation { Tool = AnnotationTool.Pixelate, Points = [new(10, 10), new(60, 60)] };
    doc.Commit([arrow, marker, blur]);
    var painter = new RecordingPainter();
    AnnotationRenderer.Render(doc, painter);
    Check.Equal(4, painter.Calls.Count);
    Check.True(painter.Calls[1].StartsWith("polyline 3"), painter.Calls[1]);
    var (left, tip, right) = AnnotationRenderer.ArrowHead(new(0, 100), new(100, 100), 5);
    Check.Near(100 - 20 * Math.Cos(Math.PI / 6), left.X);
    Check.Near(100 + 10, left.Y);  // 20 * sin(30°), y grows downward
    Check.Near(100 - 10, right.Y);
    Check.Equal(new PointD(100, 100), tip);
    Check.Equal("polyline 2 #FFCC00 a77 w16", painter.Calls[2]);
    Check.True(painter.Calls[3].StartsWith("patch"), painter.Calls[3]);
    doc.DraggedEffectId = blur.Id;
    painter.Calls.Clear();
    AnnotationRenderer.Render(doc, painter);
    Check.True(painter.Calls[^1].StartsWith("outline"), painter.Calls[^1]);
    Check.Equal(1.0, AnnotationRenderer.AnnotationScale(1.5));
    Check.Equal(4.0, AnnotationRenderer.AnnotationScale(0.25));
});

// ---------- Region selection ----------
Test("Region selection: new, move within the desktop, resize by handles", () =>
{
    var sel = new RegionSelection(new SizeI(3000, 1080), [new RectI(0, 0, 1920, 1080), new RectI(1920, 0, 1080, 1080)]);
    sel.Begin(new PointD(100, 100), 1);
    sel.Drag(new PointD(400, 300));
    sel.End();
    Check.Equal(new RectD(100, 100, 300, 200), sel.Rect);
    sel.Begin(new PointD(200, 200), 1); // inside: move
    sel.Drag(new PointD(-500, 200));
    sel.End();
    Check.Equal(new RectD(0, 100, 300, 200), sel.Rect);
    sel.Begin(new PointD(300, 300), 1); // bottom-right handle
    sel.Drag(new PointD(2500, 500));
    sel.End();
    Check.Equal(new RectD(0, 100, 2500, 400), sel.Rect);
    Check.Equal<RectI?>(null, sel.SingleMonitor); // spans both displays
    sel.Begin(new PointD(0, 300), 1); // left handle dragged past the right edge stops 1 px short
    sel.Drag(new PointD(2600, 300));
    sel.End();
    Check.Equal(2499.0, sel.Rect.Left);
    sel.Begin(new PointD(2900, 900), 1); // a click outside makes no selection
    sel.End();
    Check.False(sel.HasSelection);
});

Test("Escape during a drag restores the previous selection", () =>
{
    var sel = new RegionSelection(new SizeI(1920, 1080), [new RectI(0, 0, 1920, 1080)]);
    sel.Select(new RectD(10, 10, 100, 100));
    sel.Begin(new PointD(500, 500), 1); // a new selection elsewhere
    sel.Drag(new PointD(700, 700));
    Check.True(sel.IsDragging);
    sel.CancelDrag();
    Check.False(sel.IsDragging);
    Check.Equal(new RectD(10, 10, 100, 100), sel.Rect);
    sel.Begin(new PointD(50, 50), 1); // move
    sel.Drag(new PointD(80, 80));
    sel.CancelDrag();
    Check.Equal(new RectD(10, 10, 100, 100), sel.Rect);
});

Test("Region nudging stays on its display", () =>
{
    var sel = new RegionSelection(new SizeI(3840, 1080), [new RectI(0, 0, 1920, 1080), new RectI(1920, 0, 1920, 1080)]);
    sel.Select(new RectD(1900, 10, 15, 10));
    Check.True(sel.Nudge(10, 0, resize: false));
    Check.Equal(1905.0, sel.Rect.Left); // stopped at the display edge
    Check.False(sel.Nudge(10, 0, resize: false));
    Check.True(sel.Nudge(-5, 3, resize: true));
    Check.Equal(new RectD(1905, 10, 10, 13), sel.Rect);
});

Test("Toolbar and label stay on a display", () =>
{
    var sel = new RegionSelection(new SizeI(3000, 1080), [new RectI(0, 0, 1920, 1080), new RectI(1920, 0, 1080, 1080)]);
    sel.Select(new RectD(100, 100, 400, 300));
    var below = sel.ToolbarOrigin(new SizeD(600, 120), 8);
    Check.Equal(new PointD(8, 408), below);
    sel.Select(new RectD(2000, 900, 900, 170));
    var above = sel.ToolbarOrigin(new SizeD(600, 120), 8);
    Check.Equal(new PointD(2300, 772), above);
    sel.Select(new RectD(1950, 0, 1000, 1080));
    var inside = sel.ToolbarOrigin(new SizeD(600, 120), 8);
    Check.Equal(952.0, inside.Y);
    sel.Select(new RectD(100, 2, 300, 300));
    Check.Equal(10.0, sel.LabelOrigin(new SizeD(200, 24), 8).Y);
    sel.Select(new RectD(100, 200, 300, 300));
    Check.Equal(168.0, sel.LabelOrigin(new SizeD(200, 24), 8).Y);
});

Test("Desktop layout with a display left of the primary", () =>
{
    var layout = new DesktopLayout([
        new MonitorDescriptor(new RectI(0, 0, 1920, 1080), new RectI(0, 0, 1920, 1040), 1, true, "A"),
        new MonitorDescriptor(new RectI(-2560, -360, 2560, 1440), new RectI(-2560, -360, 2560, 1400), 1.5, false, "B"),
    ]);
    Check.Equal(new RectI(-2560, -360, 4480, 1440), layout.VirtualBounds);
    Check.Equal(new RectI(2560, 360, 1920, 1080), layout.MonitorRectsInImage[0]);
    Check.Equal("B", layout.MonitorAt(-10, 0).Name);
    Check.Equal("A", layout.MonitorAt(5000, 500).Name);
    Check.Equal("A", layout.Primary.Name);
});

// ---------- Hotkeys ----------
Test("Hotkeys parse, print and validate", () =>
{
    Check.True(Hotkey.TryParse("ctrl+shift+1", out var a));
    Check.Equal("Ctrl+Shift+1", a.ToString());
    Check.Equal(HotkeyModifiers.Control | HotkeyModifiers.Shift, a.Modifiers);
    Check.True(Hotkey.TryParse("Win+Alt+F12", out var b));
    Check.Equal("Alt+Win+F12", b.ToString());
    Check.True(Hotkey.TryParse("PrintScreen", out var c));
    Check.Equal<string?>(null, c.Problem());
    Check.True(Hotkey.TryParse("Shift+A", out var d));
    Check.True(d.Problem() is not null);
    Check.True(Hotkey.TryParse("Ctrl+C", out var e));
    Check.True(e.Problem() is not null);
    Check.True(Hotkey.TryParse("Ctrl+=", out var f));
    Check.Equal("Ctrl+=", f.ToString());
    Check.False(Hotkey.TryParse("Ctrl+Shift", out _));
    Check.False(Hotkey.TryParse("Ctrl+1+2", out _));
    Check.Equal(HotkeyAction.Window, HotkeyActions.FromId(HotkeyAction.Window.Id()));
});

// ---------- Settings ----------
Test("Settings round trip, damaged file and normalization", () =>
{
    var dir = TempDir();
    var store = new SettingsStore(Path.Combine(dir, "settings.json"));
    var settings = store.Load();
    Check.Equal("Ctrl+Shift+1", settings.Hotkeys[HotkeyAction.Region]);
    settings.ImageFormat = ImageFormat.Jpeg;
    settings.Hotkeys[HotkeyAction.Region] = "";
    settings.AnnotationThickness = 99;
    store.Save(settings);
    var loaded = store.Load();
    Check.Equal(ImageFormat.Jpeg, loaded.ImageFormat);
    Check.Equal("", loaded.Hotkeys[HotkeyAction.Region]);
    Check.Equal<Hotkey?>(null, loaded.HotkeyFor(HotkeyAction.Region));
    Check.Equal(20.0, loaded.AnnotationThickness);
    Check.True(File.ReadAllText(store.Path).Contains("\"Jpeg\""));
    File.WriteAllText(store.Path, "{ not json");
    var reset = store.Load();
    Check.True(store.LoadProblem is not null);
    Check.Equal(ImageFormat.Png, reset.ImageFormat);
    File.WriteAllText(store.Path, "{\"RegionReturn\": 7, \"ImageFormat\": 1, \"DefaultCaptureMode\": -2}");
    var numbers = store.Load();
    Check.Equal(RegionReturnBehavior.Copy, numbers.RegionReturn);
    Check.Equal(ImageFormat.Jpeg, numbers.ImageFormat);
    Check.Equal(CaptureMode.Region, numbers.DefaultCaptureMode);
    File.WriteAllText(store.Path, "{\"Hotkeys\": {\"Region\": \"Alt+R\"}}");
    var partial = store.Load();
    Check.Equal("Alt+R", partial.Hotkeys[HotkeyAction.Region]);
    Check.Equal("Ctrl+Shift+2", partial.Hotkeys[HotkeyAction.FullScreen]);
});

// ---------- Screenshot history ----------
Test("Screenshot history adds, prunes, deletes and reloads", () =>
{
    var dir = TempDir();
    var history = new ScreenshotHistory(dir);
    var png = Png.Encode(Pattern(4, 3));
    var t = new DateTimeOffset(2026, 12, 24, 10, 0, 0, TimeSpan.Zero);
    var first = history.Add(png, 4, 3, "Region", 2, t);
    history.Add(png, 4, 3, "Full Screen", 2, t.AddMinutes(1));
    history.Add(png, 4, 3, "All Displays", 2, t.AddMinutes(2));
    Check.Equal(2, history.Entries.Count);
    Check.False(File.Exists(history.PathFor(first)));
    Check.Equal("All Displays", history.Entries[0].Source);
    Check.Equal(1, history.Search("full").Count);
    Check.Equal(2, history.Search("4x3").Count);
    var reloaded = new ScreenshotHistory(dir);
    Check.Equal(2, reloaded.Entries.Count);
    File.Delete(reloaded.PathFor(reloaded.Entries[1]));
    Check.Equal(1, new ScreenshotHistory(dir).Entries.Count);
    reloaded.Delete([reloaded.Entries[0].Id]);
    Check.Equal(0, new ScreenshotHistory(dir).Entries.Count);
});

// ---------- Clipboard history ----------
Test("Clipboard history dedupes, limits, combines and searches", () =>
{
    var dir = TempDir();
    var history = new ClipboardHistory(dir, maxBytes: 1_000_000, maxEntries: 3);
    var t = new DateTimeOffset(2026, 12, 24, 10, 0, 0, TimeSpan.Zero);
    var hello = history.AddText("hello", t)!;
    history.AddText("world", t.AddSeconds(1));
    var again = history.AddText("hello", t.AddSeconds(2))!;
    Check.Equal(hello.Id, again.Id);
    Check.Equal(2, history.Entries.Count);
    Check.Equal("hello", history.Entries[0].Preview);
    history.AddFiles([@"C:\a\one.txt", @"C:\b\two.txt"], t.AddSeconds(3));
    history.AddImage(Png.Encode(Pattern(5, 5)), 5, 5, t.AddSeconds(4));
    Check.Equal(3, history.Entries.Count); // "world" dropped
    Check.Equal(ClipboardKind.Image, history.Entries[0].Kind);
    Check.Equal("Image 5 × 5", history.Entries[0].Title);
    var combined = history.CombinedText(history.Entries.Reverse());
    Check.Equal(string.Join(Environment.NewLine, "hello", @"C:\a\one.txt", @"C:\b\two.txt"), combined);
    Check.Equal(1, history.Query("two", ClipboardSort.Newest).Count);
    Check.Equal(ClipboardKind.Text, history.Query(null, ClipboardSort.Kind)[0].Kind);
    Check.Equal(ClipboardKind.Text, history.Query(null, ClipboardSort.Oldest)[0].Kind);
    Check.Equal<ClipboardEntry?>(null, history.AddText("   ", t));
    var reloaded = new ClipboardHistory(dir);
    Check.Equal(3, reloaded.Entries.Count);
    Check.Equal("hello", reloaded.LoadText(reloaded.Entries.Single(e => e.Kind == ClipboardKind.Text)));
    reloaded.Clear();
    Check.Equal(0, Directory.GetFiles(dir).Count(f => !f.EndsWith("index.json")));
});

// ---------- Updates ----------
Test("Versions compare numerically; releases need a Windows asset", () =>
{
    Check.True(VersionComparer.IsNewer("v1.10.0", "1.9.9"));
    Check.False(VersionComparer.IsNewer("1.2", "1.2.0"));
    Check.True(VersionComparer.IsNewer("2.0.0-beta", "1.9"));
    var mac = UpdateChecker.ParseRelease("""{"tag_name":"v1.3.0","html_url":"https://x/r","assets":[{"name":"SimpleScreenShot-1.3.0-macOS-arm64.dmg"}]}""")!;
    Check.Equal("1.3.0", mac.Version);
    Check.False(mac.HasWindowsAsset);
    var win = UpdateChecker.ParseRelease("""{"tag_name":"v1.3.0","assets":[{"name":"SimpleScreenShot-1.3.0-Windows-x64-Setup.exe"}]}""")!;
    Check.True(win.HasWindowsAsset);
    Check.Equal(UpdateChecker.LatestReleasePage, win.Url);
    Check.Equal<ReleaseInfo?>(null, UpdateChecker.ParseRelease("{oops"));
    var now = DateTimeOffset.UtcNow;
    Check.True(UpdateChecker.IsDue(null, false, now));
    Check.False(UpdateChecker.IsDue(now.AddHours(-2), false, now));
    Check.True(UpdateChecker.IsDue(now.AddHours(-2), true, now));
});

Test("Update check reads GitHub's answer through HttpClient", () =>
{
    var handler = new FakeHandler("""{"tag_name":"v9.0.0","html_url":"https://example/release","assets":[{"name":"SimpleScreenShot-9.0.0-Windows-x64.zip"}]}""");
    var checker = new UpdateChecker(new HttpClient(handler), "1.2.0");
    var result = checker.CheckAsync().GetAwaiter().GetResult();
    Check.True(result.Succeeded && result.UpdateAvailable);
    Check.Equal("https://example/release", result.Latest!.Url);
    Check.True(handler.UserAgent!.StartsWith("SimpleScreenShot-Windows/1.2.0"), handler.UserAgent);
});

// ---------- Ads and files ----------
Test("Ad rotation pauses; Store build drops the placeholder ad", () =>
{
    var rotation = new AdRotation(SponsoredAd.All(storeBuild: false));
    Check.Equal("bluetext", rotation.Current!.Id);
    rotation.IsPaused = true;
    Check.False(rotation.Tick());
    rotation.IsPaused = false;
    Check.True(rotation.Tick());
    Check.Equal("advertise", rotation.Current!.Id);
    Check.Equal(1, SponsoredAd.All(storeBuild: true).Count);
    Check.True(SponsoredAd.BlueText.ReportUrl.StartsWith("mailto:admin@bluetext.in?subject=Report%20ad%20%22bluetext%22"));
});

Test("File names match the Mac app and never overwrite", () =>
{
    var time = new DateTime(2026, 12, 24, 21, 8, 5);
    Check.Equal("Screenshot_2026-12-24_21-08-05", FileNaming.Stem(time, FilenameFormat.Timestamp));
    Check.Equal("Screenshot_20261224_210805", FileNaming.Stem(time, FilenameFormat.Compact));
    Check.Equal("Screenshot_2026-12-24", FileNaming.Stem(time, FilenameFormat.DateOnly));
    var dir = TempDir();
    var first = FileNaming.UniquePath(dir, "Screenshot_x", ".png");
    File.WriteAllText(first, "");
    Check.Equal(Path.Combine(dir, "Screenshot_x (2).png"), FileNaming.UniquePath(dir, "Screenshot_x", ".png"));
});

// ---------- Run ----------
int failed = 0;
foreach (var (name, run) in tests)
{
    try
    {
        run();
        Console.WriteLine($"  ok   {name}");
    }
    catch (Exception ex)
    {
        failed++;
        Console.WriteLine($"  FAIL {name}\n       {ex.Message}");
    }
}
Console.WriteLine(failed == 0 ? $"All {tests.Count} checks passed." : $"{failed} of {tests.Count} checks failed.");
return failed == 0 ? 0 : 1;

static PixelBuffer Pattern(int w, int h)
{
    var image = new PixelBuffer(w, h);
    for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++)
            image.SetColor(x, y, ArgbColor.FromRgb((byte)(x * 7 + y), (byte)(y * 11), (byte)(x * 3 + y * 5)));
    return image;
}

static string TempDir()
{
    var dir = Path.Combine(Path.GetTempPath(), "sss-tests-" + Guid.NewGuid().ToString("N")[..8]);
    Directory.CreateDirectory(dir);
    return dir;
}

static class Check
{
    public static void True(bool condition, string? message = null)
    {
        if (!condition) throw new Exception(message ?? "Expected true.");
    }

    public static void False(bool condition, string? message = null)
    {
        if (condition) throw new Exception(message ?? "Expected false.");
    }

    public static void Equal<T>(T expected, T actual)
    {
        if (!EqualityComparer<T>.Default.Equals(expected, actual)) throw new Exception($"Expected {expected}, got {actual}.");
    }

    public static void Near(double expected, double actual, double tolerance = 1e-6)
    {
        if (Math.Abs(expected - actual) > tolerance) throw new Exception($"Expected {expected}, got {actual}.");
    }

    public static void InRange(int value, int min, int max)
    {
        if (value < min || value > max) throw new Exception($"Expected {min}..{max}, got {value}.");
    }

    public static void SamePixels(PixelBuffer expected, PixelBuffer actual)
    {
        Equal(expected.Width, actual.Width);
        Equal(expected.Height, actual.Height);
        for (int i = 0; i < expected.Pixels.Length; i++)
            if (expected.Pixels[i] != actual.Pixels[i]) throw new Exception($"Pixel byte {i} differs: {expected.Pixels[i]} vs {actual.Pixels[i]}.");
    }
}

sealed class RecordingPainter : IScenePainter
{
    public List<string> Calls { get; } = [];
    public void DrawPolyline(IReadOnlyList<PointD> points, ArgbColor color, double width) => Calls.Add($"polyline {points.Count} {color.ToHex()} a{color.A} w{width:0.##}");
    public void DrawRectangle(RectD rect, ArgbColor color, double width) => Calls.Add($"rect {rect}");
    public void DrawEllipse(RectD rect, ArgbColor color, double width) => Calls.Add($"ellipse {rect}");
    public void DrawText(string text, PointD origin, ArgbColor color, double fontSize) => Calls.Add($"text {text}");
    public void DrawPatch(PixelBuffer patch, RectI destination) => Calls.Add($"patch {destination}");
    public void DrawEffectOutline(RectD rect) => Calls.Add($"outline {rect}");
}

sealed class FakeHandler(string body) : HttpMessageHandler
{
    public string? UserAgent { get; private set; }

    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        UserAgent = request.Headers.UserAgent.ToString();
        return Task.FromResult(new HttpResponseMessage(System.Net.HttpStatusCode.OK) { Content = new StringContent(body, Encoding.UTF8, "application/json") });
    }
}
