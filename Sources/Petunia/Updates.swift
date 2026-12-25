import Sparkle
import SwiftUI

/// Looks for a new version once a day, and installs it only when you say so.
@MainActor @Observable final class Updates: NSObject, SPUUpdaterDelegate {
    private(set) var canCheck = false
    var daily = true { didSet { if daily != oldValue { controller?.updater.automaticallyChecksForUpdates = daily } } }

    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var watch: NSKeyValueObservation?
    nonisolated private static let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String

    func start() {
        guard controller == nil, Self.feed != nil else { return }
        // Without this, GitHub would leave a cookie and recognize this Mac at every check.
        HTTPCookieStorage.shared.cookieAcceptPolicy = .never
        let c = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        c.updater.userAgentString = "Petunia"
        c.updater.httpHeaders = ["Accept-Language": "*"]
        controller = c
        daily = c.updater.automaticallyChecksForUpdates
        watch = c.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] u, _ in
            MainActor.assumeIsolated { self?.canCheck = u.canCheckForUpdates }
        }
        c.startUpdater()
    }
    func check() { controller?.checkForUpdates(nil) }

    /// Sparkle would take another address from the preferences, where any app can write one.
    nonisolated func feedURLString(for updater: SPUUpdater) -> String? { Self.feed }
    nonisolated func allowedSystemProfileKeys(for updater: SPUUpdater) -> [String]? { [] }
}
