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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DtvUpdatePlugin") {
      let channel = FlutterMethodChannel(
        name: "com.dtvsteams.dtvsteams/update",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { call, result in
        switch call.method {
        case "getAppVersion":
          let info = Bundle.main.infoDictionary
          let versionName = (info?["CFBundleShortVersionString"] as? String) ?? "1.17.0"
          let buildStr = (info?["CFBundleVersion"] as? String) ?? "1"
          let versionCode = Int(buildStr) ?? 1
          result([
            "versionName": versionName,
            "versionCode": versionCode,
          ])
        case "openBrowserUrl":
          guard
            let args = call.arguments as? [String: Any],
            let rawUrl = args["url"] as? String,
            let url = URL(string: rawUrl)
          else {
            result(FlutterError(code: "INVALID_URL", message: "URL is null or empty", details: nil))
            return
          }
          DispatchQueue.main.async {
            UIApplication.shared.open(url, options: [:]) { ok in
              result(ok)
            }
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }
}
