import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Asked once, when Dota 2 is found and no voice lines are imported yet.
/// Pops true for Import, false (or null, on Esc) for Not now.
class VoiceImportPrompt extends StatelessWidget {
  const VoiceImportPrompt({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      backgroundColor: TomeColors.surface,
      title: const Text('Hear the heroes?'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            'Tome found Dota 2 on this PC. It can copy the heroes\' voice lines from it '
            '(about 180 MB, a few seconds), so clicking a hero or an ability plays a line.',
            style: t.bodyMedium,
          ),
          const SizedBox(height: 10),
          Text(
            'Tome reads the game folder only during this import. '
            'You can do it later in Settings → Voice lines.',
            style: t.bodySmall,
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Not now')),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Import')),
      ],
    );
  }
}
