import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:material_ui/material_ui.dart';

import '../app_info.dart';
import '../data/app_updates.dart';
import '../data/repository.dart';
import '../desktop/desktop_shell.dart';
import '../desktop/open_url.dart';
import '../settings/settings_controller.dart';
import 'theme.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.controller});

  final SettingsController controller;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
              children: [
                if (controller.isDesktop) ...[
                  const _Heading('Shortcut'),
                  _HotKeySection(controller: controller),
                  const _Heading('Window'),
                  _SwitchRow(
                    title: 'Hide when clicking away',
                    subtitle: 'Tome hides when another window gets focus, like a launcher.',
                    value: controller.hideOnBlur,
                    onChanged: controller.setHideOnBlur,
                  ),
                  _BackdropRow(controller: controller),
                  _OpacityRow(controller: controller),
                  if (controller.supportsStartWithWindows)
                    _SwitchRow(
                      title: 'Start with Windows',
                      subtitle: 'Starts quietly in the tray when you sign in, so the shortcut always works.',
                      value: controller.startsWithWindows,
                      onChanged: controller.setStartsWithWindows,
                    ),
                ],
                if (controller.isDesktop) ...[
                  const _Heading('Voice lines'),
                  _VoiceSection(controller: controller),
                ],
                const _Heading('Game data'),
                _DataSection(controller: controller),
                const _Heading('About'),
                const _AboutSection(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 8),
        child: Text(text.toUpperCase(), style: Theme.of(context).textTheme.labelSmall),
      );
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: TomeColors.surface,
          border: Border.all(color: TomeColors.border),
          borderRadius: BorderRadius.circular(10),
        ),
        child: child,
      );
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({required this.title, required this.subtitle, required this.value, required this.onChanged});

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => _Card(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
          const SizedBox(width: 16),
          Switch(value: value, onChanged: onChanged),
        ]),
      );
}

/// What shows behind the window: Mica, Acrylic or Clear.
class _BackdropRow extends StatelessWidget {
  const _BackdropRow({required this.controller});
  final SettingsController controller;

  static String _label(Backdrop b) => switch (b) {
        Backdrop.mica => 'Mica',
        Backdrop.acrylic => 'Acrylic',
        Backdrop.clear => 'Clear',
      };

  static String _explain(Backdrop b) => switch (b) {
        Backdrop.mica => 'Tinted by your desktop wallpaper. Other windows don\'t show through.',
        Backdrop.acrylic => 'Windows behind Tome show through, blurred.',
        Backdrop.clear => 'Windows behind Tome show through, sharp. The whole window fades, text included.',
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final chosen = controller.backdrop;
    final refused = controller.supportsBackdrop(chosen) && !controller.isTranslucent;
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Background', style: t.titleMedium),
        const SizedBox(height: 4),
        Text(
          refused ? 'Windows refused ${_label(chosen)}, so the window is solid.' : _explain(chosen),
          style: t.bodySmall,
        ),
        const SizedBox(height: 10),
        SegmentedButton<Backdrop>(
          showSelectedIcon: false,
          segments: [
            for (final b in Backdrop.values)
              ButtonSegment(
                value: b,
                label: Text(_label(b)),
                enabled: controller.supportsBackdrop(b),
                tooltip: controller.supportsBackdrop(b) ? null : 'Needs Windows 11 version 22H2 or later',
              ),
          ],
          selected: {chosen},
          onSelectionChanged: (s) => controller.setBackdrop(s.first),
        ),
      ]),
    );
  }
}

