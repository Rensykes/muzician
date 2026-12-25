/// The app's Settings screen: appearance, recovery, feedback and defaults.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/app_theme_variant.dart';
import '../../models/harmony_lane_instrument.dart';
import '../../store/settings_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/feedback_sheet.dart';
import '../../utils/feedback_diagnostics.dart' show isFeedbackAvailable;
import '../../utils/note_utils.dart' show NoteSpelling;
import '../save_system/data_recovery_panel.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return _GradientScaffold(
      title: 'Settings',
      subtitle: 'Personalise your experience',
      children: [
        _SettingsGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Appearance',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final variant in AppThemeVariant.values)
                ListTile(
                  key: ValueKey('settings_theme_${variant.name}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(switch (variant) {
                    AppThemeVariant.flowMint => 'Studio Flow · Mint',
                    AppThemeVariant.flowLime => 'Studio Flow · Lime',
                  }),
                  subtitle: Text(switch (variant) {
                    AppThemeVariant.flowMint =>
                      'Petrol surfaces with mint and amber accents',
                    AppThemeVariant.flowLime =>
                      'Black surfaces with lime and peach accents',
                  }),
                  trailing: Icon(
                    settings.themeVariant == variant
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: settings.themeVariant == variant
                        ? StudioPalette.of(context).sky
                        : StudioPalette.of(context).textMuted,
                  ),
                  selected: settings.themeVariant == variant,
                  onTap: () => notifier.setThemeVariant(variant),
                ),
            ],
          ),
        ),
        const DataRecoveryPanel(),
        if (isFeedbackAvailable)
          const _SettingsGroup(child: FeedbackSettingsTile()),
        _SettingsGroup(
          child: SwitchListTile.adaptive(
            key: const ValueKey('settings_note_spelling'),
            contentPadding: EdgeInsets.zero,
            secondary: Icon(
              Icons.music_note,
              color: StudioPalette.of(context).sky,
            ),
            title: const Text('Prefer flat note names'),
            subtitle: const Text('Show Eb instead of D# in musical labels.'),
            value: settings.noteSpelling == NoteSpelling.flats,
            onChanged: (useFlats) => notifier.setNoteSpelling(
              useFlats ? NoteSpelling.flats : NoteSpelling.sharps,
            ),
          ),
        ),
        _SettingsGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.queue_music,
                    color: StudioPalette.of(context).sky,
                    size: 18,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Default Harmony instrument for new projects',
                      style: TextStyle(
                        color: StudioPalette.of(context).textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (final instrument in HarmonyLaneInstrument.values)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    instrument == HarmonyLaneInstrument.fretboard
                        ? Icons.music_note
                        : Icons.piano,
                    color: StudioPalette.of(context).sky,
                  ),
                  title: Text(
                    instrument == HarmonyLaneInstrument.fretboard
                        ? 'Fretboard'
                        : 'Piano',
                  ),
                  trailing:
                      settings.defaultNewProjectHarmonyInstrument == instrument
                      ? Icon(
                          Icons.check_circle,
                          color: StudioPalette.of(context).sky,
                        )
                      : const Icon(Icons.circle_outlined),
                  onTap: () => notifier.setDefaultNewProjectHarmonyInstrument(
                    instrument,
                  ),
                ),
              Text(
                'This choice is copied to new projects. Existing projects keep their current instrument.',
                style: TextStyle(
                  color: StudioPalette.of(context).textMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        _SettingsGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.volume_up_outlined,
                    color: StudioPalette.of(context).sky,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Note Preview Volume',
                      style: TextStyle(
                        color: StudioPalette.of(context).textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(
                    Icons.volume_mute,
                    size: 16,
                    color: StudioPalette.of(context).textMuted,
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: StudioPalette.of(context).sky,
                        inactiveTrackColor: StudioPalette.of(context).sky
                            .withValues(alpha: 0.15),
                        thumbColor: StudioPalette.of(context).sky,
                        overlayColor: StudioPalette.of(context).sky
                            .withValues(alpha: 0.12),
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 7,
                        ),
                      ),
                      child: Slider(
                        value: settings.noteVolume,
                        min: 0,
                        max: 1,
                        divisions: 20,
                        onChanged: (v) => notifier.setNoteVolume(v),
                      ),
                    ),
                  ),
                  Icon(
                    Icons.volume_up,
                    size: 16,
                    color: StudioPalette.of(context).textMuted,
                  ),
                ],
              ),
              Text(
                '${(settings.noteVolume * 100).round()} %',
                style: TextStyle(
                  color: StudioPalette.of(context).textMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        _SettingsGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.music_note,
                    color: StudioPalette.of(context).sky,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Scale Highlight',
                    style: TextStyle(
                      color: StudioPalette.of(context).textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              GestureDetector(
                onTap: () => notifier.setSuppressOutOfKeyAlert(
                  !settings.suppressOutOfKeyAlert,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        color: settings.suppressOutOfKeyAlert
                            ? StudioPalette.of(context).sky
                                  .withValues(alpha: 0.2)
                            : (StudioPalette.of(context).isStudio
                                  ? StudioPalette.of(context).glassBg
                                  : Colors.white.withValues(alpha: 0.04)),
                        border: Border.all(
                          color: settings.suppressOutOfKeyAlert
                              ? StudioPalette.of(context).sky
                              : StudioPalette.of(context).textMuted,
                          width: 1,
                        ),
                      ),
                      child: settings.suppressOutOfKeyAlert
                          ? Icon(
                              Icons.check,
                              size: 12,
                              color: StudioPalette.of(context).sky,
                            )
                          : null,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Skip out-of-key warning',
                        style: TextStyle(
                          color: StudioPalette.of(context).textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'When enabled, adding a note outside the highlighted scale clears the highlight silently.',
                style: TextStyle(
                  color: StudioPalette.of(context).textMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            children: [
              Text(
                'Muzician',
                style: TextStyle(
                  color: StudioPalette.of(context).textMuted,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Settings are saved automatically',
                style: TextStyle(
                  color: StudioPalette.of(context).textMuted
                      .withValues(alpha: 0.6),
                  fontSize: 11,
                ),
              ),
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

class _SettingsGroup extends StatelessWidget {
  final Widget child;

  const _SettingsGroup({required this.child});

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: child,
        ),
        Divider(
          height: 1,
          thickness: 1,
          color: palette.glassBorder.withValues(alpha: 0.55),
          indent: 24,
          endIndent: 24,
        ),
      ],
    );
  }
}
