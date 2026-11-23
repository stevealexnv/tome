// The one-time "Import voice lines?" prompt. Run with: flutter test
// Never looks for a real Dota 2: the finder is replaced.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tome/data/repository.dart';
import 'package:tome/desktop/desktop_shell.dart';
import 'package:tome/settings/settings_controller.dart';
import 'package:tome/settings/settings_store.dart';
import 'package:tome/ui/voice_prompt.dart';
import 'package:tome/voice/voice_player.dart';

void main() {
  SettingsController controller({
    AppSettings settings = const AppSettings(),
    String? dota = 'C:/Steam/steamapps/common/dota 2 beta/game/dota/pak01_dir.vpk',
    bool desktop = true,
  }) =>
      SettingsController(
        store: SettingsStore(),
        repository: DataRepository(),
        initial: settings,
        shell: desktop ? DesktopShell.instance : null,
        voice: VoicePlayer.instance, // nothing imported in tests
        heroKeys: () => {'axe'},
        findDota: () async => dota,
      );

  test('offered when Dota 2 is found and nothing is imported', () async {
    expect(await controller().shouldOfferVoiceImport(), isTrue);
  });

  test('not offered without Dota 2, or off desktop', () async {
    expect(await controller(dota: null).shouldOfferVoiceImport(), isFalse);
    expect(await controller(desktop: false).shouldOfferVoiceImport(), isFalse);
  });

  test('asked only once, whatever the answer', () async {
    final c = controller();
    await c.markVoicePromptShown();
    expect(await c.shouldOfferVoiceImport(), isFalse);
    expect(await controller(settings: const AppSettings(voicePromptShown: true)).shouldOfferVoiceImport(), isFalse);
  });

  test('"asked" survives a save and load', () {
    expect(AppSettings.fromJson(const AppSettings(voicePromptShown: true).toJson()).voicePromptShown, isTrue);
    expect(AppSettings.fromJson({}).voicePromptShown, isFalse);
  });

  Future<bool?> answer(WidgetTester tester, String button) async {
    bool? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showDialog<bool>(
            context: context,
            builder: (_) => const VoiceImportPrompt(),
          ),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Hear the heroes?'), findsOneWidget);
    await tester.tap(find.text(button));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('Import answers yes', (tester) async {
    expect(await answer(tester, 'Import'), isTrue);
  });

  testWidgets('Not now answers no', (tester) async {
    expect(await answer(tester, 'Not now'), isFalse);
  });
}
