import AVFoundation
import Flutter
import MediaPlayer
import Network
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var playbackChannel: FlutterMethodChannel?
  private var downloadChannel: FlutterMethodChannel?
  private var deepLinkChannel: FlutterMethodChannel?
  private var pendingDeepLink: String?
  private var pathMonitor: NWPathMonitor?
  private var isNetworkCurrentlyAvailable: Bool = true
  private var hasSeenNetworkLoss: Bool = false
  private var hiddenVolumeView: MPVolumeView?
  private var downloadBgTask: UIBackgroundTaskIdentifier = .invalid
  private var downloadsWereActive = false
  private var foregroundObserver: NSObjectProtocol?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let url = launchOptions?[.url] as? URL {
      captureIncomingUrl(url)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if handleIncomingUrl(url) {
      return true
    }
    return super.application(app, open: url, options: options)
  }

  override func application(
    _ application: UIApplication,
    continue userActivity: NSUserActivity,
    restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void
  ) -> Bool {
    if userActivity.activityType == NSUserActivityTypeBrowsingWeb,
       let url = userActivity.webpageURL,
       handleIncomingUrl(url) {
      return true
    }
    return super.application(application, continue: userActivity, restorationHandler: restorationHandler)
  }

  @discardableResult
  func handleIncomingUrl(_ url: URL) -> Bool {
    guard isSupportedDeepLink(url) else { return false }
    let raw = url.absoluteString
    if let channel = deepLinkChannel {
      DispatchQueue.main.async {
        channel.invokeMethod("onDeepLink", arguments: raw)
      }
    } else {
      pendingDeepLink = raw
    }
    return true
  }

  func captureIncomingUrl(_ url: URL) {
    if isSupportedDeepLink(url) {
      pendingDeepLink = url.absoluteString
    }
  }

  private func isSupportedDeepLink(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased() else { return false }
    if scheme == "dtvsteams" { return true }
    if (scheme == "https" || scheme == "http"),
       url.host?.lowercased() == "dtvsteams.pages.dev" {
      return true
    }
    return false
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
      observeForegroundForDownloads()
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(nil)
          return
        }
        switch call.method {
        case "isNetworkAvailable":
          result(self.isNetworkCurrentlyAvailable)
        case "startOrUpdateDownloadService":
          DispatchQueue.main.async { self.beginDownloadBackgroundTask() }
          result(true)
        case "stopDownloadService":
          DispatchQueue.main.async { self.endDownloadBackgroundTask(keepPending: false) }
          result(true)
        case "isIgnoringBatteryOptimizations",
             "requestIgnoreBatteryOptimizations",
             "requestNotificationPermission":
          result(true)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    if let shareRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "DtvSharePlugin") {
      let channel = FlutterMethodChannel(
        name: "com.dtvsteams.dtvsteams/share",
        binaryMessenger: shareRegistrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(false)
          return
        }
        switch call.method {
        case "shareText":
          guard let args = call.arguments as? [String: Any],
                let text = args["text"] as? String,
                !text.isEmpty else {
            result(FlutterError(code: "INVALID_TEXT", message: "text is null or empty", details: nil))
            return
          }
          self.presentShareSheet(items: [text], result: result)
        case "shareFile":
          guard let args = call.arguments as? [String: Any],
                let filePath = args["filePath"] as? String,
                FileManager.default.fileExists(atPath: filePath) else {
            result(FlutterError(code: "FILE_NOT_FOUND", message: "File does not exist", details: nil))
            return
          }
          self.presentShareSheet(items: [URL(fileURLWithPath: filePath)], result: result)
        case "shareFiles":
          guard let args = call.arguments as? [String: Any],
                let paths = args["filePaths"] as? [String] else {
            result(FlutterError(code: "INVALID_PATHS", message: "filePaths is empty", details: nil))
            return
          }
          let urls = paths.filter { FileManager.default.fileExists(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
          guard !urls.isEmpty else {
            result(FlutterError(code: "FILES_NOT_FOUND", message: "None of the files exist", details: nil))
            return
          }
          self.presentShareSheet(items: urls, result: result)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    if let deepLinkRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "DtvDeepLinkPlugin") {
      let channel = FlutterMethodChannel(
        name: "com.dtvsteams.dtvsteams/deeplink",
        binaryMessenger: deepLinkRegistrar.messenger()
      )
      deepLinkChannel = channel
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(nil)
          return
        }
        switch call.method {
        case "getInitialLink":
          let link = self.pendingDeepLink
          self.pendingDeepLink = nil
          result(link)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func presentShareSheet(items: [Any], result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      let sceneWindows = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
      let rootVc = (sceneWindows.first(where: { $0.isKeyWindow }) ?? sceneWindows.first)?
        .rootViewController
      guard let presenter = rootVc else {
        result(false)
        return
      }
      var topVc = presenter
      while let presented = topVc.presentedViewController {
        topVc = presented
      }
      let activityVc = UIActivityViewController(activityItems: items, applicationActivities: nil)
      if let popover = activityVc.popoverPresentationController {
        popover.sourceView = topVc.view
        popover.sourceRect = CGRect(
          x: topVc.view.bounds.midX,
          y: topVc.view.bounds.midY,
          width: 0,
          height: 0
        )
        popover.permittedArrowDirections = []
      }
      topVc.present(activityVc, animated: true) {
        result(true)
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

  /// iOS suspends the app shortly after it is backgrounded, killing in-flight
  /// downloads. A background task buys extra time (about 30s) to finish or
  /// reach a resumable point.
  private func beginDownloadBackgroundTask() {
    downloadsWereActive = true
    guard downloadBgTask == .invalid else { return }
    downloadBgTask = UIApplication.shared.beginBackgroundTask(withName: "dtvsteams.downloads") { [weak self] in
      self?.endDownloadBackgroundTask(keepPending: true)
    }
  }

  private func endDownloadBackgroundTask(keepPending: Bool) {
    if !keepPending { downloadsWereActive = false }
    if downloadBgTask != .invalid {
      UIApplication.shared.endBackgroundTask(downloadBgTask)
      downloadBgTask = .invalid
    }
  }

  /// Downloads interrupted by suspension resume when the app returns.
  private func observeForegroundForDownloads() {
    guard foregroundObserver == nil else { return }
    foregroundObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.willEnterForegroundNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      guard let self = self, self.downloadsWereActive else { return }
      self.downloadChannel?.invokeMethod("onNetworkRestored", arguments: nil)
    }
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
