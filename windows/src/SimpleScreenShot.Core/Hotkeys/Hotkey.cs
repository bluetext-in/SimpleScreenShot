using System.Globalization;

namespace SimpleScreenShot.Core;

/// <summary>Actions that can have a global shortcut. Names are stored in settings; never rename them.</summary>
public enum HotkeyAction
{
    Region, FullScreen, AllDisplays, Window, FullScreenToClipboard, ClipboardHistory,
}

public static class HotkeyActions
{
    public static IReadOnlyList<HotkeyAction> All { get; } = Enum.GetValues<HotkeyAction>();

    public static string Title(this HotkeyAction action) => action switch
    {
        HotkeyAction.Region => "Capture Region",
        HotkeyAction.FullScreen => "Capture Full Screen",
        HotkeyAction.AllDisplays => "Capture All Displays",
        HotkeyAction.Window => "Capture Front Window",
        HotkeyAction.FullScreenToClipboard => "Full Screen to Clipboard",
        HotkeyAction.ClipboardHistory => "Open Clipboard History",
        _ => action.ToString(),
    };

    /// <summary>Identifier passed to RegisterHotKey (1-based, stable).</summary>
    public static int Id(this HotkeyAction action) => (int)action + 1;

    public static HotkeyAction? FromId(int id) =>
        id >= 1 && id <= All.Count ? (HotkeyAction)(id - 1) : null;

    /// <summary>
    /// Ready-to-use shortcuts, like ⇧⌘3/4 on a Mac. Print Screen is left alone because Windows 11 gives it
    /// to the Snipping Tool by default. Change them in Settings → Shortcuts.
    /// </summary>
    public static Dictionary<HotkeyAction, string> Defaults() => new()
    {
        [HotkeyAction.Region] = "Ctrl+Shift+1",
        [HotkeyAction.FullScreen] = "Ctrl+Shift+2",
        [HotkeyAction.AllDisplays] = "Ctrl+Shift+3",
        [HotkeyAction.Window] = "Ctrl+Shift+4",
        [HotkeyAction.FullScreenToClipboard] = "",
        [HotkeyAction.ClipboardHistory] = "",
    };
}

/// <summary>Modifier flags with the same values as RegisterHotKey's MOD_ALT, MOD_CONTROL, MOD_SHIFT and MOD_WIN.</summary>
[Flags]
public enum HotkeyModifiers
{
    None = 0,
    Alt = 1,
    Control = 2,
    Shift = 4,
    Windows = 8,
}

/// <summary>A global keyboard shortcut: modifiers plus a Windows virtual-key code.</summary>
public readonly record struct Hotkey(HotkeyModifiers Modifiers, int VirtualKey)
{
    public bool IsEmpty => VirtualKey == 0;

    public override string ToString()
    {
        if (IsEmpty) return "";
        var parts = new List<string>(5);
        if (Modifiers.HasFlag(HotkeyModifiers.Control)) parts.Add("Ctrl");
        if (Modifiers.HasFlag(HotkeyModifiers.Alt)) parts.Add("Alt");
        if (Modifiers.HasFlag(HotkeyModifiers.Shift)) parts.Add("Shift");
        if (Modifiers.HasFlag(HotkeyModifiers.Windows)) parts.Add("Win");
        parts.Add(KeyNames.Name(VirtualKey));
        return string.Join('+', parts);
    }

    public static bool TryParse(string? text, out Hotkey hotkey)
    {
        hotkey = default;
        if (string.IsNullOrWhiteSpace(text)) return false;
        var modifiers = HotkeyModifiers.None;
        int key = 0;
        // Split on '+' but allow the key itself to be "+" (written "Ctrl++").
        var tokens = new List<string>();
        var current = "";
        for (int i = 0; i < text.Length; i++)
        {
            char c = text[i];
            if (c == '+' && current.Length > 0) { tokens.Add(current); current = ""; }
            else current += c;
        }
        if (current.Length > 0) tokens.Add(current);
        foreach (var raw in tokens)
        {
            var token = raw.Trim();
            switch (token.ToLowerInvariant())
            {
                case "ctrl": case "control": modifiers |= HotkeyModifiers.Control; continue;
                case "alt": modifiers |= HotkeyModifiers.Alt; continue;
                case "shift": modifiers |= HotkeyModifiers.Shift; continue;
                case "win": case "windows": modifiers |= HotkeyModifiers.Windows; continue;
            }
            if (key != 0 || !KeyNames.TryParse(token, out key)) return false;
        }
        if (key == 0) return false;
        hotkey = new Hotkey(modifiers, key);
        return true;
    }

    /// <summary>Null if the shortcut can be used globally, otherwise why not.</summary>
    public string? Problem()
    {
        if (IsEmpty) return "Press a key combination.";
        if (KeyNames.IsModifier(VirtualKey)) return "Add a key besides Ctrl, Alt, Shift or Win.";
        bool standalone = KeyNames.IsFunctionKey(VirtualKey) || VirtualKey is KeyNames.PrintScreen or KeyNames.Pause or KeyNames.ScrollLock;
        var strong = Modifiers & (HotkeyModifiers.Control | HotkeyModifiers.Alt | HotkeyModifiers.Windows);
        if (strong == HotkeyModifiers.None && !standalone)
            return "Use Ctrl, Alt or Win with this key, or it would stop working for typing.";
        if (Modifiers == HotkeyModifiers.Control && VirtualKey is >= 'A' and <= 'Z' && "ACVXYZS".Contains((char)VirtualKey))
            return "Ctrl+" + (char)VirtualKey + " is used for editing in most apps.";
        if (Modifiers == HotkeyModifiers.Alt && VirtualKey is KeyNames.F4 or KeyNames.Tab)
            return "Windows uses this shortcut.";
        if (Modifiers == (HotkeyModifiers.Control | HotkeyModifiers.Alt) && VirtualKey == KeyNames.Delete)
            return "Windows uses this shortcut.";
        if (Modifiers == HotkeyModifiers.Windows && VirtualKey == 'L')
            return "Windows uses Win+L to lock the PC.";
        return null;
    }
}

