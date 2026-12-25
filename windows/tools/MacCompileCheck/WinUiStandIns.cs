// Compile-only stand-ins for the WinUI 3 / Win2D / WinRT APIs the app uses (see check.sh). They let the
// C# compiler check the app's own code on macOS; bodies never run. They are simplified and may differ from
// the real APIs in details, so the Windows build stays the real check. Keep new members like the real ones.
// Not part of any build: only check.sh compiles this file.
#pragma warning disable CS0067, CS8618, CS0114, CS0108
using System.Runtime.CompilerServices;

namespace Windows.Foundation
{
    public delegate void TypedEventHandler<TSender, TResult>(TSender sender, TResult args);
    public struct Point { public Point(double x, double y) { X = x; Y = y; } public double X; public double Y; }
    public struct Size { public Size(double w, double h) { Width = w; Height = h; } public double Width; public double Height; }
    public struct Rect
    {
        public Rect(double x, double y, double w, double h) { X = x; Y = y; Width = w; Height = h; }
        public double X; public double Y; public double Width; public double Height;
    }
    public interface IAsyncAction { }
    public interface IAsyncOperation<T> { }
}

namespace System
{
    public static class WindowsRuntimeSystemExtensions
    {
        public static TaskAwaiter GetAwaiter(this global::Windows.Foundation.IAsyncAction a) => throw null!;
        public static TaskAwaiter<T> GetAwaiter<T>(this global::Windows.Foundation.IAsyncOperation<T> a) => throw null!;
    }
}

namespace System.IO
{
    public static class WindowsRuntimeStreamExtensions
    {
        public static global::Windows.Storage.Streams.IRandomAccessStream AsRandomAccessStream(this Stream s) => throw null!;
    }
}

namespace System.Runtime.InteropServices.WindowsRuntime
{
    public static class WindowsRuntimeBufferExtensions
    {
        public static System.IO.Stream AsStream(this global::Windows.Storage.Streams.IBuffer b) => throw null!;
    }
}

namespace Windows.Storage.Streams
{
    public interface IRandomAccessStream : IDisposable { }
    public interface IBuffer { }
}

namespace Windows.Graphics
{
    public struct SizeInt32 { public SizeInt32(int w, int h) { Width = w; Height = h; } public int Width; public int Height; }
}

namespace Windows.Graphics.DirectX { public enum DirectXPixelFormat { B8G8R8A8UIntNormalized = 87 } }

namespace Windows.UI
{
    public struct Color { public byte A; public byte R; public byte G; public byte B; }
}
namespace Windows.UI.Text { public struct FontWeight { public ushort Weight; } }
namespace Windows.UI.Core { [Flags] public enum CoreVirtualKeyStates { None = 0, Down = 1, Locked = 2 } }

namespace Windows.System
{
    public enum VirtualKey
    {
        None = 0, Back = 8, Tab = 9, Enter = 13, Shift = 16, Control = 17, Menu = 18, Escape = 27, Space = 32,
        Left = 37, Up = 38, Right = 39, Down = 40, Snapshot = 44, Delete = 46, A = 65, C = 67, S = 83, Y = 89, Z = 90,
        LeftWindows = 91, RightWindows = 92,
    }
}

namespace Windows.Storage
{
    public sealed class StorageFile { public string Path => throw null!; public string FileType => throw null!; }
    public sealed class StorageFolder { public string Path => throw null!; }
}

namespace Windows.Storage.Pickers
{
    public enum PickerLocationId { PicturesLibrary = 6 }
    public sealed class FileSavePicker
    {
        public PickerLocationId SuggestedStartLocation { get; set; }
        public string SuggestedFileName { get; set; }
        public string DefaultFileExtension { get; set; }
        public IDictionary<string, IList<string>> FileTypeChoices => throw null!;
        public global::Windows.Foundation.IAsyncOperation<global::Windows.Storage.StorageFile?> PickSaveFileAsync() => throw null!;
    }
    public sealed class FolderPicker
    {
        public PickerLocationId SuggestedStartLocation { get; set; }
        public IList<string> FileTypeFilter => throw null!;
        public global::Windows.Foundation.IAsyncOperation<global::Windows.Storage.StorageFolder?> PickSingleFolderAsync() => throw null!;
    }
}

