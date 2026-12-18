import SwiftUI

/// The Duo can rotate its camera workspace. Keep the original upright-only
/// behavior on a conventional phone. This never computes a sensor rotation.
@MainActor
final class CameraOrientationPolicy: NSObject, UIApplicationDelegate {
    private static var hasHinge = false

    static func enableDuoRotation() {
        guard !hasHinge else { return }
        hasHinge = true
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            scene.windows.forEach { $0.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
        }
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        if #available(iOS 27.1, *), Self.hasHinge || (window?.traitCollection.verticalBarEdge ?? .unspecified) != .unspecified {
            return .allButUpsideDown
        }
        return .portrait
    }
}


@main
struct OKMomentApp: App {
    @UIApplicationDelegateAdaptor(CameraOrientationPolicy.self) private var orientationPolicy
    var body: some Scene { WindowGroup { CameraScreen().preferredColorScheme(.dark) } }
}
