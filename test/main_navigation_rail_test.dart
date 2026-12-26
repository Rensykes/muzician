import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 30; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  fail('Timed out waiting for $finder.');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'landscape uses the rail, portrait the bar, and switching keeps workspaces',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(const ProviderScope(child: MuzicianApp()));
      await _pumpUntil(tester, find.byType(IndexedStack));

      expect(find.byKey(const Key('studioNavigationRail')), findsOneWidget);
      expect(find.byKey(const Key('studioBottomNavBar')), findsNothing);

      // The pencil renames and the gear is the app's settings: neither stands
      // for anything else.
      for (final (label, icon) in const [
        ('Writer', Icons.article_outlined),
        ('Settings', Icons.settings_outlined),
      ]) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey('nav_$label')),
            matching: find.byIcon(icon),
          ),
          findsOneWidget,
        );
      }

      await tester.tap(find.byKey(const ValueKey('nav_Roll')));
      await tester.pump(const Duration(milliseconds: 100));
      final stack = find.byType(IndexedStack).first;
      expect(tester.widget<IndexedStack>(stack).index, 2);
      final elementBefore = tester.element(stack);

      tester.view.physicalSize = const Size(390, 844);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('studioNavigationRail')), findsNothing);
      expect(find.byKey(const Key('studioBottomNavBar')), findsOneWidget);
      final stackAfter = find.byType(IndexedStack).first;
      expect(tester.widget<IndexedStack>(stackAfter).index, 2);
      expect(identical(tester.element(stackAfter), elementBefore), isTrue);

      tester.view.physicalSize = const Size(844, 390);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('studioNavigationRail')), findsOneWidget);
      expect(
        identical(
          tester.element(find.byType(IndexedStack).first),
          elementBefore,
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('rail consumes the left safe-area inset in rail mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(left: 40);
    tester.view.viewPadding = const FakeViewPadding(left: 40);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const ProviderScope(child: MuzicianApp()));
    await _pumpUntil(tester, find.byType(IndexedStack));

    final rail = find.byKey(const Key('studioNavigationRail'));
    expect(rail, findsOneWidget);
    expect(tester.getTopLeft(rail).dx, 0);
    expect(tester.getSize(rail).width, 80 + 40);

    final stackContext = tester.element(find.byType(IndexedStack).first);
    expect(MediaQuery.paddingOf(stackContext).left, 0);
  });

  testWidgets(
    'small landscape phones keep the bar and the side instrument tier',
    (tester) async {
      tester.view.physicalSize = const Size(667, 375);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(const ProviderScope(child: MuzicianApp()));
      await _pumpUntil(tester, find.byType(IndexedStack));

      await tester.tap(find.byKey(const ValueKey('nav_Fretboard')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('studioBottomNavBar')), findsOneWidget);
      expect(find.byKey(const Key('studioNavigationRail')), findsNothing);
      expect(
        find.byKey(const Key('studioInstrumentCompactLayout')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('studioInstrumentContentScroll')),
        findsOneWidget,
      );
    },
  );

  testWidgets('rail mode keeps workspaces out of the bottom safe-area inset', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 21);
    tester.view.viewPadding = const FakeViewPadding(bottom: 21);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const ProviderScope(child: MuzicianApp()));
    await _pumpUntil(tester, find.byType(IndexedStack));

    expect(find.byKey(const Key('studioNavigationRail')), findsOneWidget);
    final bottom = tester.getRect(find.byType(IndexedStack).first).bottom;
    expect(bottom, lessThanOrEqualTo(900 - 21));
  });
}
