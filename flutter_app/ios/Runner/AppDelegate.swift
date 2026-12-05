import AVFoundation
import Flutter
import MediaPlayer
import Network
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var playbackChannel: FlutterMethodChannel?
  private var downloadChannel: FlutterMethodChannel?
  private var pathMonitor: NWPathMonitor?
  private var isNetworkCurrentlyAvailable: Bool = true
  private var hasSeenNetworkLoss: Bool = false
  private var hiddenVolumeView: MPVolumeView?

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

    if let playbackRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "DtvPlaybackPlugin") {
      let channel = FlutterMethodChannel(
        name: "com.dtvsteams.dtvsteams/playback",
        binaryMessenger: playbackRegistrar.messenger()
      )
      playbackChannel = channel
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(nil)
          return
        }
        switch call.method {
        case "setKeepScreenOn":
          let enabled = (call.arguments as? [String: Any])?["enabled"] as? Bool ?? false
          DispatchQueue.main.async {
            UIApplication.shared.isIdleTimerDisabled = enabled
          }
          result(true)
        case "getScreenBrightness":
          DispatchQueue.main.async {
            result(Double(self.activeScreen().brightness).clamped(to: 0.0...1.0))
          }
        case "setScreenBrightness":
          let brightness = (call.arguments as? [String: Any])?["brightness"] as? Double ?? -1.0
          DispatchQueue.main.async {
            if brightness >= 0.0 {
              self.activeScreen().brightness = CGFloat(brightness.clamped(to: 0.01...1.0))
            }
            result(true)
          }
        case "canWriteSystemSettings", "requestWriteSystemSettings":
          result(true)
        case "getSystemVolume":
          DispatchQueue.main.async {
            let session = AVAudioSession.sharedInstance()
            try? session.setActive(true)
            result(Double(session.outputVolume).clamped(to: 0.0...1.0))
          }
        case "setSystemVolume":
          let volume = (call.arguments as? [String: Any])?["volume"] as? Double ?? 1.0
          DispatchQueue.main.async {
            let ok = self.setIosSystemVolume(Float(volume.clamped(to: 0.0...1.0)))
            result(ok)
          }
        case "startBackgroundPlay":
          do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
            result(true)
          } catch {
            result(false)
          }
        case "stopBackgroundPlay":
          result(true)
        case "isAndroidTv":
          result(false)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    if let dlRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "DtvDownloadPlugin") {
      let channel = FlutterMethodChannel(
        name: "com.dtvsteams.dtvsteams/background_download",
        binaryMessenger: dlRegistrar.messenger()
      )
      downloadChannel = channel
      startNetworkMonitoring()
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(nil)
          return
        }
        switch call.method {
        case "isNetworkAvailable":
          result(self.isNetworkCurrentlyAvailable)
        case "isIgnoringBatteryOptimizations",
             "requestIgnoreBatteryOptimizations",
             "requestNotificationPermission",
             "startOrUpdateDownloadService",
             "stopDownloadService":
          result(true)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func activeScreen() -> UIScreen {
    if #available(iOS 16.0, *) {
      for scene in UIApplication.shared.connectedScenes {
        if let windowScene = scene as? UIWindowScene,
           windowScene.activationState == .foregroundActive {
          return windowScene.screen
        }
      }
    }
    return UIScreen.main
  }

  private func setIosSystemVolume(_ volume: Float) -> Bool {
    let volumeView: MPVolumeView
    if let existing = hiddenVolumeView {
      volumeView = existing
    } else {
      let view = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 1, height: 1))
      view.showsVolumeSlider = true
      view.alpha = 0.01
      view.isUserInteractionEnabled = false
      let sceneWindows = UIApplication.shared.connectedScenes
          .compactMap { $0 as? UIWindowScene }
          .flatMap { $0.windows }
      if let window = sceneWindows.first(where: { $0.isKeyWindow }) ?? sceneWindows.first {
        window.addSubview(view)
      }
      hiddenVolumeView = view
      volumeView = view
    }
    guard let slider = volumeView.subviews.first(where: { $0 is UISlider }) as? UISlider else {
      return false
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
      slider.setValue(volume, animated: false)
      slider.sendActions(for: .touchUpInside)
    }
    return true
  }

  private func startNetworkMonitoring() {
    pathMonitor?.cancel()
    let monitor = NWPathMonitor()
    monitor.pathUpdateHandler = { [weak self] path in
      guard let self = self else { return }
      let available = (path.status == .satisfied)
      self.isNetworkCurrentlyAvailable = available
      if !available {
        self.hasSeenNetworkLoss = true
      } else if self.hasSeenNetworkLoss {
        self.hasSeenNetworkLoss = false
        DispatchQueue.main.async {
          self.downloadChannel?.invokeMethod("onNetworkRestored", arguments: nil)
        }
      }
    }
    monitor.start(queue: DispatchQueue(label: "com.dtvsteams.dtvsteams.network_monitor"))
    pathMonitor = monitor
  }

  deinit {
    pathMonitor?.cancel()
  }
}

private extension Comparable {
  func clamped(to limits: ClosedRange<Self>) -> Self {
    min(max(self, limits.lowerBound), limits.upperBound)
  }
}
