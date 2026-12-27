import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/songwriter_header.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/studio_host.dart';
import '../../support/writer_actions.dart';

void main() {
  setUpAll(loadAppFont);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// A project with a long name and a song of [sections] sections.
  ProviderContainer makeContainer({int sections = 1}) {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final saves = container.read(saveSystemProvider.notifier);
    saves.selectProject(
      saves.createProject(
        'A long project name that has to be cut',
        const ProjectConfig(),
      )!,
    );
    final writer = container.read(songwriterProvider.notifier);
    for (var i = 0; i < sections; i++) {
      writer.addSection(label: 'Part $i', lengthBars: 4);
    }
    // The widest key label on a phone, and a three-digit tempo.
    writer
      ..setKey(10, 'major')
      ..setTempo(159);
    return container;
  }

  for (final variant in AppThemeVariant.values) {
    for (final size in const [
      Size(320, 844),
      Size(360, 800),
      Size(390, 844),
      Size(844, 390),
      Size(1024, 768),
      Size(1280, 800),
    ]) {
      for (final scale in [1.0, 1.5]) {
        testWidgets('header fits $size x$scale ${variant.name}', (
          tester,
        ) async {
          useWindow(tester, size);
          final container = makeContainer();
          await container
              .read(settingsProvider.notifier)
              .setThemeVariant(variant);
          await pumpStudio(
            tester,
            container,
            scale: scale,
            child: const SongwriterHeader(),
          );
          expect(tester.takeException(), isNull);

          for (final key in [
            'writerProjectPicker',
            'writerVersionStatus',
            'writerUndoButton',
            'writerMenuButton',
            'songwriterPlay',
            'writerTempo',
            'writerMeter',
            'songwriterPlayAlong',
            // Redo is one tap away from 360 pixels.
            if (size.width >= 360) ...['writerRedoButton', 'writerKey'],
          ]) {
            final target = tester.getRect(find.byKey(Key(key)));
            expect(target.left, greaterThanOrEqualTo(0), reason: key);
            expect(target.right, lessThanOrEqualTo(size.width), reason: key);
            expect(target.width, greaterThanOrEqualTo(44), reason: key);
            expect(target.height, greaterThanOrEqualTo(44), reason: key);
          }
          if (size.width >= 360) {
            final keyLabel = tester.renderObject<RenderParagraph>(
              find.descendant(
                of: find.byKey(const Key('writerKey')),
                matching: find.byType(RichText),
              ),
            );
            expect(keyLabel.didExceedMaxLines, isFalse);
          }
        });
      }
    }
  }

  testWidgets('Undo and Redo are buttons that the keyboard reaches', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final container = makeContainer(sections: 0);
    final writer = container.read(songwriterProvider.notifier);
    writer.addSection(label: 'Bridge', lengthBars: 4);
    List<String?> labels() => [
      for (final section in container.read(songwriterProvider).sections)
        section.label,
    ];
    await pumpStudio(tester, container, child: const SongwriterHeader());

    Future<void> press(String key, LogicalKeyboardKey with_) async {
      final button = find.byKey(Key(key));
      tester.binding.focusManager.primaryFocus?.unfocus();
      for (var attempt = 0; attempt < 20; attempt++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focused =
            tester.binding.focusManager.primaryFocus?.context?.widget;
        if (focused != null &&
            find
                .descendant(of: button, matching: find.byWidget(focused))
                .evaluate()
                .isNotEmpty) {
          await tester.sendKeyEvent(with_);
          await tester.pumpAndSettle();
          return;
        }
      }
      fail('$key was never focused');
    }

    IconButton button(String key) => tester.widget<IconButton>(
      find.descendant(
        of: find.byKey(Key(key)),
        matching: find.byType(IconButton),
      ),
    );

    expect(button('writerRedoButton').onPressed, isNull);
    await press('writerUndoButton', LogicalKeyboardKey.enter);
    expect(labels(), isEmpty);

    // The last section is gone, but Redo must stay in reach.
    expect(button('writerRedoButton').onPressed, isNotNull);
    await press('writerRedoButton', LogicalKeyboardKey.space);
    expect(labels(), ['Bridge']);
    expect(button('writerRedoButton').onPressed, isNull);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('under 360 pixels Redo is in the menu', (tester) async {
    useWindow(tester, const Size(320, 844));
    final container = makeContainer(sections: 2);
    final writer = container.read(songwriterProvider.notifier);
    await pumpStudio(tester, container, child: const SongwriterHeader());
    expect(find.byKey(const Key('writerRedoButton')), findsNothing);

    await openWriterMenu(tester);
    expect(find.text('Nothing to redo'), findsOneWidget);
    await closeSheet(tester);

    writer.undo();
    await tester.pumpAndSettle();
    expect(writer.canRedo, isTrue);
    await tapWriterMenu(tester, 'redo');
    expect(writer.canRedo, isFalse);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('the menu repeats no button of the header except Versions', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final container = makeContainer(sections: 2);
    final calls = <String>[];
    await pumpStudio(
      tester,
      container,
      child: SongwriterHeader(
        onSaveVersion: () => calls.add('save'),
        onOpenVersions: () => calls.add('versions'),
        onReorderSections: () => calls.add('reorder'),
        onStartTour: () => calls.add('tour'),
      ),
    );

    await openWriterMenu(tester);
    // The name is the header's title and the title of the sheet.
    expect(find.text('A long project name that has to be cut'), findsWidgets);
    expect(find.text('159 BPM · 4/4 · A# major'), findsOneWidget);
    final entries = [
      for (final element
          in find
              .byWidgetPredicate(
                (widget) =>
                    widget.key is ValueKey<String> &&
                    (widget.key! as ValueKey<String>).value.startsWith(
                      'writerMenuTile_',
                    ),
              )
              .evaluate())
        ((element.widget.key!) as ValueKey<String>).value.substring(15),
    ];
    expect(entries, [
      'save_version',
      'versions',
      'mixer',
      'project_settings',
      'reorder_sections',
      'collapse_sections',
      'metronome',
      'tour',
    ]);
    await closeSheet(tester);

    for (final entry in ['save_version', 'reorder_sections', 'tour']) {
      await tapWriterMenu(tester, entry);
    }
    await tester.tap(find.byKey(const Key('writerVersionStatus')));
    expect(calls, ['save', 'reorder', 'tour', 'versions']);
  });

  testWidgets('Reorder sections says why one section is not enough', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    await pumpStudio(tester, makeContainer(), child: const SongwriterHeader());
    await openWriterMenu(tester);
    expect(find.text('Needs 2 sections or more'), findsOneWidget);
  });

  testWidgets('an empty song shows neither history nor transport', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await pumpStudio(tester, container, child: const SongwriterHeader());
    expect(find.text('New song'), findsOneWidget);
    expect(find.byKey(const Key('writerUndoButton')), findsNothing);
    expect(find.byKey(const Key('writerVersionStatus')), findsNothing);
    expect(find.byKey(const Key('songwriterPlay')), findsNothing);
    expect(find.byKey(const Key('writerMenuButton')), findsOneWidget);
  });
}
