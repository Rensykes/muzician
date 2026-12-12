/// Coach-tour steps for the Writer page.
library;

import 'package:flutter/widgets.dart';

import '../../ui/core/coach_overlay.dart';

/// The GlobalKeys the Writer sheet attaches to its tour targets.
class WriterCoachKeys {
  WriterCoachKeys();
  final header = GlobalKey();
  final body = GlobalKey();
  final addSection = GlobalKey();
}

/// The GlobalKeys one play-along surface (panel or full screen) attaches to
/// its tour targets. Separate instances per surface: on a phone the panel
/// stays mounted under the full-screen dialog, and a GlobalKey may only
/// have one widget at a time.
class PlayAlongCoachKeys {
  PlayAlongCoachKeys();
  final controls = GlobalKey();
  final close = GlobalKey();
}

/// Targets on the inline play-along panel (desktop/wide surfaces).
final playAlongPanelCoachKeys = PlayAlongCoachKeys();

/// Targets on the full-screen play-along view (phones, or manual full
/// screen on wide surfaces).
final playAlongFullScreenCoachKeys = PlayAlongCoachKeys();

/// Steps for the play-along tour shown on the first play-along opening.
/// The close step doubles as the mobile full-screen exit guidance.
List<CoachStep> playAlongCoachSteps(
  PlayAlongCoachKeys k, {
  required bool fullScreen,
}) => [
  CoachStep(
    key: k.controls,
    title: 'Practice controls',
    body:
        'Count-in clicks one bar before the next Play starts. Tempo and '
        'chord mute act live while playing — mute silences only the chord '
        'lanes (Harmony, Voicing, Guitar Strum), never the whole mix. '
        'Loop repeats the section being played.',
  ),
  CoachStep(
    key: k.close,
    title: fullScreen ? 'Close play along' : 'Leave play along',
    body: fullScreen
        ? 'On a phone, play along opens full screen in landscape '
              '(rotating your phone if needed). This X closes play along '
              'and stops playback. On wide screens play along stays a '
              'panel under the header, and its close keeps playback running.'
        : 'Close returns to the Writer; playback keeps playing. The '
              'full-screen button shows the same lane as large as the '
              'screen allows.',
  ),
];

List<CoachStep> writerCoachSteps(WriterCoachKeys k) => [
  CoachStep(
    key: k.header,
    title: 'Header',
    body:
        'Set the key and tempo, play the arrangement, and toggle the '
        'metronome. The ⋮ menu has save / load and structure editing.',
  ),
  CoachStep(
    key: k.body,
    title: 'Sections',
    body:
        'Tap a bar to drop a chord from the wheel. A section’s ⋮ menu adds '
        'drum lanes and sets repeats.',
  ),
  CoachStep(
    key: k.addSection,
    title: 'Build structure',
    body: 'Add sections to lay out the whole song, verse by chorus.',
  ),
  // Included so the manual help tour can point at play-along when its
  // panel is open; steps with unmounted targets are skipped.
  ...playAlongCoachSteps(playAlongPanelCoachKeys, fullScreen: false),
];
