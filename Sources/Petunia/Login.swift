import SwiftUI
import WebKit

/// The real page of Google or YouTube. The app never reads what you type here.
@MainActor @Observable final class LoginSession: Identifiable {
    let page: WebPage
    let isConsent: Bool
    private(set) var failed = false
    private let url: URL
    private let store: WKWebsiteDataStore
    private let onFinish: @MainActor () -> Void
    private var retried = false

    init(url: URL, configuration: WebPage.Configuration, onFinish: @escaping @MainActor () -> Void) {
        self.url = url
        store = configuration.websiteDataStore
        self.onFinish = onFinish
        isConsent = url.host()?.hasPrefix("consent.") == true
        page = WebPage(configuration: configuration, navigationDecider: Decider(onFinish: onFinish))
    }

    func run() async {
        page.load(url)
        if isConsent {
            repeat { try? await Task.sleep(for: .milliseconds(80)) } while page.isLoading && !Task.isCancelled
            _ = try? await page.callJavaScript(Self.fit)
            return
        }
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(400))
            guard !failed, !page.isLoading, let now = page.url, Self.isHandoff(now) else { continue }
            if await Self.hasSession(store) { return onFinish() }
            // Google already knows you, so the second try does not ask for the password.
            if retried { failed = true } else { retried = true; page.load(Self.address) }
        }
    }
    func retry() { failed = false; retried = false; page.load(Self.address) }

    /// The cookie page of YouTube is long. Drawn a little smaller, its buttons are in view.
    private static let fit = """
        const last = [...document.querySelectorAll('form button')].filter(b => b.offsetHeight).at(-1);
        if (last) document.documentElement.style.zoom = Math.min(1, Math.max(0.7, innerHeight / (last.getBoundingClientRect().bottom + scrollY + 24)));
        """

    /// YouTube sometimes shows an error here although you are signed in.
    nonisolated static func isHandoff(_ url: URL) -> Bool { url.host() == "www.youtube.com" }

    /// Checks only that the cookies exist. Their values are never read.
    static func hasSession(_ store: WKWebsiteDataStore) async -> Bool {
        let names = Set(await store.httpCookieStore.allCookies().filter { $0.domain.hasSuffix("youtube.com") }.map(\.name))
        return isSession(names)
    }
    nonisolated static func isSession(_ names: Set<String>) -> Bool {
        names.contains("LOGIN_INFO") && !names.isDisjoint(with: ["SAPISID", "__Secure-3PAPISID"])
    }

    nonisolated static let address: URL = {
        var next = URLComponents(string: "https://www.youtube.com/signin")!
        next.queryItems = [.init(name: "action_handle_signin", value: "true"), .init(name: "app", value: "desktop"), .init(name: "next", value: "https://music.youtube.com/")]
        var c = URLComponents(string: "https://accounts.google.com/ServiceLogin")!
        c.queryItems = [.init(name: "service", value: "youtube"), .init(name: "hl", value: "en"), .init(name: "passive", value: "true"), .init(name: "continue", value: next.string)]
        return c.url!
    }()

    private struct Decider: WebPage.NavigationDeciding {
        let onFinish: @MainActor () -> Void
        mutating func decidePolicy(for action: WebPage.NavigationAction, preferences: inout WebPage.NavigationPreferences) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else { return .cancel }
            if action.target?.isMainFrame == false { return .allow }
            // Back on YouTube Music, so signing in is done.
            if url.host() == WebEngine.home.host() { onFinish(); return .cancel }
            if Navigation.stays(url) { return .allow }
            if action.navigationType == .linkActivated, url.scheme == "https" { NSWorkspace.shared.open(url) }
            return .cancel
        }
    }
}

struct LoginSheet: View {
    let session: LoginSession
    let close: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.isConsent ? "YouTube Privacy" : "Sign in to YouTube Music").font(.headline)
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill").imageScale(.small)
                        Text(session.page.url?.host() ?? "Opening…").textSelection(.enabled)
                    }
                    .font(.callout).foregroundStyle(.secondary)
                    .accessibilityElement(children: .combine).accessibilityLabel("Address: \(session.page.url?.host() ?? "")")
                }
                Spacer()
                if session.page.isLoading { ProgressView().controlSize(.small) }
                Button("Cancel", role: .cancel, action: close).keyboardShortcut(.cancelAction).buttonStyle(QuietStyle(height: 32))
            }
            .padding(.horizontal, 18).frame(height: 60)
            Divider()
            if session.failed {
                VStack(spacing: 12) {
                    Text("Signing in did not finish").font(.title2.bold())
                    Text("Google knows you, but YouTube does not yet. Trying again usually works.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 340)
                    Button("Try Again") { session.retry() }.keyboardShortcut(.defaultAction).buttonStyle(QuietStyle(height: 40)).padding(.top, 6)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { WebView(session.page) }
        }
        .frame(width: session.isConsent ? 820 : 520, height: session.isConsent ? 740 : 680)
        .task { await session.run() }
    }
}

struct Welcome: View {
    @Environment(Player.self) private var player
    var body: some View {
        VStack(spacing: 0) {
            Text("Petunia").font(.system(size: 64, weight: .bold)).fontWidth(.expanded)
            Text("Your YouTube Music, with lyrics, video and the colors of every song.")
                .font(.title3).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center).frame(maxWidth: 520).padding(.top, 10)
            Button { player.signIn() } label: {
                Text("Sign in with Google").font(.title3.weight(.semibold)).foregroundStyle(.black.opacity(0.88))
                    .padding(.horizontal, 28).frame(height: 46).background(.white, in: .capsule).contentShape(.capsule)
            }
            .buttonStyle(PressStyle(depth: 0.95)).keyboardShortcut(.defaultAction).padding(.top, 34)
            if player.needsConsent {
                Button("Continue Without an Account") { player.reviewConsent() }.buttonStyle(QuietStyle(height: 40)).padding(.top, 12)
                Text("* YouTube will open a page about cookies.\nChoose Reject all or Accept all, just once, and the music can start.")
                    .font(.callout).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center).padding(.top, 10)
            }
            Text("You sign in on the real Google page. Petunia never reads or keeps your password.")
                .font(.callout).foregroundStyle(.white.opacity(0.6)).padding(.top, 24)
        }
        .padding(40)
    }
}
