import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/piano_roll/piano_roll_screen_v2.dart';
import 'package:muzician/features/settings/settings_screen.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/guitar_sound.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/studio_host.dart';
import '../../support/writer_actions.dart';

ProviderContainer _container() {
  SharedPreferences.setMockInitialValues({});
  return ProviderContainer();
}

Future<Finder> _reveal(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.dragUntilVisible(
    finder,
    find.byType(ListView),
    const Offset(0, -80),
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  return finder;
}

void main() {
  setUpAll(loadAppFont);

  testWidgets('settings are grouped by what they are about', (tester) async {
    // Tall enough to build every group at once.
    useWindow(tester, const Size(390, 2600));
    final container = _container();
    addTearDown(container.dispose);
    await pumpStudio(tester, container, child: const SettingsScreen());

    double top(Finder finder) => tester.getTopLeft(finder).dy;
    final order = [
      top(find.text('Appearance')),
      top(find.byKey(const ValueKey('settings_theme_flowLime'))),
      top(find.text('Music')),
      top(find.byKey(const ValueKey('settings_note_spelling'))),
      top(find.byKey(const ValueKey('settings_harmony_piano'))),
      top(find.text('Sound')),
      top(find.byKey(const ValueKey('settings_note_volume'))),
      top(find.byKey(const ValueKey('settings_guitar_clean'))),
      top(find.byKey(const ValueKey('settings_metronome'))),
      top(find.text('Display')),
      top(find.byKey(const ValueKey('settings_skip_out_of_key'))),
      top(find.text('Data & feedback')),
      top(find.text('Data Recovery')),
    ];
    expect(order, [...order]..sort());
    expect(tester.takeException(), isNull);
  });

  testWidgets('each choice changes its own preference', (tester) async {
    useWindow(tester, const Size(390, 844));
    final container = _container();
    addTearDown(container.dispose);
    await pumpStudio(tester, container, child: const SettingsScreen());

    await tester.tap(await _reveal(tester, 'settings_harmony_piano'));
    await tester.tap(await _reveal(tester, 'settings_guitar_distorted'));
    await tester.tap(await _reveal(tester, 'settings_metronome'));
    await tester.tap(await _reveal(tester, 'settings_skip_out_of_key'));
    await tester.pumpAndSettle();
    final settings = container.read(settingsProvider);
    expect(
      settings.defaultNewProjectHarmonyInstrument,
      HarmonyLaneInstrument.piano,
    );
    expect(settings.guitarTone, GuitarTone.distorted);
    expect(settings.metronomeEnabled, isFalse);
    expect(settings.suppressOutOfKeyAlert, isTrue);
  });

  testWidgets('the metronome is one switch in Settings, Writer and Roll', (
    tester,
  ) async {
    useWindow(tester, const Size(1024, 768));
    final container = _container();
    addTearDown(container.dispose);
    container
        .read(songwriterProvider.notifier)
        .addSection(label: 'Verse', lengthBars: 4);

    // A new app each time: a sheet left open would cover the next screen.
    Future<void> show(Widget screen) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpStudio(tester, container, child: screen);
    }

    Future<bool> inSettings({bool toggle = false}) async {
      await show(const SettingsScreen());
      final tile = await _reveal(tester, 'settings_metronome');
      if (toggle) {
        await tester.tap(tile);
        await tester.pumpAndSettle();
      }
      return tester.widget<SwitchListTile>(tile).value;
    }

    Future<bool> inWriter({bool toggle = false}) async {
      await show(const SongwriterScreenSheet());
      if (toggle) await tapWriterMenu(tester, 'metronome');
      if (find
          .byKey(const Key('writerMenuTile_metronome'))
          .evaluate()
          .isEmpty) {
        await openWriterMenu(tester);
      }
      final tile = find.byKey(const Key('writerMenuTile_metronome'));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      return tester
          .widget<Switch>(
            find.descendant(of: tile, matching: find.byType(Switch)),
          )
          .value;
    }

    Future<bool> inRoll({bool toggle = false}) async {
      await show(const PianoRollScreenV2());
      await tester.tap(find.byTooltip('Roll setup'));
      await tester.pumpAndSettle();
      if (toggle) {
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
      }
      return tester.widget<Switch>(find.byType(Switch)).value;
    }

    expect(await inSettings(toggle: true), isFalse);
    expect(await inWriter(), isFalse);
    expect(await inRoll(), isFalse);

    expect(await inWriter(toggle: true), isTrue);
    expect(await inSettings(), isTrue);
    expect(await inRoll(), isTrue);

    expect(await inRoll(toggle: true), isFalse);
    expect(await inSettings(), isFalse);
    expect(await inWriter(), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits every window and text size', (tester) async {
    for (final size in const [
      Size(390, 844),
      Size(844, 390),
      Size(1024, 768),
      Size(320, 568),
    ]) {
      for (final scale in const [1.0, 1.5]) {
        final reason = '$size × $scale';
        useWindow(tester, size);
        final container = _container();
        await pumpStudio(
          tester,
          container,
          scale: scale,
          child: const SettingsScreen(),
        );
        expect(tester.takeException(), isNull, reason: reason);
        for (var i = 0; i < 12; i++) {
          await tester.drag(find.byType(ListView), const Offset(0, -300));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: reason);
        }
        expect(find.text('Settings are saved automatically'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      }
    }
  });
}
