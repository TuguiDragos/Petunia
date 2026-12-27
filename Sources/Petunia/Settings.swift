import SwiftUI

@MainActor @Observable final class Preferences {
    var lyrics: Bool { didSet { store.set(lyrics, forKey: "lyrics") } }
    var video: Bool { didSet { store.set(video, forKey: "video") } }
    /// The heart in the player. Without it, Save and Share are still in the menu bar.
    var heart: Bool { didSet { store.set(heart, forKey: "heart") } }
    var menuOpen: Bool { didSet { store.set(menuOpen, forKey: "menuOpen") } }

    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        func saved(_ key: String, _ first: Bool = true) -> Bool { store.object(forKey: key) as? Bool ?? first }
        (lyrics, video, heart) = (saved("lyrics"), saved("video"), saved("heart"))
        menuOpen = saved("menuOpen", false)
    }
}

struct SettingsView: View {
    @Environment(Player.self) private var player
    @Environment(Updates.self) private var updates
    @State private var confirm = false
    var body: some View {
        GeometryReader { g in
            ScrollView {
                HStack(alignment: .top, spacing: 28) {
                    About().frame(width: 264)
                    VStack(alignment: .leading, spacing: 22) { options(player.preferences) }.frame(maxWidth: 520)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 40).padding(.top, 68).padding(.bottom, player.hasTrack ? 130 : 68).frame(maxWidth: .infinity, minHeight: g.size.height).animation(.rise, value: player.hasTrack)
            }
            .scrollBounceBehavior(.basedOnSize).scrollIndicators(.never)
        }
        .onChange(of: [player.preferences.lyrics, player.preferences.video]) { player.applyPreferences() }
        .confirmationDialog("Sign out of YouTube Music?", isPresented: $confirm) {
            Button("Sign Out", role: .destructive) { player.signOut() }
        } message: { Text("Petunia will delete the YouTube cookies and data it keeps on this Mac. Your Google account stays as it is.") }
        .dialogPreventsAppTermination(false)
    }

    @ViewBuilder private func options(_ preferences: Preferences) -> some View {
        @Bindable var preferences = preferences
        @Bindable var updates = updates
        section("Account") {
            HStack(spacing: 12) {
                ProfilePicture(side: 32)
                Text(player.signedIn == true ? "Signed in to YouTube Music" : "Not signed in")
                Spacer()
                Button(player.signedIn == true ? "Sign Out…" : "Sign in with Google") { player.signedIn == true ? confirm = true : player.signIn() }.buttonStyle(QuietStyle(height: 32))
            }
            .frame(height: 64)
        }
        section("Player") {
            option("Lyrics", "Next to the cover and over the clip, when you press their button.", $preferences.lyrics)
            Divider()
            option("Video", "When off, Petunia uses much less internet. The sound stays the same.", $preferences.video)
            Divider()
            option("Heart, with Save and Share", "When off, they are still in the menu bar and on the keyboard.", $preferences.heart)
        }
        section("Updates") {
            option("Look for new versions", "Once a day. Nothing is installed until you say so.", $updates.daily)
        }
    }

    private func section(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader).padding(.leading, 12)
            VStack(spacing: 0, content: rows).padding(.horizontal, 12).card()
        }
    }

    private func option(_ title: String, _ about: String, _ on: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.medium).accessibilityHidden(true)
                Text(about).font(.callout).foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            Toggle(title, isOn: on).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(player.palette.accent)
        }
        .frame(minHeight: 60, maxHeight: .infinity)
    }
}

private struct About: View {
    @State private var named = false
    private func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            Bloom(turns: false).frame(width: 92, height: 92).accessibilityHidden(true)
            Text("Petunia").font(.system(size: 24, weight: .bold)).fontWidth(.expanded).accessibilityAddTraits(.isHeader).padding(.top, 16)
            Text("Version \(info("CFBundleShortVersionString")) (\(info("CFBundleVersion")))").font(.subheadline).foregroundStyle(.secondary).padding(.top, 2)
            Text("If Petunia keeps you company through long hours of music, you can buy me a coffee.").multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 16)
            VStack(spacing: 8) {
                link("Buy Me a Coffee", Links.coffee, text: RGB(hex: 0x2A1D06).color, fill: RGB(hex: 0xEAC682).color) { Image(systemName: "cup.and.saucer.fill") }
                link("GitHub", Links.project, text: .white, fill: .white.opacity(0.1)) {
                    if let mark = Bundle.main.image(forResource: "GitHub") { Image(nsImage: mark).renderingMode(.template).resizable().frame(width: 17, height: 17) }
                }
            }
            .padding(.top, 16)
            Spacer(minLength: 16)
            Link(info("NSHumanReadableCopyright"), destination: Links.author)
                .font(.caption).foregroundStyle(named ? .primary : .secondary).underline(named).buttonStyle(.plain).pointerStyle(.link).onHover { named = $0 }.help(Links.author.absoluteString).padding(.bottom, 16)
        }
        .padding(.horizontal, 18).frame(maxHeight: .infinity).card()
    }

    private func link(_ title: String, _ address: URL, text: Color, fill: Color, @ViewBuilder icon: () -> some View) -> some View {
        Link(destination: address) {
            Label { Text(title) } icon: { icon() }.fontWeight(.medium).foregroundStyle(text).frame(maxWidth: .infinity).frame(height: 36).background(fill, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(PressStyle(depth: 0.95)).pointerStyle(.link).help(address.absoluteString)
    }
}

private extension View {
    func card() -> some View { background(.white.opacity(0.06), in: .rect(cornerRadius: 14, style: .continuous)) }
}