/// <summary>Names of Windows virtual-key codes, for showing and parsing shortcuts.</summary>
public static class KeyNames
{
    public const int Back = 0x08, Tab = 0x09, Return = 0x0D, Shift = 0x10, Control = 0x11, Menu = 0x12, Pause = 0x13;
    public const int CapsLock = 0x14, Escape = 0x1B, Space = 0x20, PageUp = 0x21, PageDown = 0x22, End = 0x23, Home = 0x24;
    public const int Left = 0x25, Up = 0x26, Right = 0x27, Down = 0x28, PrintScreen = 0x2C, Insert = 0x2D, Delete = 0x2E;
    public const int LeftWindows = 0x5B, RightWindows = 0x5C, NumPad0 = 0x60, Multiply = 0x6A, Add = 0x6B, Subtract = 0x6D;
    public const int Decimal = 0x6E, Divide = 0x6F, F1 = 0x70, F4 = 0x73, F24 = 0x87, NumLock = 0x90, ScrollLock = 0x91;
    public const int LeftShift = 0xA0, RightShift = 0xA1, LeftControl = 0xA2, RightControl = 0xA3, LeftMenu = 0xA4, RightMenu = 0xA5;

    private static readonly Dictionary<int, string> Special = new()
    {
        [Back] = "Backspace", [Tab] = "Tab", [Return] = "Enter", [Pause] = "Pause", [CapsLock] = "CapsLock",
        [Escape] = "Esc", [Space] = "Space", [PageUp] = "PageUp", [PageDown] = "PageDown", [End] = "End",
        [Home] = "Home", [Left] = "Left", [Up] = "Up", [Right] = "Right", [Down] = "Down",
        [PrintScreen] = "PrintScreen", [Insert] = "Insert", [Delete] = "Delete", [Multiply] = "Num*",
        [Add] = "Num+", [Subtract] = "Num-", [Decimal] = "Num.", [Divide] = "Num/", [NumLock] = "NumLock",
        [ScrollLock] = "ScrollLock",
        [0xBA] = ";", [0xBB] = "=", [0xBC] = ",", [0xBD] = "-", [0xBE] = ".", [0xBF] = "/", [0xC0] = "`",
        [0xDB] = "[", [0xDC] = "\\", [0xDD] = "]", [0xDE] = "'",
    };

    public static string Name(int vk)
    {
        if (vk is >= '0' and <= '9' or >= 'A' and <= 'Z') return ((char)vk).ToString();
        if (vk >= F1 && vk <= F24) return "F" + (vk - F1 + 1).ToString(CultureInfo.InvariantCulture);
        if (vk >= NumPad0 && vk <= NumPad0 + 9) return "Num" + (vk - NumPad0).ToString(CultureInfo.InvariantCulture);
        return Special.TryGetValue(vk, out var name) ? name : "Key" + vk.ToString(CultureInfo.InvariantCulture);
    }

    public static bool TryParse(string name, out int vk)
    {
        vk = 0;
        if (string.IsNullOrEmpty(name)) return false;
        if (name.Length == 1)
        {
            char c = char.ToUpperInvariant(name[0]);
            if (c is >= '0' and <= '9' or >= 'A' and <= 'Z') { vk = c; return true; }
        }
        if (name.Length >= 2 && (name[0] == 'F' || name[0] == 'f') &&
            int.TryParse(name.AsSpan(1), NumberStyles.None, CultureInfo.InvariantCulture, out int f) && f is >= 1 and <= 24)
        {
            vk = F1 + f - 1;
            return true;
        }
        if (name.StartsWith("Num", StringComparison.OrdinalIgnoreCase) && name.Length == 4 && char.IsAsciiDigit(name[3]))
        {
            vk = NumPad0 + (name[3] - '0');
            return true;
        }
        foreach (var (key, value) in Special)
        {
            if (string.Equals(value, name, StringComparison.OrdinalIgnoreCase)) { vk = key; return true; }
        }
        if (string.Equals(name, "Return", StringComparison.OrdinalIgnoreCase)) { vk = Return; return true; }
        if (string.Equals(name, "Escape", StringComparison.OrdinalIgnoreCase)) { vk = Escape; return true; }
        if (string.Equals(name, "PrtSc", StringComparison.OrdinalIgnoreCase)) { vk = PrintScreen; return true; }
        if (name.StartsWith("Key", StringComparison.OrdinalIgnoreCase) &&
            int.TryParse(name.AsSpan(3), NumberStyles.None, CultureInfo.InvariantCulture, out int code) && code is > 0 and < 256)
        {
            vk = code;
            return true;
        }
        return false;
    }

    public static bool IsModifier(int vk) => vk is Shift or Control or Menu or LeftWindows or RightWindows
        or LeftShift or RightShift or LeftControl or RightControl or LeftMenu or RightMenu;

    public static bool IsFunctionKey(int vk) => vk >= F1 && vk <= F24;
}