namespace Windows.ApplicationModel
{
    public enum StartupTaskState { Disabled, DisabledByUser, Enabled, DisabledByPolicy, EnabledByPolicy }
    public sealed class StartupTask
    {
        public static global::Windows.Foundation.IAsyncOperation<StartupTask> GetAsync(string taskId) => throw null!;
        public StartupTaskState State => throw null!;
        public global::Windows.Foundation.IAsyncOperation<StartupTaskState> RequestEnableAsync() => throw null!;
        public void Disable() { }
    }
}

namespace WinRT.Interop
{
    public static class WindowNative { public static IntPtr GetWindowHandle(object target) => throw null!; }
    public static class InitializeWithWindow { public static void Initialize(object target, IntPtr hwnd) { } }
}

namespace Microsoft.Windows.AppLifecycle
{
    public enum ExtendedActivationKind { Launch = 0, StartupTask = 1020 }
    public sealed class AppActivationArguments { public ExtendedActivationKind Kind => throw null!; }
    public sealed class AppInstance
    {
        public static AppInstance GetCurrent() => throw null!;
        public AppActivationArguments GetActivatedEventArgs() => throw null!;
    }
}

namespace Microsoft.UI
{
    public static class Colors
    {
        public static global::Windows.UI.Color White => throw null!;
        public static global::Windows.UI.Color Black => throw null!;
        public static global::Windows.UI.Color Transparent => throw null!;
    }
    public static class ColorHelper { public static global::Windows.UI.Color FromArgb(byte a, byte r, byte g, byte b) => throw null!; }
}

namespace Microsoft.UI.Text
{
    public static class FontWeights { public static global::Windows.UI.Text.FontWeight SemiBold => throw null!; }
}

namespace Microsoft.UI.Dispatching
{
    public delegate void DispatcherQueueHandler();
    public sealed class DispatcherQueue
    {
        public static DispatcherQueue GetForCurrentThread() => throw null!;
        public bool TryEnqueue(DispatcherQueueHandler callback) => throw null!;
        public DispatcherQueueTimer CreateTimer() => throw null!;
    }
    public sealed class DispatcherQueueTimer
    {
        public TimeSpan Interval { get; set; }
        public bool IsRepeating { get; set; }
        public event global::Windows.Foundation.TypedEventHandler<DispatcherQueueTimer, object>? Tick;
        public void Start() { }
        public void Stop() { }
    }
}

namespace Microsoft.UI.Input
{
    public enum InputSystemCursorShape { Arrow = 0, Cross = 1 }
    public class InputCursor { }
    public sealed class InputSystemCursor : InputCursor { public static InputSystemCursor Create(InputSystemCursorShape type) => throw null!; }
    public static class InputKeyboardSource
    {
        public static global::Windows.UI.Core.CoreVirtualKeyStates GetKeyStateForCurrentThread(global::Windows.System.VirtualKey key) => throw null!;
    }
    public sealed class PointerPointProperties { public bool IsLeftButtonPressed => throw null!; }
    public sealed class PointerPoint
    {
        public global::Windows.Foundation.Point Position => throw null!;
        public PointerPointProperties Properties => throw null!;
    }
}

namespace Microsoft.UI.Windowing
{
    public sealed class AppWindowClosingEventArgs { public bool Cancel { get; set; } }
    public class AppWindowPresenter { }
    public sealed class OverlappedPresenter : AppWindowPresenter
    {
        public void SetBorderAndTitleBar(bool hasBorder, bool hasTitleBar) { }
        public bool IsResizable { get; set; }
        public bool IsMaximizable { get; set; }
        public bool IsMinimizable { get; set; }
        public bool IsAlwaysOnTop { get; set; }
    }
    public sealed class AppWindow
    {
        public AppWindowPresenter Presenter => throw null!;
        public event global::Windows.Foundation.TypedEventHandler<AppWindow, AppWindowClosingEventArgs>? Closing;
        public bool IsVisible => throw null!;
        public bool IsShownInSwitchers { get; set; }
        public void Hide() { }
        public void Show() { }
        public void Show(bool activateWindow) { }
        public void Resize(global::Windows.Graphics.SizeInt32 size) { }
        public void SetIcon(string iconPath) { }
    }
}

namespace Microsoft.UI.Xaml
{
    using Microsoft.UI.Xaml.Media;
    using Microsoft.UI.Xaml.Input;
    using Microsoft.UI.Xaml.Controls.Primitives;

