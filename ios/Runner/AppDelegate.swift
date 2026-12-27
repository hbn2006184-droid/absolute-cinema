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
    let screen = FlutterMethodChannel(
      name: "absolute_cinema/screen", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    screen.setMethodCallHandler { call, result in
      switch call.method {
      case "light":
        result(Double(UIScreen.main.brightness))
      case "setLight":
        if let v = call.arguments as? Double { UIScreen.main.brightness = CGFloat(min(max(v, 0.02), 1)) }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
