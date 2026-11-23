// Windows / macOS / Linux integration: tray icon, global hotkey and the
// frameless popup window. All desktop-package calls live in this one file.
//
// Uses the native API of window_manager 0.7 and tray_manager 0.9 (both built
// on nativeapi). Window and tray calls are synchronous; only the hotkey
// package is still async.

import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart' as na show LaunchAtLogin;
import 'package:tray_manager/tray_manager.dart' as tray;
import 'package:window_manager/window_manager.dart' as wm;

bool get isDesktop => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

/// What shows behind Tome's translucent page tint.
enum Backdrop {
  /// Windows 11 Mica: tinted by the desktop wallpaper only.
  mica(wm.VisualEffect.mica),

  /// Windows Acrylic: the windows behind Tome, blurred.
  acrylic(wm.VisualEffect.acrylic),

  /// No effect; the whole window fades so the windows behind show sharp.
  clear(null);

  const Backdrop(this._effect);
  final wm.VisualEffect? _effect;

  static Backdrop fromName(String? name) =>
      values.firstWhere((b) => b.name == name, orElse: () => mica);
}

class DesktopShell {
  DesktopShell._();
  static final instance = DesktopShell._();

  /// Every registration uses this id, so a new shortcut replaces the old one.
  static const _hotKeyId = 'tome-toggle';

  /// The shortcut used until the user picks another: Ctrl+Shift+Space.
  static HotKey get defaultHotKey => HotKey(
        identifier: _hotKeyId,
        key: PhysicalKeyboardKey.space,
        modifiers: [HotKeyModifier.control, HotKeyModifier.shift],
        scope: HotKeyScope.system,
      );

  HotKey _hotKey = defaultHotKey;

  /// Global shortcut that opens the popup from anywhere, including in-game.
  HotKey get hotKey => _hotKey;
  String get hotKeyLabel => describeHotKey(_hotKey);

  /// "Ctrl+Shift+Space" style text for a shortcut.
  static String describeHotKey(HotKey hotKey) {
    final mods = hotKey.modifiers ?? const <HotKeyModifier>[];
    final parts = <String>[
      if (mods.contains(HotKeyModifier.control)) 'Ctrl',
      if (mods.contains(HotKeyModifier.alt)) 'Alt',
      if (mods.contains(HotKeyModifier.shift)) 'Shift',
      if (mods.contains(HotKeyModifier.meta)) Platform.isMacOS ? 'Cmd' : 'Win',
      if (mods.contains(HotKeyModifier.fn)) 'Fn',
      if (mods.contains(HotKeyModifier.capsLock)) 'Caps Lock',
      _keyName(hotKey),
    ];
    return parts.join('+');
  }

  static String _keyName(HotKey hotKey) {
    String? label;
    try {
      label = hotKey.logicalKey.keyLabel;
    } catch (_) {
      label = null;
    }
    if (label == ' ') return 'Space';
    if (label != null && label.trim().isNotEmpty) {
      return label.length == 1 ? label.toUpperCase() : label;
    }
    try {
      return hotKey.physicalKey.debugName ?? 'Key';
    } catch (_) {
      return 'Key';
    }
  }

  /// Called when the tray's Settings item is clicked (after showing the popup).
  VoidCallback? onOpenSettings;

  /// Passed by the login entry so Tome starts quietly in the tray. The
  /// Windows runner checks for it too, so the window is never flashed.
  static const startHiddenArg = '--hidden';

  /// Called after the popup is shown, so the app can restore focus.
  VoidCallback? onShown;

  /// Called just before the popup hides, so the app can save its state.
  VoidCallback? onHiding;

  /// Hide the popup when you click away from it, like a launcher.
  bool hideOnBlur = true;

  wm.Window? _window;

  /// The backdrop in effect, or null for a solid window. While one is in
  /// effect the theme paints a translucent tint so it shows through.
  Backdrop? get backdrop => _backdrop;
  Backdrop? _backdrop;

  /// First Windows 11 build (22H2) where Mica and Acrylic are system
  /// backdrops. Below it nativeapi falls back to a plain blur-behind.
  static const _systemBackdropMinBuild = 22621;

