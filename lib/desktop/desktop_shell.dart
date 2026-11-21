// Windows / macOS / Linux integration: tray icon, global hotkey and the
// frameless popup window. All desktop-package calls live in this one file.
//
// Uses the native API of window_manager 0.7 and tray_manager 0.9 (both built
// on nativeapi). Window and tray calls are synchronous; only the hotkey
// package is still async.

import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:tray_manager/tray_manager.dart' as tray;
import 'package:window_manager/window_manager.dart' as wm;

bool get isDesktop => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

class DesktopShell {
  DesktopShell._();
  static final instance = DesktopShell._();

  /// Global shortcut that opens the popup from anywhere, including in-game.
  static final hotKey = HotKey(
    key: PhysicalKeyboardKey.space,
    modifiers: [HotKeyModifier.control, HotKeyModifier.shift],
    scope: HotKeyScope.system,
  );
  static const hotKeyLabel = 'Ctrl+Shift+Space';

  /// Called after the popup is shown, so the app can restore focus.
  VoidCallback? onShown;

  /// Called just before the popup hides, so the app can save its state.
  VoidCallback? onHiding;

  /// Hide the popup when you click away from it, like a launcher.
  bool hideOnBlur = true;

  wm.Window? _window;

  // Native tray objects must stay referenced: if they are garbage-collected,
  // the icon disappears from the tray.
  tray.TrayIcon? _trayIcon;
  tray.Menu? _trayMenu;
  final List<tray.MenuItem> _menuItems = [];

  /// Tracked here rather than asked of the window, whose answer can be out
  /// of date while the window is losing focus.
  bool _visible = true;
  bool _quitting = false;

  Future<void> init() async {
    _initWindow();
    _initTray();

    // Clear registrations left over from a hot restart, then register.
    await hotKeyManager.unregisterAll();
    await hotKeyManager.register(hotKey, keyDownHandler: (_) => toggle());
  }

  void _initWindow() {
    final window = wm.WindowManager.instance.getCurrent();
    if (window == null) {
      debugPrint('Tome: no native window found; popup features disabled');
      return;
    }
    _window = window;

    window
      ..title = 'Tome'
      ..titleBarStyle = wm.TitleBarStyle.hidden
      ..isWindowControlButtonsVisible = true
      ..minimumSize = wm.SizeToNative(const Size(600, 400)).toNative()
      ..isAlwaysOnTop = true
      ..isVisibleInTaskbar = false;
    window.setSize(wm.SizeToNative(const Size(1000, 640)).toNative(), false);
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

    window.show();
    window.focus();
    _visible = true;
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
    icon.setTooltip('Tome · $hotKeyLabel');

    final menu = tray.Menu.create();
    final openItem = tray.MenuItem.createWithLabelAndType(
      'Open Tome    $hotKeyLabel',
      tray.MenuItemType.normal,
    );
    final quitItem = tray.MenuItem.createWithLabelAndType('Quit', tray.MenuItemType.normal);

    if (menu != null && openItem != null && quitItem != null) {
      openItem.addListener((e) {
        if (e is tray.MenuItemClickedEvent) show();
      });
      quitItem.addListener((e) {
        if (e is tray.MenuItemClickedEvent) quit();
      });
      menu
        ..addItem(openItem)
        ..addSeparator()
        ..addItem(quitItem);
      _trayMenu = menu;
      _menuItems
        ..clear()
        ..addAll([openItem, quitItem]);
      icon
        ..setContextMenu(menu)
        ..setContextMenuTrigger(tray.ContextMenuTrigger.rightClicked);
    }

    icon.addListener((event) {
      if (event is tray.TrayIconClickedEvent) show();
    });
    icon.setVisible(true);
  }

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
    // Closing the last window ends the app. If the platform can't close it,
    // exit directly.
    final closed = _window?.close() ?? false;
    if (!closed) exit(0);
  }
}
