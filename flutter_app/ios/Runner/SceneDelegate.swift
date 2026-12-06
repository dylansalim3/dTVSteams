import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    if let appDelegate = UIApplication.shared.delegate as? AppDelegate {
      if let url = connectionOptions.urlContexts.first?.url {
        appDelegate.captureIncomingUrl(url)
      } else if let webUrl = connectionOptions.userActivities
        .first(where: { $0.activityType == NSUserActivityTypeBrowsingWeb })?
        .webpageURL {
        appDelegate.captureIncomingUrl(webUrl)
      }
    }
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    if let url = URLContexts.first?.url,
       let appDelegate = UIApplication.shared.delegate as? AppDelegate {
      appDelegate.handleIncomingUrl(url)
    }
  }

  override func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
    super.scene(scene, continue: userActivity)
    if userActivity.activityType == NSUserActivityTypeBrowsingWeb,
       let url = userActivity.webpageURL,
       let appDelegate = UIApplication.shared.delegate as? AppDelegate {
      appDelegate.handleIncomingUrl(url)
    }
  }
}
