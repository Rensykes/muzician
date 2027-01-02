# App icon and splash

The app has one icon per theme, the note with a wizard hat in lime or in mint.
Lime is the icon of a new install and of every platform. On Android and iOS the
icon follows the theme chosen in Settings → **Appearance**; on the web and on
the desktop it stays Lime. Linux has no icon of its own.

## How the icon changes

`appIconSyncProvider` (`lib/store/app_icon_sync.dart`) is mounted once the
settings are hydrated. It sends the name of the theme on the
`io.bytebakehouse.muzician/app_icon` channel (`setIcon`) at start, at each theme
change and each time the app returns to the foreground. The native side compares
it with the icon in place and does nothing when they match.

| Platform | Icons | When it changes |
|---|---|---|
| iOS (`AppDelegate.swift`) | `AppIcon` is Lime, `AppIconMint` is the alternate icon | At once. iOS shows its own notice, which an app cannot hide |
| Android (`MuzicianActivity.kt`, `AppIcon.kt`) | One `activity-alias` per theme in the manifest | When the app leaves the screen (`onStop`); the launcher redraws it a few seconds later |

Someone who updates with Mint already stored gets the Mint icon at the first
launch, with the iOS notice once.

### Android launcher entries

The launcher opens one of two aliases, and exactly one is enabled:

- `.MainActivity`, Lime, enabled in the manifest. It carries the name the
  activity had in 2.0.0, so an icon already on the home screen still opens the
  app after the update. **Never rename it.**
- `.MainActivityMint`, Mint, disabled in the manifest.

Both lead to `LauncherActivity`, which shows nothing: it brings
`MuzicianActivity`, the real one, to the front and goes away. **Do not point the
aliases at `MuzicianActivity`:** Android removes the task of an entry when the
entry is disabled, so the app would close at each change, with any song that
exists only in memory. Through `LauncherActivity` the app has a task of its own
and the change does not touch it.

The recents screen shows the icon of the application, Lime with both themes.

The choice survives updates and `adb install -r`. `flutter run` starts
`.MainActivity`, so it cannot open the app on a device left on Mint: choose Lime
and leave the app once, or uninstall it first.

### Splash

From Android 13 the splash follows the theme: `MuzicianActivity` gives the
system `LaunchThemeLime` or `LaunchThemeMint` (`values-v31/splash_themes.xml`),
which it keeps for the next launches. It applies as soon as the app learns the
theme, so the launch after a change already shows it. The very first launch
after an install shows the background alone.

On Android 12 and older and on iOS the splash is a static resource, so it has no
picture: only the Lime dark background, which goes with either icon. Android 12
would show the launcher icon by itself, hence the transparent
`assets/branding/splash-none.png`. The web keeps the Lime note, like its icon.

## Changing the pictures

The sources are `assets/branding/icon-lime.jpg` and `icon-mint.jpg`, 1024×1024
on a dark background, with the drawing within 440px of the centre. After
changing one:

```bash
./scripts/generate_app_icons.sh
```

It needs macOS and writes the icons of every platform and the splash:

- `scripts/app_icons.swift` draws the Android icons, the iOS Mint icon, the web
  maskable icons and `assets/branding/splash-lime.png`. On Android the drawing
  stays inside the 33dp safe zone of the adaptive icon, so no launcher shape
  cuts the hat or the notes.
- `flutter_launcher_icons` makes the Lime icons of iOS, web, macOS and Windows.
  Android stays off there, or it would overwrite the adaptive icons.
- `flutter_native_splash` makes the splash: the background alone on Android and
  iOS, the note on the web. Its colour in `pubspec.yaml` is the background of
  the Lime picture, and the script stops when they differ.