    public class DependencyObject { public Microsoft.UI.Dispatching.DispatcherQueue DispatcherQueue => throw null!; }
    public struct Thickness
    {
        public Thickness(double uniform) { Left = Top = Right = Bottom = uniform; }
        public Thickness(double l, double t, double r, double b) { Left = l; Top = t; Right = r; Bottom = b; }
        public double Left, Top, Right, Bottom;
    }
    public struct CornerRadius { public CornerRadius(double uniform) { TopLeft = uniform; } public double TopLeft; }
    public enum GridUnitType { Auto, Pixel, Star }
    public struct GridLength
    {
        public GridLength(double value, GridUnitType type) { Value = value; GridUnitType = type; }
        public double Value; public GridUnitType GridUnitType;
        public static GridLength Auto => throw null!;
    }
    public enum HorizontalAlignment { Left, Center, Right, Stretch }
    public enum VerticalAlignment { Top, Center, Bottom, Stretch }
    public enum Visibility { Visible, Collapsed }
    public enum TextWrapping { NoWrap = 1, Wrap = 2, WrapWholeWords = 3 }
    public enum TextTrimming { None, CharacterEllipsis, WordEllipsis, Clip }
    public enum FocusState { Unfocused, Pointer, Keyboard, Programmatic }
    public class RoutedEventArgs { public object OriginalSource => throw null!; }
    public delegate void RoutedEventHandler(object sender, RoutedEventArgs e);
    public sealed class Style { }
    public class ResourceDictionary { public object this[object key] { get => throw null!; set { } } }
    public sealed class XamlRootChangedEventArgs { }
    public sealed class XamlRoot
    {
        public double RasterizationScale => throw null!;
        public event global::Windows.Foundation.TypedEventHandler<XamlRoot, XamlRootChangedEventArgs>? Changed;
    }
    public sealed class LaunchActivatedEventArgs { public string Arguments => throw null!; }
    public sealed class UnhandledExceptionEventArgs { public Exception Exception => throw null!; public bool Handled { get; set; } }
    public delegate void UnhandledExceptionEventHandler(object sender, UnhandledExceptionEventArgs e);
    public sealed class WindowEventArgs { public bool Handled { get; set; } }

    public enum DispatcherShutdownMode { OnLastWindowClose, OnExplicitShutdown }
    public class Application
    {
        public static Application Current => throw null!;
        public DispatcherShutdownMode DispatcherShutdownMode { get; set; }
        public ResourceDictionary Resources { get; set; }
        public event UnhandledExceptionEventHandler? UnhandledException;
        public void Exit() { }
        protected virtual void OnLaunched(LaunchActivatedEventArgs args) { }
    }

    public class UIElement : DependencyObject
    {
        public Visibility Visibility { get; set; }
        public double Opacity { get; set; }
        public bool IsHitTestVisible { get; set; }
        public Transform RenderTransform { get; set; }
        public global::Windows.Foundation.Point RenderTransformOrigin { get; set; }
        public XamlRoot XamlRoot { get; set; }
        public global::Windows.Foundation.Size DesiredSize => throw null!;
        public bool AllowFocusOnInteraction { get; set; }
        public FlyoutBase ContextFlyout { get; set; }
        public IList<KeyboardAccelerator> KeyboardAccelerators => throw null!;
        protected Microsoft.UI.Input.InputCursor ProtectedCursor { get; set; }
        public void Measure(global::Windows.Foundation.Size availableSize) { }
        public bool Focus(FocusState value) => throw null!;
        public bool CapturePointer(Pointer value) => throw null!;
        public void ReleasePointerCapture(Pointer value) { }
        public void ReleasePointerCaptures() { }
        public event PointerEventHandler? PointerPressed;
        public event PointerEventHandler? PointerMoved;
        public event PointerEventHandler? PointerReleased;
        public event PointerEventHandler? PointerCaptureLost;
        public event PointerEventHandler? PointerEntered;
        public event PointerEventHandler? PointerExited;
        public event DoubleTappedEventHandler? DoubleTapped;
        public event KeyEventHandler? KeyDown;
        public event KeyEventHandler? KeyUp;
        public event KeyEventHandler? PreviewKeyDown;
        public event RoutedEventHandler? LostFocus;
    }