  static int? _windowsBuild() {
    final match = RegExp(r'Build (\d+)').firstMatch(Platform.operatingSystemVersion);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  /// Whether this system can show [b]. Windows only for now.
  static bool supportsBackdrop(Backdrop b) {
    if (!Platform.isWindows) return false;
    return switch (b) {
      Backdrop.clear => true,
      Backdrop.mica || Backdrop.acrylic =>
        (_windowsBuild() ?? 0) >= _systemBackdropMinBuild && wm.Window.isVisualEffectSupported(b._effect!),
    };
  }

  /// True when the page should be a translucent tint over a Mica or Acrylic
  /// backdrop. Clear instead fades the whole window (see [setOpacity]).
  bool get tintsBackground => _backdrop == Backdrop.mica || _backdrop == Backdrop.acrylic;

  /// Lowest whole-window opacity for Clear, so the popup never vanishes.
  static const minClearOpacity = 0.2;

  /// The popup's size when Tome starts: 1280 x 820, shrunk to 90% of the
  /// screen on smaller ones (a 1366 x 768 laptop gets 1229 x 691).
  static Size defaultSize() {
    const preferred = Size(1280, 820);
    final displays = PlatformDispatcher.instance.displays;
    if (displays.isEmpty) return preferred;
    final d = displays.first;
    final screen = d.size / d.devicePixelRatio; // logical pixels
    if (screen.isEmpty) return preferred;
    // Never below the window's 600 x 400 minimum.
    double fit(double want, double available, double least) =>
        want < available ? want : (available > least ? available : least);
    return Size(
      fit(preferred.width, screen.width * 0.9, 600),
      fit(preferred.height, screen.height * 0.9, 400),
    );
  }

  double _opacity = 1.0;

  /// The user's opacity setting. With Clear it fades the whole window, text
  /// included (Windows 11 shows black, not what's behind, under a
  /// see-through Flutter view without Mica or Acrylic, so a sharp clear
  /// background can't be done per pixel). Otherwise the window stays opaque
  /// and the theme uses the value as its tint.
  void setOpacity(double value) {
    _opacity = value;
    _applyOpacity();
  }

  void _applyOpacity() {
    _window?.opacity = _backdrop == Backdrop.clear ? _opacity.clamp(minClearOpacity, 1.0) : 1.0;
  }

  /// Switches the window's backdrop. Returns the one now in effect: [b], or
  /// null (solid) when the system refused it.
  Backdrop? setBackdrop(Backdrop b) {
    final window = _window;
    if (window == null) return _backdrop = null;
    var ok = supportsBackdrop(b);
    if (ok) {
      final effect = b._effect;
      ok = window.setVisualEffect(effect ?? wm.VisualEffect.none);
    } else {
      window.setVisualEffect(wm.VisualEffect.none);
    }
    if (!ok) debugPrint('Tome: backdrop ${b.name} refused; using a solid background');
    _backdrop = ok ? b : null;
    _applyOpacity();
    return _backdrop;
  }

  // Native tray objects must stay referenced: if they are garbage-collected,
  // the icon disappears from the tray.
  tray.TrayIcon? _trayIcon;
  tray.Menu? _trayMenu;
  final List<tray.MenuItem> _menuItems = [];

  /// Tracked here rather than asked of the window, whose answer can be out
  /// of date while the window is losing focus.
  bool _visible = true;
  bool _quitting = false;

  /// The "Start with Windows" entry. Null where the OS doesn't support it.
  na.LaunchAtLogin? _launchAtLogin;

  Future<void> init({
    bool startHidden = false,
    HotKey? hotKey,
    bool hideOnBlur = true,
    Backdrop backdrop = Backdrop.mica,
    double opacity = 1.0,
  }) async {
    this.hideOnBlur = hideOnBlur;
    _initLaunchAtLogin();
    _initWindow(startHidden: startHidden);
    _opacity = opacity;
    if (_window != null) setBackdrop(backdrop);

    // Clear registrations left over from a hot restart, then register the
    // saved shortcut. If Windows refuses it now, fall back to the default.
    await hotKeyManager.unregisterAll();
    final preferred = hotKey == null ? defaultHotKey : _normalize(hotKey);
    try {
      await _register(preferred);
      _hotKey = preferred;
    } catch (e) {
      debugPrint('Tome: could not register ${describeHotKey(preferred)}: $e');
      try {
        await _register(defaultHotKey);
        _hotKey = defaultHotKey;
      } catch (e) {
        debugPrint('Tome: could not register the default hotkey either: $e');
      }
    }

    _initTray(); // after the hotkey, so the menu shows the one in use
  }

  HotKey _normalize(HotKey k) => HotKey(
        identifier: _hotKeyId,
        key: k.key,
        modifiers: k.modifiers,
        scope: HotKeyScope.system,
      );

  Future<void> _register(HotKey k) =>
      hotKeyManager.register(k, keyDownHandler: (_) => toggle());

  /// Switches to a new shortcut. Returns null on success, or a message to
  /// show when Windows refuses it (the old shortcut then keeps working).
  Future<String?> changeHotKey(HotKey next) async {
    final candidate = _normalize(next);
    await hotKeyManager.unregisterAll();
    try {
      await _register(candidate);
      _hotKey = candidate;
      _refreshTrayLabels();
      return null;
    } catch (e) {
      debugPrint('Tome: could not register ${describeHotKey(candidate)}: $e');
      try {
        await _register(_hotKey);
      } catch (_) {}
      return '${describeHotKey(candidate)} is not available. '
          'Another app may already be using it.';
    }
  }

  /// Stops listening while a new shortcut is being recorded, so pressing
  /// the current one doesn't hide the window mid-recording.
  Future<void> pauseHotKey() => hotKeyManager.unregisterAll();

  Future<void> resumeHotKey() async {
    try {
      await _register(_hotKey);
    } catch (e) {
      debugPrint('Tome: could not re-register the hotkey: $e');
    }
  }

  bool get supportsStartWithWindows => _launchAtLogin != null;

  void _initLaunchAtLogin() {
    if (!na.LaunchAtLogin.isSupported()) return;
    _launchAtLogin = na.LaunchAtLogin.createWithIdAndDisplayName('tome', 'Tome');
    // If Tome was moved (or rebuilt elsewhere), point the entry at this copy.
    final entry = _launchAtLogin;
    if (entry != null && entry.isEnabled && entry.executablePath != Platform.resolvedExecutable) {
      entry.setProgram(Platform.resolvedExecutable, const [startHiddenArg]);
      entry.enable();
    }
  }

  bool get startsWithWindows => _launchAtLogin?.isEnabled ?? false;

  /// Turns the login entry on or off. Returns the resulting state.
  bool setStartsWithWindows(bool enabled) {
    final entry = _launchAtLogin;
    if (entry == null) return false;
    if (enabled) {
      entry.setProgram(Platform.resolvedExecutable, const [startHiddenArg]);
      entry.enable();
    } else {
      entry.disable();
    }
    _refreshStartupItem();
    return entry.isEnabled;
  }

  /// Called by the tray checkbox; lets the settings page refresh too.
  VoidCallback? onStartupChanged;

  void _initWindow({required bool startHidden}) {
    final window = wm.WindowManager.instance.getCurrent();
    if (window == null) {
      debugPrint('Tome: no native window found; popup features disabled');
      return;
    }
    _window = window;

    window
      ..title = 'Tome'
      ..titleBarStyle = wm.TitleBarStyle.hidden
      // No minimize/maximize/close: Esc, the hotkey, click-away and the tray
      // already hide the popup, and edges still resize it. This is enough
      // on macOS and Linux; on Windows the runner strips the button styles
      // (windows/runner/win32_window.cpp), which this setting doesn't.
      ..isWindowControlButtonsVisible = false
      ..minimumSize = wm.SizeToNative(const Size(600, 400)).toNative()
      ..isAlwaysOnTop = true
      ..isVisibleInTaskbar = false;
    window.setSize(wm.SizeToNative(defaultSize()).toNative(), false);
    window.center();

    window.addListener((event) {
      switch (event) {
        case wm.WindowCloseRequestedEvent(:final request):
          // Closing hides to the tray; only Quit really closes.
          if (_quitting) return;
          request.cancel();
          hide();
        case wm.WindowBlurredEvent():
          if (hideOnBlur) hide();
        default:
          break;
      }
    });

    if (startHidden) {
      window.hide(); // the runner never showed it; make sure it stays hidden
      _visible = false;
    } else {
      window.show();
      window.focus();
      _visible = true;
    }
  }

  void _initTray() {
    final icon = tray.TrayIcon.create();
    if (icon == null) {
      debugPrint('Tome: tray icon not available on this system');
      return;
    }
    _trayIcon = icon;

    final image = tray.ImageAsset.fromAsset(
      Platform.isWindows ? 'assets/tray/tray_icon.ico' : 'assets/tray/tray_icon.png',
    );
    if (image != null) icon.icon = image;
    icon.setTooltip(_tooltip);

    final menu = tray.Menu.create();
    final openItem = tray.MenuItem.createWithLabelAndType(_openLabel, tray.MenuItemType.normal);
    _openItem = openItem;
    final settingsItem = tray.MenuItem.createWithLabelAndType('Settings…', tray.MenuItemType.normal);
    final quitItem = tray.MenuItem.createWithLabelAndType('Quit', tray.MenuItemType.normal);
    // Only offered where the OS supports a login entry.
    final startupItem = _launchAtLogin == null
        ? null
        : tray.MenuItem.createWithLabelAndType('Start with Windows', tray.MenuItemType.checkbox);

    if (menu != null && openItem != null && quitItem != null) {
      openItem.addListener((e) {
        if (e is tray.MenuItemClickedEvent) show();
      });
      quitItem.addListener((e) {
        if (e is tray.MenuItemClickedEvent) quit();
      });
      settingsItem?.addListener((e) {
        if (e is tray.MenuItemClickedEvent) {
          show().then((_) => onOpenSettings?.call());
        }
      });
      menu.addItem(openItem);
      if (settingsItem != null) menu.addItem(settingsItem);
      menu.addSeparator();
      if (startupItem != null) {
        _startupItem = startupItem;
        startupItem.state = _checkState(startsWithWindows);
        // A click doesn't tick the box by itself: flip the setting, then show
        // whatever state the OS actually ended up with.
        startupItem.addListener((e) {
          if (e is tray.MenuItemClickedEvent) {
            setStartsWithWindows(!startsWithWindows); // also updates the tick
            onStartupChanged?.call();
          }
        });
        menu
          ..addItem(startupItem)
          ..addSeparator();
      }
      menu.addItem(quitItem);
      _trayMenu = menu;
      _menuItems
        ..clear()
        ..addAll([openItem, quitItem, ?settingsItem, ?startupItem]);
      icon
        ..setContextMenu(menu)
        ..setContextMenuTrigger(tray.ContextMenuTrigger.rightClicked);
    }

    icon.addListener((event) {
      if (event is tray.TrayIconClickedEvent) show();
    });
    icon.setVisible(true);
  }

  tray.MenuItem? _openItem;
  tray.MenuItem? _startupItem;

  String get _tooltip => 'Tome · $hotKeyLabel';
  String get _openLabel => 'Open Tome    $hotKeyLabel';

  void _refreshTrayLabels() {
    _trayIcon?.setTooltip(_tooltip);
    _openItem?.label = _openLabel;
  }

  /// Keeps the tray checkbox in step when the setting changes elsewhere.
  void _refreshStartupItem() {
    _startupItem?.state = _checkState(startsWithWindows);
  }

  static tray.MenuItemState _checkState(bool on) =>
      on ? tray.MenuItemState.checked : tray.MenuItemState.unchecked;

  Future<void> show() async {
    final window = _window;
    if (window == null) return;
    _visible = true;
    if (window.isMinimized) window.restore();
    window.show();
    window.focus();
    onShown?.call();
  }

  Future<void> hide() async {
    final window = _window;
    if (window == null || !_visible) return;
    _visible = false;
    onHiding?.call();
    window.hide();
  }

  Future<void> toggle() async {
    if (_visible && (_window?.isFocused ?? false)) {
      await hide();
    } else {
      await show();
    }
  }

  Future<void> quit() async {
    _quitting = true;
    await hotKeyManager.unregisterAll();
    // Release the tray objects: icon first so the menu is detached.
    _trayIcon?.dispose();
    _trayIcon = null;
    _trayMenu?.dispose();
    _trayMenu = null;
    for (final item in _menuItems) {
      item.dispose();
    }
    _menuItems.clear();
    _openItem = null;
    _startupItem = null;
    // Closing the last window ends the app. If the platform can't close it,
    // exit directly.
    final closed = _window?.close() ?? false;
    if (!closed) exit(0);
  }
}
