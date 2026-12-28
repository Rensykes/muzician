import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/store/app_icon_sync.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late List<Object?> asked;
  late ProviderContainer container;

  void answer(Future<Object?>? Function(MethodCall call)? handler) => binding
      .defaultBinaryMessenger
      .setMockMethodCallHandler(appIconChannel, handler);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    asked = [];
    answer((call) async {
      expect(call.method, 'setIcon');
      asked.add(call.arguments);
      return null;
    });
    container = ProviderContainer();
  });

  tearDown(() {
    container.dispose();
    answer(null);
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> setTheme(AppThemeVariant variant) =>
      container.read(settingsProvider.notifier).setThemeVariant(variant);

  test('asks for the icon of the theme at start and at each change', () async {
    await setTheme(AppThemeVariant.flowMint);
    container.read(appIconSyncProvider);
    expect(asked, ['flowMint']);

    await setTheme(AppThemeVariant.flowLime);
    expect(asked, ['flowMint', 'flowLime']);

    await container.read(settingsProvider.notifier).setNoteVolume(0.3);
    expect(asked, ['flowMint', 'flowLime']);
  });

  test('asks again on return to the app, after a refusal too', () async {
    answer((call) async {
      asked.add(call.arguments);
      throw PlatformException(code: 'app_icon');
    });
    container.read(appIconSyncProvider);
    await pumpEventQueue();
    expect(asked, ['flowLime']);

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
    await pumpEventQueue();
    expect(asked, ['flowLime', 'flowLime']);
  });

  test('stays silent where the icon cannot change', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    container.read(appIconSyncProvider);
    await setTheme(AppThemeVariant.flowMint);
    expect(asked, isEmpty);
  });
}
