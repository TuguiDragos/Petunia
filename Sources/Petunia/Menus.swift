import SwiftUI

struct Menus: Commands {
    let player: Player, updates: Updates, open: () -> Void
    private var idle: Bool { !player.hasTrack }
    /// Nothing about the song can be changed during an ad.
    private var held: Bool { idle || player.isAd }

    var body: some Commands {
        CommandGroup(after: .appInfo) { Button("Check for Updates…", systemImage: "arrow.down.circle") { updates.check() }.disabled(!updates.canCheck) }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…", systemImage: "gearshape") { open(); player.go(.settings) }.keyboardShortcut(",")
            if player.signedIn == true { Button("Your Profile", systemImage: "person.crop.circle") { open(); player.go(.profile) } }
            else { Button("Sign In…", systemImage: "person.crop.circle") { open(); player.signIn() } }
        }
        CommandGroup(before: .systemServices) {
            Button("Buy Me a Coffee…", systemImage: "cup.and.saucer") { NSWorkspace.shared.open(Links.coffee) }
            Divider()
        }
        CommandGroup(before: .textEditing) { Button("Find", systemImage: "text.magnifyingglass") { open(); player.search() }.keyboardShortcut("f") }
        CommandGroup(replacing: .newItem) {
            Button("New Playlist…", systemImage: "plus") { open(); player.saving = Saving() }.keyboardShortcut("n").disabled(player.signedIn != true)
        }
        CommandGroup(before: .toolbar) {
            ForEach(Array(player.modes.enumerated()), id: \.element) { i, m in
                Button { open(); show(m) } label: { Label { Text(player.name(of: m)) } icon: { if m == .video { Image(nsImage: .clip) } else { Image(systemName: Self.symbol(m)) } } }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)"))).disabled(m == .video && player.videoWaits)
            }
            Divider()
            Button("Back", systemImage: "chevron.left") { player.back() }.keyboardShortcut("[").disabled(player.mode.isStage || player.top == nil)
            Divider()
            Button(player.mode.isStage && player.showsLyrics ? "Hide Lyrics" : "Show Lyrics", systemImage: "quote.bubble") { player.toggleLyrics() }.keyboardShortcut("l", modifiers: [.command, .shift]).disabled(!player.offersLyrics || held)
            Button(player.showQueue ? "Hide Up Next" : "Show Up Next", systemImage: "list.bullet") { player.toggleQueue() }.keyboardShortcut("u").disabled(idle)
            Divider()
        }
        CommandMenu("Controls") {
            Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.toggle() }.keyboardShortcut("p").disabled(idle)
            Button("Stop", systemImage: "stop.fill") { player.stop() }.keyboardShortcut(".").disabled(held)
            Button("Next Song", systemImage: "forward.fill") { player.next() }.keyboardShortcut(.rightArrow).disabled(held)
            Button("Previous Song", systemImage: "backward.fill") { player.previous() }.keyboardShortcut(.leftArrow).disabled(held)
            Divider()
            Button("Shuffle", systemImage: "shuffle") { player.shuffle() }.keyboardShortcut("s", modifiers: [.command, .shift]).disabled(held)
            Button(player.repeats == .off ? "Repeat All" : player.repeats == .all ? "Repeat One" : "Turn Repeat Off", systemImage: player.repeats == .all ? "repeat.1" : "repeat") { player.toggleRepeat() }.keyboardShortcut("t").disabled(held)
            Divider()
            Button("Reload", systemImage: "arrow.clockwise") { player.reload() }.keyboardShortcut("r").disabled(player.isAd)
            Divider()
            Button("Increase Volume", systemImage: "speaker.wave.3") { player.turn(by: Player.louder) }.keyboardShortcut(.upArrow)
            Button("Decrease Volume", systemImage: "speaker.wave.1") { player.turn(by: -Player.louder) }.keyboardShortcut(.downArrow)
            Button(player.volume > 0 ? "Mute" : "Unmute", systemImage: "speaker.slash") { player.mute() }.keyboardShortcut(.downArrow, modifiers: [.command, .option])
        }
        CommandMenu("Song") {
            Button(player.liked ? "Unlike" : "Like", systemImage: player.liked ? "heart.slash" : "heart") { player.like() }.keyboardShortcut("l").disabled(held || player.signedIn != true)
            Button("Save to Playlist…", systemImage: "text.badge.plus") { open(); player.saveSong() }.keyboardShortcut("s").disabled(held || player.signedIn != true)
            if let link = player.link, !held { ShareLink("Share…", item: link) }
        }
        CommandGroup(replacing: .singleWindowList) { Button("Petunia", action: open).keyboardShortcut("0") }
        CommandGroup(replacing: .help) {
            Button("Petunia Help", systemImage: "questionmark.circle") { NSWorkspace.shared.open(Links.guide) }.keyboardShortcut("?")
            Button("Report an Issue…", systemImage: "ladybug") { NSWorkspace.shared.open(Links.report) }
        }
    }

    private func show(_ m: Mode) { if m.isStage { withAnimation(Player.sheet) { player.mode = m } } else if m == .library { player.show(player.libraryTab) } else { player.go(m) } }
    private static func symbol(_ m: Mode) -> String {
        switch m {
        case .discover: "sparkles"
        case .search: "magnifyingglass"
        case .library: "square.grid.2x2"
        default: "music.note"
        }
    }
}

enum Links {
    static let project = URL(string: "https://github.com/tuguidragos/Petunia")!, guide = project.appending(path: "blob/main/README.md")
    static let coffee = URL(string: "https://buymeacoffee.com/tuguidragos")!, author = URL(string: "https://tuguidragos.com")!
    /// Opens the form for a new issue in the browser, with the versions filled in. Nothing is sent from here.
    static var report: URL {
        func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return project.appending(path: "issues/new").appending(queryItems: [
            .init(name: "template", value: "bug_report.yml"),
            .init(name: "versions", value: "Petunia \(info("CFBundleShortVersionString")) (\(info("CFBundleVersion"))), macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"),
        ])
    }
}