    public sealed class SizeChangedEventArgs : RoutedEventArgs { }
    public delegate void SizeChangedEventHandler(object sender, SizeChangedEventArgs e);

    public class FrameworkElement : UIElement
    {
        public double Width { get; set; }
        public double Height { get; set; }
        public double MinWidth { get; set; }
        public double MinHeight { get; set; }
        public double MaxWidth { get; set; }
        public double MaxHeight { get; set; }
        public Thickness Margin { get; set; }
        public HorizontalAlignment HorizontalAlignment { get; set; }
        public VerticalAlignment VerticalAlignment { get; set; }
        public object Tag { get; set; }
        public Style Style { get; set; }
        public double ActualWidth => throw null!;
        public double ActualHeight => throw null!;
        public bool IsLoaded => throw null!;
        public ResourceDictionary Resources { get; set; }
        public event RoutedEventHandler? Loaded;
        public event RoutedEventHandler? Unloaded;
        public event SizeChangedEventHandler? SizeChanged;
    }

    public class Window
    {
        public UIElement Content { get; set; }
        public string Title { get; set; }
        public bool ExtendsContentIntoTitleBar { get; set; }
        public SystemBackdrop SystemBackdrop { get; set; }
        public Microsoft.UI.Windowing.AppWindow AppWindow => throw null!;
        public Microsoft.UI.Dispatching.DispatcherQueue DispatcherQueue => throw null!;
        public void Activate() { }
        public void Close() { }
        public void SetTitleBar(UIElement titleBar) { }
        public event global::Windows.Foundation.TypedEventHandler<object, WindowEventArgs>? Closed;
    }
}

namespace Microsoft.UI.Xaml.Media
{
    public class Brush : DependencyObject { }
    public sealed class SolidColorBrush : Brush { public SolidColorBrush(global::Windows.UI.Color color) { } public SolidColorBrush() { } }
    public sealed class FontFamily { public FontFamily(string familyName) { } }
    public enum Stretch { None, Fill, Uniform, UniformToFill }
    public class Transform : DependencyObject { }
    public sealed class RotateTransform : Transform { public double Angle { get; set; } }
    public class SystemBackdrop : DependencyObject { }
    public class MicaBackdrop : SystemBackdrop { }
    public class ImageSource : DependencyObject { }
}

namespace Microsoft.UI.Xaml.Media.Imaging
{
    public class BitmapSource : Microsoft.UI.Xaml.Media.ImageSource { }
    public sealed class BitmapImage : BitmapSource
    {
        public BitmapImage() { }
        public BitmapImage(Uri uriSource) { }
        public Uri UriSource { get; set; }
        public int DecodePixelWidth { get; set; }
    }
    public sealed class WriteableBitmap : BitmapSource
    {
        public WriteableBitmap(int pixelWidth, int pixelHeight) { }
        public global::Windows.Storage.Streams.IBuffer PixelBuffer => throw null!;
        public void Invalidate() { }
    }
}

namespace Microsoft.UI.Xaml.Input
{
    public sealed class Pointer { }
    public sealed class PointerRoutedEventArgs : RoutedEventArgs
    {
        public Pointer Pointer => throw null!;
        public bool Handled { get; set; }
        public Microsoft.UI.Input.PointerPoint GetCurrentPoint(UIElement relativeTo) => throw null!;
    }
    public delegate void PointerEventHandler(object sender, PointerRoutedEventArgs e);
    public sealed class KeyRoutedEventArgs : RoutedEventArgs
    {
        public global::Windows.System.VirtualKey Key => throw null!;
        public bool Handled { get; set; }
    }
    public delegate void KeyEventHandler(object sender, KeyRoutedEventArgs e);
    public sealed class DoubleTappedRoutedEventArgs : RoutedEventArgs
    {
        public bool Handled { get; set; }
        public global::Windows.Foundation.Point GetPosition(UIElement relativeTo) => throw null!;
    }
    public delegate void DoubleTappedEventHandler(object sender, DoubleTappedRoutedEventArgs e);
    public sealed class KeyboardAcceleratorInvokedEventArgs { public bool Handled { get; set; } }
    public class KeyboardAccelerator : DependencyObject
    {
        public global::Windows.System.VirtualKey Key { get; set; }
        public event global::Windows.Foundation.TypedEventHandler<KeyboardAccelerator, KeyboardAcceleratorInvokedEventArgs>? Invoked;
    }
}

