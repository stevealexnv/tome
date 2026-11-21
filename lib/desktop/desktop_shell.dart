// Windows / macOS / Linux integration: tray icon, global hotkey and the
// frameless popup window. All desktop-package calls live in this one file.
//
// Uses the 0.5.x-style APIs these packages keep under `legacy.dart`.
// If a package update breaks the build, this is the only file to fix.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:tray_manager/legacy.dart' as tray;
import 'package:window_manager/legacy.dart' as wm;

bool get isDesktop => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

class DesktopShell with wm.WindowListener, tray.TrayListener {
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

  Future<void> init() async {
    await wm.windowManager.ensureInitialized();

    const options = wm.WindowOptions(
      title: 'Tome',
      size: Size(1000, 640),
      minimumSize: Size(600, 400),
      center: true,
      skipTaskbar: true,
      alwaysOnTop: true,
      titleBarStyle: wm.TitleBarStyle.hidden,
    );
    await wm.windowManager.waitUntilReadyToShow(options, () async {
      await wm.windowManager.show();
      await wm.windowManager.focus();
    });
    await wm.windowManager.setPreventClose(true);
    wm.windowManager.addListener(this);

    // Clear registrations left over from a hot restart, then register.
    await hotKeyManager.unregisterAll();
    await hotKeyManager.register(hotKey, keyDownHandler: (_) => toggle());

    await tray.trayManager.setIcon(
      Platform.isWindows ? 'assets/tray/tray_icon.ico' : 'assets/tray/tray_icon.png',
    );
    await tray.trayManager.setToolTip('Tome · $hotKeyLabel');
    await tray.trayManager.setContextMenu(tray.Menu(items: [
      tray.MenuItem(key: 'show', label: 'Open Tome    $hotKeyLabel'),
      tray.MenuItem.separator(),
      tray.MenuItem(key: 'quit', label: 'Quit'),
    ]));
    tray.trayManager.addListener(this);
  }

  Future<void> show() async {
    _visible = true;
    await wm.windowManager.show();
    await wm.windowManager.focus();
    onShown?.call();
  }

  /// Tracked here rather than asking the window package, whose answer can
  /// be out of date while the window is losing focus.
  bool _visible = true;

  Future<void> hide() async {
    if (!_visible) return;
    _visible = false;
    onHiding?.call();
    await wm.windowManager.hide();
  }

  Future<void> toggle() async {
    if (_visible && await wm.windowManager.isFocused()) {
      await hide();
    } else {
      await show();
    }
  }

  Future<void> quit() async {
    await hotKeyManager.unregisterAll();
    await tray.trayManager.destroy();
    await wm.windowManager.setPreventClose(false);
    await wm.windowManager.destroy();
  }

  // Window events -----------------------------------------------------------

  @override
  void onWindowClose() => hide(); // closing hides to the tray

  @override
  void onWindowBlur() {
    if (hideOnBlur) hide();
  }

  // Tray events -------------------------------------------------------------

  @override
  void onTrayIconMouseDown() => show();

  @override
  void onTrayIconRightMouseDown() => tray.trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(tray.MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        show();
      case 'quit':
        quit();
    }
  }
}
