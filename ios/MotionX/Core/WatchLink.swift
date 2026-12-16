import Foundation
import WatchConnectivity

/// Hands the server address to the Apple Watch app, so it never has to be typed on the watch.
/// The application context keeps only the latest value and reaches the watch even if its app is closed.
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()

    private var pending: [String: Any]?

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(serverURL: String) {
        guard WCSession.isSupported() else { return }
        let context: [String: Any] = ["serverURL": serverURL]
        let session = WCSession.default
        guard session.activationState == .activated else { pending = context; return }
        guard session.isPaired, session.isWatchAppInstalled else { return }
        try? session.updateApplicationContext(context)
    }

    /// A paired watch with the MotionX app installed.
    var hasWatchApp: Bool {
        guard WCSession.isSupported() else { return false }
        let s = WCSession.default
        return s.activationState == .activated && s.isPaired && s.isWatchAppInstalled
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated, let context = pending else { return }
        pending = nil
        if session.isPaired, session.isWatchAppInstalled { try? session.updateApplicationContext(context) }
    }

    /// The watch asks for the address (first launch, or context not delivered yet).
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        replyHandler(["serverURL": UserDefaults.standard.string(forKey: "serverURL") ?? ""])
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }   // switched to another watch
}