namespace Microsoft.UI.Xaml.Automation
{
    public static class AutomationProperties
    {
        public static void SetName(DependencyObject element, string value) { }
        public static void SetHelpText(DependencyObject element, string value) { }
    }
}

namespace Microsoft.UI.Xaml.Controls.Primitives
{
    public class FlyoutBase : DependencyObject
    {
        public bool IsOpen => throw null!;
        public void ShowAt(FrameworkElement placementTarget) { }
        public void Hide() { }
        public event EventHandler<object>? Opened;
        public event EventHandler<object>? Closed;
    }
    public class ButtonBase : Microsoft.UI.Xaml.Controls.ContentControl
    {
        public event RoutedEventHandler? Click;
    }
    public class ToggleButton : ButtonBase { public bool? IsChecked { get; set; } }
    public class RangeBase : Microsoft.UI.Xaml.Controls.Control
    {
        public double Minimum { get; set; }
        public double Maximum { get; set; }
        public double Value { get; set; }
        public double SmallChange { get; set; }
        public double LargeChange { get; set; }
        public event RangeBaseValueChangedEventHandler? ValueChanged;
    }
    public sealed class RangeBaseValueChangedEventArgs : RoutedEventArgs { public double NewValue => throw null!; public double OldValue => throw null!; }
    public delegate void RangeBaseValueChangedEventHandler(object sender, RangeBaseValueChangedEventArgs e);
}

namespace Microsoft.UI.Xaml.Controls
{
    using Microsoft.UI.Xaml.Media;
    using Microsoft.UI.Xaml.Controls.Primitives;

    public enum Orientation { Vertical, Horizontal }
    public enum ScrollBarVisibility { Disabled, Auto, Hidden, Visible }
    public enum ScrollMode { Disabled, Enabled, Auto }
    public enum ListViewSelectionMode { None, Single, Multiple, Extended }
    public enum InfoBarSeverity { Informational, Success, Warning, Error }
    public enum ContentDialogResult { None, Primary, Secondary }
    public enum ContentDialogButton { None, Primary, Secondary, Close }
    public enum NavigationViewPaneDisplayMode { Auto, Left, Top, LeftCompact, LeftMinimal }
    public enum NavigationViewBackButtonVisible { Collapsed, Visible, Auto }
    public enum NumberBoxSpinButtonPlacementMode { Hidden, Compact, Inline }