/// The opacity slider: the tint over Mica or Acrylic, or the whole window
/// with Clear. Previews live while dragging; saved when the drag ends.
class _OpacityRow extends StatelessWidget {
  const _OpacityRow({required this.controller});
  final SettingsController controller;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final active = controller.isTranslucent;
    final fades = controller.fadesWindow;
    // Clear can't go below the shell's minimum, or the popup would vanish.
    final min = fades ? DesktopShell.minClearOpacity : 0.0;
    final value = controller.backgroundOpacity.clamp(min, 1.0);
    final isDefault = (value - controller.defaultOpacity).abs() < 0.005;
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(fades ? 'Window opacity' : 'Background opacity', style: t.titleMedium)),
          if (active) ...[
            Text('${(value * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w600)),
            if (!isDefault)
              TextButton(
                onPressed: () => controller.setBackgroundOpacity(controller.defaultOpacity),
                child: const Text('Reset'),
              ),
          ],
        ]),
        const SizedBox(height: 4),
        Text(
          !active
              ? 'Only applies when a background above is in effect.'
              : fades
                  ? 'Lower lets more of what\'s behind show through; text fades too. ${(min * 100).round()}% at least.'
                  : 'Lower lets more of the background show through. 100% is solid.',
          style: t.bodySmall,
        ),
        Slider(
          value: value,
          min: min,
          divisions: ((1 - min) / 0.05).round(), // 5% steps
          label: '${(value * 100).round()}%',
          onChanged: active ? (v) => controller.setBackgroundOpacity(v, save: false) : null,
          onChangeEnd: active ? (v) => controller.setBackgroundOpacity(v) : null,
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------- Voice lines

/// Import from the installed Dota 2 (only when the user presses the button),
/// then on/off and volume.
class _VoiceSection extends StatefulWidget {
  const _VoiceSection({required this.controller});
  final SettingsController controller;

  @override
  State<_VoiceSection> createState() => _VoiceSectionState();
}

class _VoiceSectionState extends State<_VoiceSection> {
  String? _result;

  Future<void> _import() async {
    setState(() => _result = null);
    final error = await widget.controller.importVoiceLines();
    if (!mounted) return;
    final s = widget.controller.voiceStatus;
    setState(() => _result = error ?? 'Imported ${s.lines} lines for ${s.heroes} heroes.');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = widget.controller;
    final status = c.voiceStatus;
    final progress = c.voiceImportProgress;
    final busy = progress != null;
    return Column(children: [
      _Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Hero voice lines', style: t.titleMedium),
                const SizedBox(height: 4),
                Text(
                  status.imported
                      ? '${status.lines} lines for ${status.heroes} heroes, imported ${_formatDate(status.importedAt)}.'
                      : 'Not imported yet.',
                  style: t.bodySmall,
                ),
              ]),
            ),
            const SizedBox(width: 16),
            if (busy)
              const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            else
              OutlinedButton(
                onPressed: _import,
                child: Text(status.imported ? 'Re-import' : 'Import from Dota 2'),
              ),
          ]),
          const SizedBox(height: 10),
          Text(
            'Copies each hero\'s selection and ability lines from your Dota 2 install into Tome, '
            'including arcana and persona voices, mixed in (about 180 MB). Tome reads the game '
            'folder only while importing, never otherwise. Re-import after a patch for new heroes.',
            style: t.bodySmall,
          ),
          if (busy && progress.$2 > 0) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(value: progress.$1 / progress.$2),
          ],
          if (_result != null) ...[
            const SizedBox(height: 10),
            Text(_result!, style: const TextStyle(fontSize: 12.5, color: TomeColors.textMuted)),
          ],
        ]),
      ),
      _SwitchRow(
        title: 'Play voice lines',
        subtitle: 'A random line when you click a hero, or a line for the ability when you click one.',
        value: c.voiceEnabled,
        onChanged: c.setVoiceEnabled,
      ),
      _Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Volume', style: t.titleMedium)),
            Text('${(c.voiceVolume * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
          Slider(
            value: c.voiceVolume,
            divisions: 20,
            label: '${(c.voiceVolume * 100).round()}%',
            onChanged: c.voiceEnabled ? (v) => c.setVoiceVolume(v, save: false) : null,
            onChangeEnd: c.voiceEnabled ? (v) => c.setVoiceVolume(v) : null,
          ),
        ]),
      ),
    ]);
  }
}

// ------------------------------------------------------------------ Hotkey

class _HotKeySection extends StatefulWidget {
  const _HotKeySection({required this.controller});
  final SettingsController controller;

  @override
  State<_HotKeySection> createState() => _HotKeySectionState();
}

class _HotKeySectionState extends State<_HotKeySection> {
  bool _recording = false;
  bool _saving = false;
  String? _message;
  bool _messageIsError = false;

  /// Modifiers held so far, shown while recording ("Ctrl+Shift+…").
  String _preview = '';

  static final _modifierKeys = <PhysicalKeyboardKey>{
    PhysicalKeyboardKey.controlLeft, PhysicalKeyboardKey.controlRight,
    PhysicalKeyboardKey.shiftLeft, PhysicalKeyboardKey.shiftRight,
    PhysicalKeyboardKey.altLeft, PhysicalKeyboardKey.altRight,
    PhysicalKeyboardKey.metaLeft, PhysicalKeyboardKey.metaRight,
    PhysicalKeyboardKey.capsLock, PhysicalKeyboardKey.fn,
  };

  @override
  void dispose() {
    // Leaving the page mid-recording: put the current shortcut back.
    if (_recording) {
      _stopRecording();
      widget.controller.resumeHotKey();
    }
    super.dispose();
  }

  Future<void> _startRecording() async {
    await widget.controller.pauseHotKey();
    HardwareKeyboard.instance.addHandler(_onKey);
    setState(() {
      _recording = true;
      _preview = '';
      _message = null;
    });
  }

