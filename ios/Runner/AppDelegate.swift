import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    FlutterMethodChannel(
      name: "io.bytebakehouse.muzician/app_icon",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { call, result in
      guard call.method == "setIcon", let theme = call.arguments as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      Self.showIcon(for: theme, result: result)
    }
  }

  /// The primary icon is Lime; Mint is the alternate `AppIconMint`. iOS tells
  /// the user about every change, so an icon already in place is left alone.
  private static func showIcon(for theme: String, result: @escaping FlutterResult) {
    let application = UIApplication.shared
    let icon = theme == "flowMint" ? "AppIconMint" : nil
    guard application.supportsAlternateIcons, application.alternateIconName != icon else {
      result(nil)
      return
    }
    application.setAlternateIconName(icon) { error in
      DispatchQueue.main.async {
        result(
          error.map {
            FlutterError(code: "app_icon", message: $0.localizedDescription, details: nil)
          })
      }
    }
  }
}
