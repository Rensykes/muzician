/// Takes the whole Piano Roll, or a saved one, to a Notes track of the Writer.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/piano_roll.dart';
import '../../models/save_system.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/pattern_bridge_rules.dart';
import '../../schema/rules/roll_handoff_rules.dart';
import '../../schema/rules/save_system_rules.dart' show generateId;
import '../../schema/rules/writer_handoff_rules.dart';
import '../../store/piano_roll_store.dart';
import '../../store/songwriter_store.dart';
import '../instrument_shared/writer_handoff.dart';
import '../songwriter/add_to_writer_sheet.dart';
import '../songwriter/songwriter_sound_sheet.dart' show melodySoundNames;

/// Opens Add to Writer for the notes on the Roll, or for [reuseSave] when one
/// is given. The Roll itself is never changed. [onAdded] runs after an
/// addition, before the notice.
Future<void> startRollHandoff({
  required BuildContext context,
  required WidgetRef ref,
  VoidCallback? onAdded,
  SaveEntry? reuseSave,
}) {
  final snapshot = reuseSave?.snapshot;
  final live = ref.read(pianoRollProvider);
  final roll = snapshot is PianoRollSnapshot
      ? rollFromSnapshot(snapshot)
      : live;
  return offerToWriter(
    context: context,
    ref: ref,
    onAdded: onAdded,
    sources: [
      if (rollPhraseProblem(roll) == null) _source(ref, roll, save: reuseSave),
    ],
  );
}

/// Whether [save] is a whole roll with a phrase the Writer can take.
bool isWriterRoll(SaveEntry save) => switch (save.snapshot) {
  final PianoRollSnapshot snapshot =>
    rollPhraseProblem(rollFromSnapshot(snapshot)) == null,
  _ => false,
};

/// The whole roll in [save], which [isWriterRoll] accepts.
WriterSource savedRollSource(WidgetRef ref, SaveEntry save) => _source(
  ref,
  rollFromSnapshot(save.snapshot as PianoRollSnapshot),
  save: save,
);

WriterSource _source(WidgetRef ref, PianoRollState roll, {SaveEntry? save}) {
  final bars = rollPhraseBars(roll);
  final count = roll.notes.length;
  final sound = melodySoundForRoll(roll.sound);

  String? problem(PianoRollState live, SongwriterProjectSnapshot song) {
    // Opening a project from the sheet gives the Roll its meter.
    if (save == null && !sameRollPhrase(roll, live)) {
      return 'The Roll changed. Close this and add the phrase again.';
    }
    final own = roll.config.timeSignature;
    final config = song.config;
    if (own.beatsPerMeasure == config.beatsPerBar &&
        own.beatUnit == config.beatUnit) {
      return null;
    }
    return 'This phrase is in '
        '${meterLabel(own.beatsPerMeasure, own.beatUnit)} and the song in '
        '${meterLabel(config.beatsPerBar, config.beatUnit)}. '
        'Its bars would not line up.';
  }

  return WriterSource(
    label:
        save?.name ??
        '$bars ${bars == 1 ? 'bar' : 'bars'} · '
            '$count ${count == 1 ? 'note' : 'notes'}',
    initialName: save == null ? 'Roll phrase' : null,
    laneKind: SongLaneKind.melody,
    melodySound: sound ?? MelodyLaneSound.piano,
    spanBars: bars,
    canStartTrack: true,
    problem: (ref, song) => problem(ref.watch(pianoRollProvider), song),
    trackNote: (lane) {
      if (lane == null) {
        return sound == null
            ? 'Writer has no ${roll.sound.label} sound: '
                  'the new track plays Piano.'
            : null;
      }
      final own = lane.melodySound;
      return own == null || own == sound
          ? null
          : 'This track plays ${melodySoundNames[own]}, '
                'not ${roll.sound.label}.';
    },
    add: (placement, name) =>
        problem(ref.read(pianoRollProvider), ref.read(songwriterProvider)) ??
        _addPhrase(
          ref.read(songwriterProvider.notifier),
          placement,
          roll,
          name: name ?? save!.name,
          bars: bars,
          sound: sound ?? MelodyLaneSound.piano,
          read: () => ref.read(songwriterProvider),
        ),
  );
}

const _taken = 'Those Writer bars are no longer free. Choose others.';

/// Adds [roll] as a melody of its own, with the track and the section it needs,
/// in one undo step.
String? _addPhrase(
  SongwriterNotifier notifier,
  WriterPlacement placement,
  PianoRollState roll, {
  required String name,
  required int bars,
  required MelodyLaneSound sound,
  required SongwriterProjectSnapshot Function() read,
}) {
  SongLane? laneOf(String sectionId, String laneId) => read().sections
      .where((section) => section.id == sectionId)
      .expand((section) => section.lanes)
      .where((lane) => lane.id == laneId)
      .firstOrNull;

  // Checked before anything is written: the store drops a block that does not
  // fit without a word, and would keep the track and the melody made for it.
  if (placement.sectionId case final sectionId?) {
    final section = read().sections
        .where((section) => section.id == sectionId)
        .firstOrNull;
    final lane = placement.laneId == null
        ? null
        : laneOf(sectionId, placement.laneId!);
    if (section == null ||
        (placement.laneId != null && lane == null) ||
        !canPlaceAt(section, lane, placement.startBar, spanBars: bars)) {
      return _taken;
    }
  }

  return notifier.runHistoryGroup(() {
    final sectionId = placement.sectionId ?? generateId();
    if (placement.sectionId == null) {
      notifier.addSection(id: sectionId, lengthBars: newSectionBarsFor(bars));
    }
    var laneId = placement.laneId;
    if (laneId == null) {
      laneId = notifier.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.melody,
        newTrack: true,
      );
      notifier.setMelodyLaneSound(
        sectionId: sectionId,
        laneId: laneId,
        sound: sound,
      );
    }
    final patternId = notifier.addMelodyPattern(name: name);
    notifier
      ..updateMelodyPattern(
        notePatternFromPianoRollState(
          roll,
          patternId: patternId,
          patternName: name,
          minimumLengthTicks: 0,
        ),
      )
      ..addMelodyBlock(
        sectionId: sectionId,
        laneId: laneId,
        patternId: patternId,
        startBar: placement.startBar,
        spanBars: bars,
      );
    final added =
        laneOf(
          sectionId,
          laneId,
        )?.blocks.any((block) => block.patternId == patternId) ??
        false;
    // Every write is ignored while the Writer finishes saving.
    return added ? null : 'The Writer is still saving. Try again in a moment.';
  });
}