  void _stopRecording() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _recording = false;
  }

  Future<void> _cancel() async {
    _stopRecording();
    await widget.controller.resumeHotKey();
    if (mounted) setState(() {});
  }

  List<HotKeyModifier> _heldModifiers() {
    final pressed = HardwareKeyboard.instance.physicalKeysPressed;
    return [
      for (final m in const [HotKeyModifier.control, HotKeyModifier.alt, HotKeyModifier.shift, HotKeyModifier.meta])
        if (m.physicalKeys.any(pressed.contains)) m,
    ];
  }

  /// Returns true to swallow every key while recording.
  bool _onKey(KeyEvent event) {
    if (event is KeyUpEvent) {
      if (mounted) setState(() => _preview = _describeModifiers(_heldModifiers()));
      return true;
    }
    final key = event.physicalKey;
    final mods = _heldModifiers();

    if (key == PhysicalKeyboardKey.escape && mods.isEmpty) {
      _cancel();
      return true;
    }
    if (_modifierKeys.contains(key)) {
      setState(() => _preview = _describeModifiers(mods));
      return true;
    }
    // A shortcut needs a modifier, except the function keys F1–F24.
    final isFunctionKey = RegExp(r'^F\d{1,2}$').hasMatch(event.logicalKey.keyLabel);
    if (mods.isEmpty && !isFunctionKey) {
      setState(() {
        _message = 'Hold Ctrl, Alt, Shift or Win together with a key.';
        _messageIsError = true;
      });
      return true;
    }

    _stopRecording();
    _apply(HotKey(key: key, modifiers: mods, scope: HotKeyScope.system));
    return true;
  }

  String _describeModifiers(List<HotKeyModifier> mods) => [
        if (mods.contains(HotKeyModifier.control)) 'Ctrl',
        if (mods.contains(HotKeyModifier.alt)) 'Alt',
        if (mods.contains(HotKeyModifier.shift)) 'Shift',
        if (mods.contains(HotKeyModifier.meta)) 'Win',
      ].map((m) => '$m+').join();

  Future<void> _apply(HotKey hotKey) async {
    setState(() => _saving = true);
    final error = await widget.controller.changeHotKey(hotKey);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _message = error ?? 'Saved. Press ${widget.controller.hotKeyLabel} anywhere to open Tome.';
      _messageIsError = error != null;
    });
  }

  Future<void> _reset() async {
    setState(() => _saving = true);
    await widget.controller.resetHotKey();
    if (!mounted) return;
    setState(() {
      _saving = false;
      _message = 'Back to ${widget.controller.hotKeyLabel}.';
      _messageIsError = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final current = widget.controller.hotKeyLabel ?? '';
    final isDefault = current == DesktopShell.describeHotKey(DesktopShell.defaultHotKey);

    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Open Tome from anywhere', style: t.titleMedium),
        const SizedBox(height: 4),
        Text('Works in other apps and in game (windowed or borderless).', style: t.bodySmall),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: _recording
                ? Text(
                    _preview.isEmpty ? 'Press the new shortcut…  (Esc to cancel)' : '$_preview…',
                    style: const TextStyle(color: TomeColors.gold, fontWeight: FontWeight.w600),
                  )
                : _KeyCaps(label: current),
          ),
          if (_saving)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          else if (_recording)
            TextButton(onPressed: _cancel, child: const Text('Cancel'))
          else ...[
            if (!isDefault) TextButton(onPressed: _reset, child: const Text('Reset')),
            const SizedBox(width: 4),
            FilledButton(onPressed: _startRecording, child: const Text('Change')),
          ],
        ]),
        if (_message != null) ...[
          const SizedBox(height: 10),
          Text(
            _message!,
            style: TextStyle(
              fontSize: 12.5,
              color: _messageIsError ? TomeColors.accent : TomeColors.agility,
            ),
          ),
        ],
      ]),
    );
  }
}

/// "Ctrl" "Shift" "Space" drawn as keyboard keys.
class _KeyCaps extends StatelessWidget {
  const _KeyCaps({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final keys = label.isEmpty ? const <String>[] : label.split('+');
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final k in keys)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: TomeColors.surfaceHigh,
            borderRadius: BorderRadius.circular(6),
            border: const Border(
              top: BorderSide(color: TomeColors.border),
              left: BorderSide(color: TomeColors.border),
              right: BorderSide(color: TomeColors.border),
              bottom: BorderSide(color: TomeColors.border, width: 3),
            ),
          ),
          child: Text(k, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ),
    ]);
  }
}

// --------------------------------------------------------------- Game data

class _DataSection extends StatefulWidget {
  const _DataSection({required this.controller});
  final SettingsController controller;

  @override
  State<_DataSection> createState() => _DataSectionState();
}

