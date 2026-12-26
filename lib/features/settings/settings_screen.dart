/// The app's Settings screen: appearance, music, sound, display, data and
/// feedback. Everything here belongs to the device, not to a project.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/app_theme_variant.dart';
import '../../models/guitar_sound.dart';
import '../../models/harmony_lane_instrument.dart';
import '../../store/settings_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/feedback_sheet.dart';
import '../../utils/feedback_diagnostics.dart' show isFeedbackAvailable;
import '../../utils/note_utils.dart' show NoteSpelling;
import '../save_system/data_recovery_panel.dart';
import '../songwriter/songwriter_sound_sheet.dart' show guitarToneNames;

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final note = TextStyle(color: palette.textMuted, fontSize: 12, height: 1.4);

    return _GradientScaffold(
      title: 'Settings',
      subtitle: 'Personalise your experience',
      children: [
        _SettingsGroup(
          title: 'Appearance',
          children: [
            for (final variant in AppThemeVariant.values)
              _Choice(
                key: ValueKey('settings_theme_${variant.name}'),
                title: switch (variant) {
                  AppThemeVariant.flowMint => 'Studio Flow · Mint',
                  AppThemeVariant.flowLime => 'Studio Flow · Lime',
                },
                subtitle: switch (variant) {
                  AppThemeVariant.flowMint =>
                    'Petrol surfaces with mint and amber accents',
                  AppThemeVariant.flowLime =>
                    'Black surfaces with lime and peach accents',
                },
                selected: settings.themeVariant == variant,
                onTap: () => notifier.setThemeVariant(variant),
              ),
          ],
        ),
        _SettingsGroup(
          title: 'Music',
          children: [
            SwitchListTile.adaptive(
              key: const ValueKey('settings_note_spelling'),
              contentPadding: EdgeInsets.zero,
              secondary: Icon(Icons.music_note_outlined, color: palette.sky),
              title: const Text('Prefer flat note names'),
              subtitle: const Text('Show Eb instead of D# in musical labels.'),
              value: settings.noteSpelling == NoteSpelling.flats,
              onChanged: (useFlats) => notifier.setNoteSpelling(
                useFlats ? NoteSpelling.flats : NoteSpelling.sharps,
              ),
            ),
            const _SettingName('Default Harmony instrument for new projects'),
            for (final instrument in HarmonyLaneInstrument.values)
              _Choice(
                key: ValueKey('settings_harmony_${instrument.name}'),
                icon: instrument == HarmonyLaneInstrument.fretboard
                    ? Icons.grid_on_rounded
                    : Icons.piano_outlined,
                title: instrument == HarmonyLaneInstrument.fretboard
                    ? 'Fretboard'
                    : 'Piano',
                selected:
                    settings.defaultNewProjectHarmonyInstrument == instrument,
                onTap: () =>
                    notifier.setDefaultNewProjectHarmonyInstrument(instrument),
              ),
            Text(
              'This choice is copied to new projects. Existing projects keep '
              'their current instrument.',
              style: note,
            ),
          ],
        ),
        _SettingsGroup(
          title: 'Sound',
          children: [
            _SettingName(
              'Note Preview Volume',
              value: '${(settings.noteVolume * 100).round()} %',
            ),
            Row(
              children: [
                Icon(Icons.volume_mute, size: 18, color: palette.textMuted),
                Expanded(
                  child: Slider(
                    key: const ValueKey('settings_note_volume'),
                    value: settings.noteVolume,
                    divisions: 20,
                    semanticFormatterCallback: (value) =>
                        'Note preview volume ${(value * 100).round()} %',
                    onChanged: notifier.setNoteVolume,
                  ),
                ),
                Icon(Icons.volume_up, size: 18, color: palette.textMuted),
              ],
            ),
            const _SettingName('Default guitar sound'),
            for (final tone in GuitarTone.values)
              _Choice(
                key: ValueKey('settings_guitar_${tone.name}'),
                title: guitarToneNames[tone]!,
                selected: settings.guitarTone == tone,
                onTap: () => notifier.setGuitarTone(tone),
              ),
            Text(
              'For the Fretboard, for new Writer tracks and for those without a '
              'sound of their own.',
              style: note,
            ),
            const SizedBox(height: 8),
            SwitchListTile.adaptive(
              key: const ValueKey('settings_metronome'),
              contentPadding: EdgeInsets.zero,
              secondary: Icon(Icons.timer_outlined, color: palette.sky),
              title: const Text('Metronome'),
              subtitle: const Text(
                'A click on every beat while the Writer or the Piano Roll '
                'plays.',
              ),
              value: settings.metronomeEnabled,
              onChanged: notifier.setMetronomeEnabled,
            ),
          ],
        ),
        _SettingsGroup(
          title: 'Display',
          children: [
            SwitchListTile.adaptive(
              key: const ValueKey('settings_skip_out_of_key'),
              contentPadding: EdgeInsets.zero,
              secondary: Icon(Icons.stacked_line_chart, color: palette.sky),
              title: const Text('Skip out-of-key warning'),
              subtitle: const Text(
                'Adding a note outside the highlighted scale clears the scale '
                'highlight without asking.',
              ),
              value: settings.suppressOutOfKeyAlert,
              onChanged: notifier.setSuppressOutOfKeyAlert,
            ),
          ],
        ),
        _SettingsGroup(
          title: 'Data & feedback',
          children: [
            const DataRecoveryPanel(),
            if (isFeedbackAvailable) const FeedbackSettingsTile(),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            children: [
              Text(
                'Muzician',
                style: TextStyle(
                  color: palette.textMuted,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text('Settings are saved automatically', style: note),
            ],
          ),
        ),
      ],
    );
  }
}

class _GradientScaffold extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Widget> children;

  const _GradientScaffold({
    required this.title,
    required this.subtitle,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: StudioPalette.of(context).gradientColors,
          stops: [0, 0.3, 0.7, 1],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(top: 16, bottom: 100),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            color: StudioPalette.of(context).textPrimary,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 14,
                            color: StudioPalette.of(context).textMuted,
                            letterSpacing: 1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Settings that belong together, under their [title].
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        const SizedBox(height: 4),
        ...children,
        const SizedBox(height: 16),
        Divider(
          height: 1,
          thickness: 1,
          color: StudioPalette.of(context).glassBorder.withValues(alpha: 0.55),
        ),
      ],
    ),
  );
}

/// Names a setting made of several controls, with its [value] at the end.
class _SettingName extends StatelessWidget {
  const _SettingName(this.name, {this.value});

  final String name;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              name,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (value != null)
            Text(
              value!,
              style: TextStyle(color: palette.textMuted, fontSize: 13),
            ),
        ],
      ),
    );
  }
}

/// One value of a setting that keeps exactly one.
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: icon == null ? null : Icon(icon, color: palette.sky),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_off,
        color: selected ? palette.sky : palette.textMuted,
      ),
      selected: selected,
      onTap: onTap,
    );
  }
}
