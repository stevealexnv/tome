// Settings file, background choice and opacity. Run with: flutter test
import 'package:flutter_test/flutter_test.dart';
import 'package:tome/desktop/desktop_shell.dart' show Backdrop;
import 'package:tome/settings/settings_store.dart';
import 'package:tome/ui/theme.dart';

void main() {
  test('each background starts at its own default', () {
    const s = AppSettings();
    expect(s.opacityFor('mica'), 0.55);
    expect(s.opacityFor('acrylic'), 0.25);
    expect(s.opacityFor('clear'), 0.95);
    expect(s.backgroundOpacity, 0.55); // Mica is the default background
  });

  test('each background keeps its own opacity', () {
    var s = const AppSettings(backdrop: 'acrylic').withOpacity(0.4);
    s = s.copyWith(backdrop: 'clear').withOpacity(0.8);
    expect(s.opacityFor('acrylic'), 0.4);
    expect(s.opacityFor('clear'), 0.8);
    expect(s.opacityFor('mica'), 0.55); // untouched: still the default
    expect(s.copyWith(backdrop: 'acrylic').backgroundOpacity, 0.4);
  });

  test('opacities survive a save and load; untouched ones are not saved', () {
    final s = const AppSettings(backdrop: 'clear').withOpacity(0.7);
    final json = s.toJson();
    expect(json['opacity'], {'clear': 0.7});
    final loaded = AppSettings.fromJson(json);
    expect(loaded.backdrop, 'clear');
    expect(loaded.backgroundOpacity, 0.7);
    expect(loaded.opacityFor('acrylic'), 0.25);
  });

  test("the old single slider's value goes to the background saved with it", () {
    // Before the background choice: it was Mica's.
    final old = AppSettings.fromJson({'hideOnBlur': false, 'backgroundOpacity': 0.3});
    expect(old.opacityFor('mica'), 0.3);
    expect(old.opacityFor('acrylic'), 0.25);
    expect(old.hideOnBlur, isFalse);
    // Saved by a build that had the choice but one shared value.
    final clear = AppSettings.fromJson({'backdrop': 'clear', 'backgroundOpacity': 0.95});
    expect(clear.backgroundOpacity, 0.95);
    expect(clear.opacityFor('mica'), 0.55);
  });

  test('a hand-edited value out of range is clamped, junk is ignored', () {
    final s = AppSettings.fromJson({
      'opacity': {'mica': 7, 'acrylic': -1, 'clear': 'lots'},
    });
    expect(s.opacityFor('mica'), 1.0);
    expect(s.opacityFor('acrylic'), 0.0);
    expect(s.opacityFor('clear'), 0.95);
  });

  test('the backdrop choice survives a save and load; unknown names mean Mica', () {
    expect(AppSettings.fromJson(const AppSettings(backdrop: 'clear').toJson()).backdrop, 'clear');
    expect(AppSettings.fromJson({}).backdrop, 'mica');
    expect(Backdrop.fromName('acrylic'), Backdrop.acrylic);
    expect(Backdrop.fromName('glass'), Backdrop.mica);
    expect(Backdrop.fromName(null), Backdrop.mica);
  });

  test('copyWith keeps the other settings', () {
    final s = const AppSettings(hideOnBlur: false).withOpacity(0.8);
    expect(s.withOpacity(0.2).hideOnBlur, isFalse);
    expect(s.copyWith(hideOnBlur: true).backgroundOpacity, 0.8);
  });

  test('the theme uses the opacity only as a tint', () {
    expect(buildTomeTheme(translucent: true, backgroundOpacity: 0.3).scaffoldBackgroundColor.a, closeTo(0.3, 0.01));
    expect(buildTomeTheme(translucent: false, backgroundOpacity: 0.3).scaffoldBackgroundColor.a, 1.0);
  });
}
