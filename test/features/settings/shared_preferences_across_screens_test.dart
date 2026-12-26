import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/songwriter_melody_pattern_editor.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/utils/note_utils.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/studio_host.dart';

void main() {
  testWidgets('Roll setup inside a Writer melody changes the app\'s metronome '
      'and keeps every other preference', (tester) async {
    useWindow(tester, const Size(1024, 768));
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final settings = container.read(settingsProvider.notifier);
    await settings.setThemeVariant(AppThemeVariant.flowLime);
    await settings.setNoteSpelling(NoteSpelling.flats);
    final id = container
        .read(songwriterProvider.notifier)
        .addMelodyPattern(name: 'Tune', lengthTicks: 16);
    await pumpStudio(
      tester,
      container,
      child: Builder(
        builder: (context) => TextButton(
          onPressed: () => showSongwriterMelodyPatternEditor(
            context: context,
            patternId: id,
          ),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Roll setup'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final stored = jsonDecode(prefs.getString(settingsStorageKey)!) as Map;
    expect(stored['themeVariant'], AppThemeVariant.flowLime.name);
    expect(stored['noteSpelling'], NoteSpelling.flats.name);
    expect(stored['metronomeEnabled'], isFalse);
    expect(container.read(settingsProvider).metronomeEnabled, isFalse);

    // The other way round, the open sheet follows the app.
    await settings.setMetronomeEnabled(true);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(tester.takeException(), isNull);
  });
}