    public class Control : FrameworkElement
    {
        public Brush Background { get; set; }
        public Brush Foreground { get; set; }
        public Brush BorderBrush { get; set; }
        public Thickness BorderThickness { get; set; }
        public Thickness Padding { get; set; }
        public CornerRadius CornerRadius { get; set; }
        public HorizontalAlignment HorizontalContentAlignment { get; set; }
        public VerticalAlignment VerticalContentAlignment { get; set; }
        public double FontSize { get; set; }
        public FontFamily FontFamily { get; set; }
        public bool IsTabStop { get; set; }
        public bool IsEnabled { get; set; }
        public bool UseSystemFocusVisuals { get; set; }
    }
    public class ContentControl : Control { public object Content { get; set; } }
    public class UserControl : Control { public UIElement Content { get; set; } }
    public class Panel : FrameworkElement
    {
        public IList<UIElement> Children => throw null!;
        public Brush Background { get; set; }
    }
    public sealed class RowDefinition { public GridLength Height { get; set; } }
    public sealed class ColumnDefinition { public GridLength Width { get; set; } }
    public class Grid : Panel
    {
        public IList<RowDefinition> RowDefinitions => throw null!;
        public IList<ColumnDefinition> ColumnDefinitions => throw null!;
        public double ColumnSpacing { get; set; }
        public double RowSpacing { get; set; }
        public Thickness Padding { get; set; }
        public static void SetRow(FrameworkElement element, int value) { }
        public static void SetColumn(FrameworkElement element, int value) { }
    }
    public class StackPanel : Panel
    {
        public Orientation Orientation { get; set; }
        public double Spacing { get; set; }
        public Thickness Padding { get; set; }
    }
    public class Canvas : Panel
    {
        public static void SetLeft(UIElement element, double length) { }
        public static void SetTop(UIElement element, double length) { }
    }
    public sealed class Border : FrameworkElement
    {
        public UIElement Child { get; set; }
        public Thickness Padding { get; set; }
        public CornerRadius CornerRadius { get; set; }
        public Brush Background { get; set; }
        public Brush BorderBrush { get; set; }
        public Thickness BorderThickness { get; set; }
    }
    public sealed class TextBlock : FrameworkElement
    {
        public string Text { get; set; }
        public double FontSize { get; set; }
        public global::Windows.UI.Text.FontWeight FontWeight { get; set; }
        public Brush Foreground { get; set; }
        public TextWrapping TextWrapping { get; set; }
        public TextTrimming TextTrimming { get; set; }
        public int MaxLines { get; set; }
        public bool IsTextSelectionEnabled { get; set; }
    }
    public sealed class TextChangedEventArgs : RoutedEventArgs { }
    public delegate void TextChangedEventHandler(object sender, TextChangedEventArgs e);
    public class TextBox : Control
    {
        public string Text { get; set; }
        public string PlaceholderText { get; set; }
        public bool AcceptsReturn { get; set; }
        public event TextChangedEventHandler? TextChanged;
    }
    public class Button : ButtonBase { public FlyoutBase Flyout { get; set; } }
    public class DropDownButton : Button { }
    public class HyperlinkButton : ButtonBase { public Uri NavigateUri { get; set; } }
    public class CheckBox : ToggleButton { }
    public class ToggleSwitch : Control
    {
        public bool IsOn { get; set; }
        public object OnContent { get; set; }
        public object OffContent { get; set; }
        public object Header { get; set; }
        public event RoutedEventHandler? Toggled;
    }
    public class SelectionChangedEventArgs : RoutedEventArgs { }
    public delegate void SelectionChangedEventHandler(object sender, SelectionChangedEventArgs e);
    public class ItemsControl : Control { public IList<object> Items => throw null!; }
    public class Selector : ItemsControl
    {
        public int SelectedIndex { get; set; }
        public object SelectedItem { get; set; }
        public event SelectionChangedEventHandler? SelectionChanged;
    }
    public class ComboBox : Selector { }
    public class ListViewBase : Selector
    {
        public ListViewSelectionMode SelectionMode { get; set; }
        public IList<object> SelectedItems => throw null!;
        public bool IsItemClickEnabled { get; set; }
        public void SelectAll() { }
    }
    public class GridView : ListViewBase { }
    public class ListView : ListViewBase { }
    public class SelectorItem : ContentControl { }
    public class GridViewItem : SelectorItem { }
    public class ListViewItem : SelectorItem { }
    public class Slider : RangeBase { public double StepFrequency { get; set; } }
    public sealed class NumberBoxValueChangedEventArgs { public double NewValue => throw null!; public double OldValue => throw null!; }
    public class NumberBox : Control
    {
        public double Value { get; set; }
        public double Minimum { get; set; }
        public double Maximum { get; set; }
        public double SmallChange { get; set; }
        public double LargeChange { get; set; }
        public NumberBoxSpinButtonPlacementMode SpinButtonPlacementMode { get; set; }
        public event global::Windows.Foundation.TypedEventHandler<NumberBox, NumberBoxValueChangedEventArgs>? ValueChanged;
    }
    public sealed class Image : FrameworkElement
    {
        public ImageSource Source { get; set; }
        public Stretch Stretch { get; set; }
    }
    public class ScrollViewer : ContentControl
    {
        public ScrollBarVisibility HorizontalScrollBarVisibility { get; set; }
        public ScrollBarVisibility VerticalScrollBarVisibility { get; set; }
        public ScrollMode HorizontalScrollMode { get; set; }
        public ScrollMode VerticalScrollMode { get; set; }
    }
    public class IconElement : FrameworkElement { public Brush Foreground { get; set; } }
    public class FontIcon : IconElement
    {
        public string Glyph { get; set; }
        public double FontSize { get; set; }
        public FontFamily FontFamily { get; set; }
    }
    public class NavigationViewItemBase : ContentControl { }
    public class NavigationViewItem : NavigationViewItemBase { public IconElement Icon { get; set; } }
    public sealed class NavigationViewSelectionChangedEventArgs
    {
        public bool IsSettingsSelected => throw null!;
        public object SelectedItem => throw null!;
    }
    public class NavigationView : ContentControl
    {
        public NavigationViewPaneDisplayMode PaneDisplayMode { get; set; }
        public NavigationViewBackButtonVisible IsBackButtonVisible { get; set; }
        public bool IsPaneToggleButtonVisible { get; set; }
        public bool IsSettingsVisible { get; set; }
        public double OpenPaneLength { get; set; }
        public IList<object> MenuItems => throw null!;
        public object SettingsItem => throw null!;
        public object SelectedItem { get; set; }
        public event global::Windows.Foundation.TypedEventHandler<NavigationView, NavigationViewSelectionChangedEventArgs>? SelectionChanged;
    }
    public class InfoBar : Control
    {
        public bool IsOpen { get; set; }
        public bool IsClosable { get; set; }
        public InfoBarSeverity Severity { get; set; }
        public string Title { get; set; }
        public string Message { get; set; }
        public ButtonBase ActionButton { get; set; }
    }
    public class ContentDialog : ContentControl
    {
        public object Title { get; set; }
        public string PrimaryButtonText { get; set; }
        public string CloseButtonText { get; set; }
        public ContentDialogButton DefaultButton { get; set; }
        public global::Windows.Foundation.IAsyncOperation<ContentDialogResult> ShowAsync() => throw null!;
    }
    public class Flyout : FlyoutBase { public UIElement Content { get; set; } }
    public class MenuFlyoutItemBase : Control { }
    public class MenuFlyoutItem : MenuFlyoutItemBase
    {
        public string Text { get; set; }
        public IconElement Icon { get; set; }
        public event RoutedEventHandler? Click;
    }
    public class MenuFlyoutSeparator : MenuFlyoutItemBase { }
    public class MenuFlyout : FlyoutBase { public IList<MenuFlyoutItemBase> Items => throw null!; }
    public static class ToolTipService { public static void SetToolTip(DependencyObject element, object value) { } }
}

