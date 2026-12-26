import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/theme/studio_theme.dart';
import 'package:muzician/ui/action_sheet.dart';

import '../support/studio_host.dart';

Future<void> _open(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
  AppThemeVariant variant = AppThemeVariant.flowMint,
  String title = 'Verse',
  String? subtitle,
  List<SheetAction> primary = const [],
  Widget Function(void Function(VoidCallback) run)? detail,
  List<SheetActionGroup> groups = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    StudioThemeSource(
      variant: variant,
      child: MaterialApp(
        theme: StudioTheme.data(variant),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showActionSheet(
                context: context,
                title: title,
                subtitle: subtitle,
                primary: primary,
                detail: detail,
                groups: groups,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

SheetAction _row(
  String label, {
  VoidCallback? onTap,
  IconData? icon = Icons.edit_outlined,
  String? value,
  String? note,
  bool? selected,
  String? disabledReason,
  bool destructive = false,
}) => SheetAction(
  key: Key(label),
  label: label,
  icon: icon,
  value: value,
  note: note,
  selected: selected,
  disabledReason: disabledReason,
  destructive: destructive,
  onTap: onTap ?? () {},
);

/// The labels in [labels] from top to bottom as drawn.
List<String> _drawnOrder(WidgetTester tester, List<String> labels) =>
    [...labels]..sort(
      (a, b) => tester
          .getTopLeft(find.text(a))
          .dy
          .compareTo(tester.getTopLeft(find.text(b)).dy),
    );

void main() {
  setUpAll(loadAppFont);

  testWidgets('draws subtitle, buttons, detail, then the groups in order', (
    tester,
  ) async {
    await _open(
      tester,
      subtitle: '8 bars',
      primary: [_row('Play from here')],
      detail: (_) => const Text('Detail'),
      groups: [
        SheetActionGroup([_row('Rename…')]),
        SheetActionGroup([
          _row('Move up'),
          _row('Move down'),
        ], title: 'Arrange'),
      ],
    );

    const order = [
      'Verse',
      '8 bars',
      'Play from here',
      'Detail',
      'Rename…',
      'Arrange',
      'Move up',
      'Move down',
    ];
    expect(_drawnOrder(tester, order.reversed.toList()), order);
    expect(find.byType(OutlinedButton), findsOneWidget);
    expect(find.byType(Divider), findsOneWidget);
  });

  testWidgets('a row, a button and the detail close the sheet, then run', (
    tester,
  ) async {
    for (final label in ['Rename…', 'Play', 'Detail']) {
      final ran = <String>[];
      await _open(
        tester,
        primary: [_row('Play', onTap: () => ran.add('Play'))],
        detail: (run) => TextButton(
          onPressed: () => run(() => ran.add('Detail')),
          child: const Text('Detail'),
        ),
        groups: [
          SheetActionGroup([_row('Rename…', onTap: () => ran.add('Rename…'))]),
        ],
      );
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(ran, [label]);
      expect(find.text('Verse'), findsNothing);
    }
  });

  testWidgets('content of a group sits under its title, above its rows', (
    tester,
  ) async {
    var ran = false;
    await _open(
      tester,
      groups: [
        SheetActionGroup([_row('Vocals')], title: 'In this song'),
        SheetActionGroup(
          [_row('Drums')],
          title: 'New',
          detail: (run) => TextButton(
            onPressed: () => run(() => ran = true),
            child: const Text('Chords'),
          ),
        ),
        // Content alone makes a group.
        SheetActionGroup(const [], detail: (_) => const Text('More')),
        SheetActionGroup([_row('Delete', destructive: true)]),
      ],
    );
    const order = [
      'In this song',
      'Vocals',
      'New',
      'Chords',
      'Drums',
      'More',
      'Delete',
    ];
    expect(_drawnOrder(tester, order.reversed.toList()), order);
    await tester.tap(find.text('Chords'));
    await tester.pumpAndSettle();
    expect(ran, isTrue);
    expect(find.text('New'), findsNothing);
  });

  testWidgets('the close button runs nothing', (tester) async {
    var ran = false;
    await _open(
      tester,
      groups: [
        SheetActionGroup([_row('Rename…', onTap: () => ran = true)]),
      ],
    );
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Verse'), findsNothing);
    expect(ran, isFalse);
  });

  testWidgets('a disabled action stays, says why and does not run', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var ran = false;
    await _open(
      tester,
      primary: [
        _row(
          'Play',
          disabledReason: 'Nothing to play',
          onTap: () => ran = true,
        ),
      ],
      groups: [
        SheetActionGroup([
          _row(
            'Move bars…',
            disabledReason: 'Needs 2 bars or more',
            onTap: () => ran = true,
          ),
        ]),
      ],
    );

    expect(find.text('Needs 2 bars or more'), findsOneWidget);
    expect(find.text('Play: Nothing to play'), findsOneWidget);
    expect(
      tester.getSemantics(find.byKey(const Key('Move bars…'))),
      isSemantics(
        label: 'Move bars…\nNeeds 2 bars or more',
        hasEnabledState: true,
        isEnabled: false,
      ),
    );
    await tester.tap(find.text('Move bars…'), warnIfMissed: false);
    await tester.tap(find.text('Play'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(ran, isFalse);
    expect(find.text('Verse'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('destructive rows come last, in red, in a group of their own', (
    tester,
  ) async {
    await _open(
      tester,
      groups: [
        SheetActionGroup([_row('Delete', destructive: true), _row('Rename…')]),
        SheetActionGroup([_row('Move up')]),
      ],
    );
    expect(_drawnOrder(tester, ['Delete', 'Move up', 'Rename…']), [
      'Rename…',
      'Move up',
      'Delete',
    ]);
    expect(find.byType(Divider), findsNWidgets(2));
    final palette = StudioPalette.of(tester.element(find.text('Delete')));
    expect(tester.widget<Text>(find.text('Delete')).style!.color, palette.red);
    expect(
      tester.widget<Text>(find.text('Rename…')).style!.color,
      palette.textPrimary,
    );
  });

  testWidgets('a single group keeps its destructive row without a divider', (
    tester,
  ) async {
    await _open(
      tester,
      groups: [
        SheetActionGroup([_row('Remove', destructive: true), _row('Merge')]),
      ],
    );
    expect(_drawnOrder(tester, ['Remove', 'Merge']), ['Merge', 'Remove']);
    expect(find.byType(Divider), findsNothing);
  });

  testWidgets('a switch flips in place', (tester) async {
    final changes = <bool>[];
    await _open(
      tester,
      groups: [
        SheetActionGroup([
          SheetAction.toggle(
            label: 'Metronome',
            icon: Icons.music_note_outlined,
            value: false,
            onChanged: changes.add,
          ),
        ]),
      ],
    );
    await tester.tap(find.text('Metronome'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(changes, [true, false]);
    expect(find.text('Verse'), findsOneWidget);
  });

  testWidgets('a note explains a row until the row is off', (tester) async {
    await _open(
      tester,
      groups: [
        SheetActionGroup([
          _row('Sound', note: 'Shared by all guitars'),
          _row(
            'Duplicate',
            note: 'The chords only',
            disabledReason: 'Nothing to copy',
          ),
        ]),
      ],
    );
    expect(find.text('Shared by all guitars'), findsOneWidget);
    expect(find.text('Nothing to copy'), findsOneWidget);
    expect(find.text('The chords only'), findsNothing);
  });

  testWidgets('a value has a chevron while its row opens something', (
    tester,
  ) async {
    await _open(
      tester,
      groups: [
        SheetActionGroup([
          _row('Repeat', value: '×2'),
          _row('Instrument', value: 'Piano', disabledReason: 'Has chords'),
        ]),
      ],
    );
    final chevron = find.byIcon(Icons.chevron_right_rounded);
    expect(chevron, findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const Key('Repeat')), matching: chevron),
      findsOneWidget,
    );
  });

  testWidgets('a value too long for the end goes under its label, in full', (
    tester,
  ) async {
    const long = 'Verse · Chorus · Bridge · Outro';
    for (final (value, scale, below) in [
      ('Piano', 1.0, false),
      ('Piano', 1.5, false),
      (long, 1.5, true),
      ('Distortion', 1.5, false),
      ('Counterrevolutionary', 1.5, true),
    ]) {
      await _open(
        tester,
        size: const Size(320, 568),
        textScale: scale,
        groups: [
          SheetActionGroup([_row('Sound', value: value)]),
        ],
      );
      final label = tester.getRect(find.text('Sound'));
      final text = tester.getRect(find.text(value));
      expect(text.top >= label.bottom, below, reason: '$value at $scale');
      expect(text.right, lessThanOrEqualTo(320), reason: value);
      final paragraph = tester.renderObject<RenderParagraph>(find.text(value));
      expect(paragraph.didExceedMaxLines, isFalse, reason: value);
      expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a sheet of values checks the current one', (tester) async {
    await _open(
      tester,
      groups: [
        SheetActionGroup([
          _row('Piano', selected: false),
          _row('Clean guitar', selected: true),
        ]),
      ],
    );
    final check = find.byIcon(Icons.check_rounded);
    expect(check, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('Clean guitar')),
        matching: check,
      ),
      findsOneWidget,
    );
  });

  testWidgets('a toggle among the buttons flips in place or stays on', (
    tester,
  ) async {
    final changes = <String>[];
    await _open(
      tester,
      primary: [
        SheetAction.toggle(
          key: const Key('Mute'),
          label: 'Mute',
          value: false,
          onChanged: (on) => changes.add('Mute $on'),
        ),
        SheetAction.toggle(
          key: const Key('Follow'),
          label: 'Follow',
          value: false,
          staysOn: true,
          onChanged: (on) => changes.add('Follow $on'),
        ),
      ],
    );
    Tristate toggled(String key) => tester
        .getSemantics(find.byKey(Key(key)))
        .getSemanticsData()
        .flagsCollection
        .isToggled;
    for (final key in ['Mute', 'Follow']) {
      expect(toggled(key), Tristate.isFalse);
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      expect(toggled(key), Tristate.isTrue);
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }
    expect(toggled('Mute'), Tristate.isFalse);
    expect(toggled('Follow'), Tristate.isTrue);
    expect(changes, ['Mute true', 'Mute false', 'Follow true', 'Follow true']);
    expect(find.text('Verse'), findsOneWidget);
  });

  for (final variant in AppThemeVariant.values) {
    testWidgets('fits 320px at 1.5 text scale (${variant.name})', (
      tester,
    ) async {
      var deleted = false;
      await _open(
        tester,
        size: const Size(320, 568),
        textScale: 1.5,
        variant: variant,
        title: 'A section with quite a long name',
        subtitle: '32 bars · ×1 · 5 tracks',
        primary: [
          _row('Play from here'),
          _row('Preview on Fretboard', disabledReason: 'No voicing yet'),
        ],
        groups: [
          SheetActionGroup([
            _row('Sound', value: 'Distorted electric guitar', icon: null),
            SheetAction.toggle(
              label: 'Metronome while recording',
              value: true,
              onChanged: (_) {},
            ),
          ]),
          SheetActionGroup([
            _row(
              'Merge with next section…',
              disabledReason: 'No section after',
            ),
          ], title: 'Arrange'),
          SheetActionGroup([
            _row(
              'Delete section',
              destructive: true,
              onTap: () => deleted = true,
            ),
          ]),
        ],
      );
      expect(tester.takeException(), isNull);
      final name = tester.getRect(find.text('Sound'));
      final value = tester.getRect(find.text('Distorted electric guitar'));
      expect(name.overlaps(value), isFalse);
      expect(value.right, lessThanOrEqualTo(320));

      await tester.ensureVisible(find.text('Delete section'));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const Key('Delete section'))).height,
        greaterThanOrEqualTo(44),
      );
      await tester.tap(find.text('Delete section'));
      await tester.pumpAndSettle();
      expect(deleted, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
