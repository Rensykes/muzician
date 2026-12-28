/// Keeps the icon of the installed app on the chosen theme.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'settings_store.dart';

/// Answered by `AppDelegate.swift` and `MuzicianActivity.kt`. `setIcon` takes
/// the name of the theme and does nothing when its icon is already in place:
/// iOS changes it at once and tells the user, Android when the app leaves the
/// screen.
const appIconChannel = MethodChannel('io.bytebakehouse.muzician/app_icon');

/// Mount once, after the settings are hydrated: before that the theme is the
/// default one, and a wrong icon would flash by with its iOS notice.
final appIconSyncProvider = Provider<void>((ref) {
  if (kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.android &&
          defaultTargetPlatform != TargetPlatform.iOS)) {
    return;
  }

  Future<void> show() async {
    final theme = ref.read(settingsProvider).themeVariant.name;
    try {
      await appIconChannel.invokeMethod<void>('setIcon', theme);
    } on MissingPluginException {
      // Widget tests have no native side.
    } on PlatformException catch (error) {
      debugPrint('The app icon did not change: ${error.message}');
    }
  }

  ref.listen(
    settingsProvider.select((settings) => settings.themeVariant),
    (_, _) => show(),
    fireImmediately: true,
  );
  // iOS refuses a change while the app is not active: try again on return.
  final lifecycle = AppLifecycleListener(onResume: show);
  ref.onDispose(lifecycle.dispose);
});