namespace Microsoft.Graphics.Canvas
{
    using global::Windows.Foundation;
    using global::Windows.UI;

    public interface ICanvasResourceCreator { CanvasDevice Device { get; } }
    public interface ICanvasImage : IDisposable { }
    public enum CanvasImageInterpolation { NearestNeighbor, Linear, Cubic, MultiSampleLinear, Anisotropic, HighQualityCubic }
    public enum CanvasAlphaMode { Premultiplied, Straight, Ignore }
    public enum CanvasBitmapFileFormat { Auto, Bmp, Png, Jpeg, Tiff, Gif, JpegXR }
    public sealed class CanvasDevice : ICanvasResourceCreator, IDisposable
    {
        public static CanvasDevice GetSharedDevice() => throw null!;
        public int MaximumBitmapSizeInPixels => throw null!;
        public CanvasDevice Device => this;
        public void Dispose() { }
    }
    public class CanvasBitmap : ICanvasImage
    {
        public static CanvasBitmap CreateFromBytes(ICanvasResourceCreator resourceCreator, byte[] bytes, int widthInPixels, int heightInPixels,
            global::Windows.Graphics.DirectX.DirectXPixelFormat format, float dpi, CanvasAlphaMode alpha) => throw null!;
        public IAsyncAction SaveAsync(global::Windows.Storage.Streams.IRandomAccessStream stream, CanvasBitmapFileFormat fileFormat, float quality) => throw null!;
        public void Dispose() { }
    }
    public sealed class CanvasRenderTarget : CanvasBitmap
    {
        public CanvasRenderTarget(ICanvasResourceCreator resourceCreator, float width, float height, float dpi) { }
        public CanvasDrawingSession CreateDrawingSession() => throw null!;
        public byte[] GetPixelBytes() => throw null!;
    }
    public sealed class CanvasActiveLayer : IDisposable { public void Dispose() { } }
    public sealed class CanvasDrawingSession : ICanvasResourceCreator, IDisposable
    {
        public CanvasDevice Device => throw null!;
        public System.Numerics.Matrix3x2 Transform { get; set; }
        public void Clear(Color color) { }
        public void DrawImage(ICanvasImage image, Rect destinationRectangle, Rect sourceRectangle) { }
        public void DrawImage(ICanvasImage image, Rect destinationRectangle, Rect sourceRectangle, float opacity, CanvasImageInterpolation interpolation) { }
        public void FillRectangle(Rect rect, Color color) { }
        public void DrawRectangle(Rect rect, Color color, float strokeWidth) { }
        public void DrawRectangle(Rect rect, Color color, float strokeWidth, Geometry.CanvasStrokeStyle strokeStyle) { }
        public void DrawEllipse(System.Numerics.Vector2 centerPoint, float radiusX, float radiusY, Color color, float strokeWidth, Geometry.CanvasStrokeStyle strokeStyle) { }
        public void DrawLine(System.Numerics.Vector2 point0, System.Numerics.Vector2 point1, Color color, float strokeWidth, Geometry.CanvasStrokeStyle strokeStyle) { }
        public void DrawGeometry(Geometry.CanvasGeometry geometry, Color color, float strokeWidth, Geometry.CanvasStrokeStyle strokeStyle) { }
        public void DrawText(string text, System.Numerics.Vector2 point, Color color, Text.CanvasTextFormat format) { }
        public CanvasActiveLayer CreateLayer(float opacity, Rect clipRectangle) => throw null!;
        public void Dispose() { }
    }
}

