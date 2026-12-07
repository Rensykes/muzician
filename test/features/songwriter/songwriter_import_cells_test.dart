import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/schema/rules/muzician_exchange_import_rules.dart';
import 'package:muzician/store/songwriter_store.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('imported sub-bar chords render on compact and wide layouts', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final schema =
        jsonDecode(
              File(
                'schemas/muzician-exchange.v1.schema.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final imported = importMuzicianExchange(
      File('test/fixtures/muzician_exchange_facgce.json').readAsStringSync(),
      schema: schema,
    );
    await container.read(songwriterProvider.notifier).loadProject(imported);

    // Compact phone: the first section is on screen, with two chords in one bar.
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterScreenSheet())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    // Strofa plays twice: each pass shows both chords of its first bar.
    expect(find.text('AbMaj9'), findsNWidgets(2));
    expect(find.text('Fsus13/Bb'), findsNWidgets(2));
    expect(find.text('IVmaj9'), findsNWidgets(2));
    // Literal Roman numerals, including one the app could not derive.
    expect(find.text('Vadd11 (basso sul 7)'), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    // Wide and tall: every section is laid out, including the bars that hold a
    // single chord.
    tester.view.physicalSize = const Size(1280, 2400);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterScreenSheet())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(find.text('Ebmaj7'), findsNWidgets(2)); // Ritornello, two passes
    expect(find.text('Abm6'), findsOneWidget); // Bridge
    expect(find.text('Vadd11 (basso sul 7)'), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });
}
