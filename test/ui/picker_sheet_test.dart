import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/_mockup_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/studio_host.dart';

void main() {
  setUpAll(loadAppFont);

  testWidgets('a picker sheet closes from its button without choosing', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    for (final (size, scale) in const [
      (Size(390, 844), 1.0),
      (Size(844, 390), 1.5),
      (Size(320, 568), 1.5),
    ]) {
      useWindow(tester, size);
      final container = ProviderContainer();
      final results = <String?>[];
      await pumpStudio(
        tester,
        container,
        scale: scale,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async => results.add(
              await showPickerSheet(
                context: context,
                title: 'Highlight a scale with a long name',
                options: [for (var i = 0; i < 40; i++) 'Option $i'],
                current: 'Option 1',
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final close = find.bySemanticsLabel('Close');
      expect(tester.getSize(close).height, greaterThanOrEqualTo(44));
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(results, [null]);

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Option 2'));
      await tester.pumpAndSettle();
      expect(results, [null, 'Option 2']);
      expect(tester.takeException(), isNull, reason: '$size × $scale');
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    }
  });
}