namespace Microsoft.Graphics.Canvas.Geometry
{
    public enum CanvasCapStyle { Flat, Square, Round, Triangle }
    public enum CanvasLineJoin { Miter, Bevel, Round, MiterOrBevel }
    public enum CanvasDashStyle { Solid, Dash, Dot, DashDot, DashDotDot }
    public enum CanvasFigureLoop { Closed, Open }
    public sealed class CanvasStrokeStyle : IDisposable
    {
        public CanvasCapStyle StartCap { get; set; }
        public CanvasCapStyle EndCap { get; set; }
        public CanvasCapStyle DashCap { get; set; }
        public CanvasLineJoin LineJoin { get; set; }
        public CanvasDashStyle DashStyle { get; set; }
        public void Dispose() { }
    }
    public sealed class CanvasPathBuilder : IDisposable
    {
        public CanvasPathBuilder(ICanvasResourceCreator resourceCreator) { }
        public void BeginFigure(System.Numerics.Vector2 startPoint) { }
        public void AddLine(System.Numerics.Vector2 endPoint) { }
        public void EndFigure(CanvasFigureLoop figureLoop) { }
        public void Dispose() { }
    }
    public sealed class CanvasGeometry : IDisposable
    {
        public static CanvasGeometry CreatePath(CanvasPathBuilder pathBuilder) => throw null!;
        public void Dispose() { }
    }
}

namespace Microsoft.Graphics.Canvas.Text
{
    public enum CanvasWordWrapping { Wrap, NoWrap }
    public sealed class CanvasTextFormat : IDisposable
    {
        public string FontFamily { get; set; }
        public float FontSize { get; set; }
        public CanvasWordWrapping WordWrapping { get; set; }
        public void Dispose() { }
    }
    public sealed class CanvasTextLayout : IDisposable
    {
        public CanvasTextLayout(ICanvasResourceCreator resourceCreator, string textString, CanvasTextFormat textFormat, float requestedWidth, float requestedHeight) { }
        public global::Windows.Foundation.Rect LayoutBounds => throw null!;
        public void Dispose() { }
    }
}

namespace Microsoft.Graphics.Canvas.UI
{
    public sealed class CanvasCreateResourcesEventArgs { }
}

namespace Microsoft.Graphics.Canvas.UI.Xaml
{
    public sealed class CanvasDrawEventArgs { public CanvasDrawingSession DrawingSession => throw null!; }
    public sealed class CanvasControl : Microsoft.UI.Xaml.Controls.UserControl, ICanvasResourceCreator
    {
        public global::Windows.UI.Color ClearColor { get; set; }
        public CanvasDevice Device => throw null!;
        public event global::Windows.Foundation.TypedEventHandler<CanvasControl, CanvasDrawEventArgs>? Draw;
        public event global::Windows.Foundation.TypedEventHandler<CanvasControl, CanvasCreateResourcesEventArgs>? CreateResources;
        public void Invalidate() { }
        public void RemoveFromVisualTree() { }
    }
}

namespace SimpleScreenShot
{
    // Stands in for the code the XAML compiler generates from App.xaml.
    public partial class App { private void InitializeComponent() { } }
}
