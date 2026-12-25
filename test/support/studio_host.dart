import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/theme/studio_theme.dart';

/// Mounts [child] in the theme chosen in Settings, as the app does.
class StudioHost extends ConsumerWidget {
  const StudioHost({super.key, required this.child, this.scale = 1});
  final Widget child;
  final double scale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final variant = ref.watch(settingsProvider.select((s) => s.themeVariant));
    return StudioThemeSource(
      variant: variant,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: StudioTheme.data(variant),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(body: child),
      ),
    );
  }
}

/// Loads the app's font. Without it text is measured with the test font,
/// whose letters are all one em wide.
Future<void> loadAppFont() async {
  final font = File('assets/fonts/Outfit.ttf').readAsBytesSync();
  await (FontLoader(
    'Outfit',
  )..addFont(Future.value(ByteData.sublistView(font)))).load();
}

/// Gives the test a window of [size] logical pixels.
void useWindow(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Pumps [child] in a [StudioHost] over [container] and settles it.
Future<void> pumpStudio(
  WidgetTester tester,
  ProviderContainer container, {
  required Widget child,
  double scale = 1,
}) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: StudioHost(scale: scale, child: child),
    ),
  );
  // The stores write their drafts after half a second.
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pumpAndSettle();
}