class _DataSectionState extends State<_DataSection> {
  DataStatus? _status;
  bool _checking = false;
  String? _result;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final s = await widget.controller.dataStatus();
    if (mounted) setState(() => _status = s);
  }

  Future<void> _checkNow() async {
    final before = _status?.lastChecked;
    setState(() {
      _checking = true;
      _result = null;
    });
    final changed = await widget.controller.checkForUpdatesNow();
    final after = await widget.controller.dataStatus();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _status = after;
      if (changed) {
        _result = '${updatedMessage(after)}.';
      } else if (after.lastChecked != null && after.lastChecked != before) {
        _result = after.newerPatch == null ? 'Already up to date.' : 'No new data yet.';
      } else {
        _result = "Couldn't reach GitHub. Check your connection and try again.";
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final s = _status;
    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Heroes, items and abilities', style: t.titleMedium),
              const SizedBox(height: 4),
              Text(
                s == null
                    ? 'Loading…'
                    : '${s.patch != null ? 'Patch ${s.patch} · ' : ''}'
                        '${s.usingDownloaded ? 'Downloaded ${_formatDate(s.lastUpdated)}' : 'Bundled with Tome'}',
                style: t.bodySmall,
              ),
              Text('Last checked ${_formatDate(s?.lastChecked)}. Tome checks once a day.', style: t.bodySmall),
              if (s?.newerPatch case final newer?) ...[
                const SizedBox(height: 6),
                Text(
                  '$newer came out ${_formatDay(s!.newerPatchReleased)}. Hero stats come from Valve and are '
                  'up to date; abilities and items come from dotaconstants, which hasn\'t been updated for '
                  '$newer yet. Tome picks it up on its own when it is.',
                  style: const TextStyle(fontSize: 12.5, color: TomeColors.gold),
                ),
              ],
            ]),
          ),
          const SizedBox(width: 16),
          if (_checking)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          else
            OutlinedButton(onPressed: _checkNow, child: const Text('Check now')),
        ]),
        if (_result != null) ...[
          const SizedBox(height: 10),
          Text(_result!, style: const TextStyle(fontSize: 12.5, color: TomeColors.textMuted)),
        ],
      ]),
    );
  }
}

String _formatDay(DateTime? d) {
  if (d == null) return 'recently';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final local = d.toLocal();
  return 'on ${local.day} ${months[local.month - 1]}';
}

String _formatDate(DateTime? d) {
  if (d == null) return 'never';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final local = d.toLocal();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '${local.day} ${months[local.month - 1]} ${local.year}, $hh:$mm';
}

// ------------------------------------------------------------------- About

class _AboutSection extends StatelessWidget {
  const _AboutSection();

  static const _credits = [
    ('dotaconstants', 'https://github.com/odota/dotaconstants', 'heroes, items, abilities and talents (MIT license)'),
    ('OpenDota', 'https://www.opendota.com', 'pro matches, live games, drafts and scoreboards'),
    ("Valve's Dota 2 datafeed", 'https://www.dota2.com', 'hero stats and roles, patch notes, and the images'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget link(String label, String url) => InkWell(
          onTap: () => openUrl(url),
          child: Text(label, style: t.bodySmall?.copyWith(color: TomeColors.mana, decoration: TextDecoration.underline)),
        );

    return _Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Tome $appVersion', style: t.titleMedium)),
          link('Source on GitHub', 'https://github.com/$releasesRepo'),
        ]),
        const SizedBox(height: 6),
        Text('Instant search for Dota 2 heroes, items and abilities.', style: t.bodySmall),
        const SizedBox(height: 8),
        const _UpdateRow(),
        const SizedBox(height: 12),
        Text('Data and images', style: t.titleSmall),
        const SizedBox(height: 4),
        for (final (name, url, what) in _credits)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              link(name, url),
              Text(': $what', style: t.bodySmall),
            ]),
          ),
        const SizedBox(height: 12),
        Text(
          'Tome is a fan-made tool and is not affiliated with or endorsed by Valve. '
          'Dota 2 is a trademark of Valve Corporation. Tome never reads the running game; '
          'voice lines are copied from your own Dota 2 install only when you press Import.',
          style: t.bodySmall,
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => showLicensePage(context: context, applicationName: 'Tome', applicationVersion: appVersion),
            child: const Text('Open-source licenses'),
          ),
        ),
      ]),
    );
  }
}

/// "Tome 0.4.1 is out" with a link to its release, or that this is the
/// newest (as of the last daily check).
class _UpdateRow extends StatelessWidget {
  const _UpdateRow();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: AppUpdates.instance,
      builder: (context, _) {
        final newer = AppUpdates.instance.newer;
        if (newer == null) return Text('You have the newest version Tome knows of.', style: t.bodySmall);
        return Row(children: [
          const Icon(Icons.new_releases_outlined, size: 18, color: TomeColors.gold),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Tome ${newer.version} is out.',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: TomeColors.gold)),
          ),
          FilledButton(
            onPressed: () => openUrl(newer.url),
            child: const Text('Get it'),
          ),
        ]);
      },
    );
  }
}
