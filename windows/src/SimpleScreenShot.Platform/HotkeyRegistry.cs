using System.Runtime.InteropServices;
using SimpleScreenShot.Core;

namespace SimpleScreenShot.Platform;

/// <summary>Registers the global shortcuts with RegisterHotKey on the message window.</summary>
public sealed class HotkeyRegistry : IDisposable
{
    private readonly MessageWindow _window;
    private readonly Dictionary<HotkeyAction, Hotkey> _registered = [];

    public HotkeyRegistry(MessageWindow window)
    {
        _window = window;
        _window.HotkeyPressed += OnHotkey;
    }

    public event Action<HotkeyAction>? Pressed;

    /// <summary>Why a shortcut could not be registered, per action (empty when all worked).</summary>
    public Dictionary<HotkeyAction, string> Problems { get; } = [];

    public IReadOnlyDictionary<HotkeyAction, Hotkey> Registered => _registered;

    /// <summary>Replaces all registrations with the shortcuts from settings.</summary>
    public void Apply(AppSettings settings)
    {
        UnregisterAll();
        Problems.Clear();
        foreach (var action in HotkeyActions.All)
        {
            if (settings.HotkeyFor(action) is not { } hotkey) continue;
            if (hotkey.Problem() is { } problem)
            {
                Problems[action] = problem;
                continue;
            }
            if (Register(action, hotkey, out var error)) continue;
            Problems[action] = error;
        }
    }

    /// <summary>Tries a single shortcut (for the shortcut recorder). Returns false with a reason if it is taken.</summary>
    public bool TryRegister(HotkeyAction action, Hotkey hotkey, out string problem)
    {
        Unregister(action);
        if (hotkey.Problem() is { } invalid)
        {
            problem = invalid;
            return false;
        }
        bool ok = Register(action, hotkey, out problem);
        if (ok) Problems.Remove(action);
        else Problems[action] = problem;
        return ok;
    }

    public void Unregister(HotkeyAction action)
    {
        if (_registered.Remove(action)) Native.UnregisterHotKey(_window.Handle, action.Id());
    }

    /// <summary>Removes every shortcut, for example while recording a new one.</summary>
    public void UnregisterAll()
    {
        foreach (var action in _registered.Keys.ToList()) Unregister(action);
    }

    private bool Register(HotkeyAction action, Hotkey hotkey, out string problem)
    {
        // Another action may already use the same combination.
        var clash = _registered.FirstOrDefault(pair => pair.Value == hotkey);
        if (clash.Value == hotkey && !clash.Value.IsEmpty)
        {
            problem = $"Already used for {clash.Key.Title()}.";
            return false;
        }
        if (Native.RegisterHotKey(_window.Handle, action.Id(), (uint)hotkey.Modifiers | Native.MOD_NOREPEAT, (uint)hotkey.VirtualKey))
        {
            _registered[action] = hotkey;
            problem = "";
            return true;
        }
        int error = Marshal.GetLastWin32Error();
        problem = error == 1409 // ERROR_HOTKEY_ALREADY_REGISTERED
            ? $"{hotkey} is already used by Windows or another app."
            : $"{hotkey} could not be registered (error {error}).";
        return false;
    }

    private void OnHotkey(int id)
    {
        if (HotkeyActions.FromId(id) is { } action) Pressed?.Invoke(action);
    }

    public void Dispose()
    {
        UnregisterAll();
        _window.HotkeyPressed -= OnHotkey;
    }
}
