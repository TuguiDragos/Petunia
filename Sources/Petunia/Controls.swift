import SwiftUI

extension View {
    /// A shadow around the text only, so it can be read on any picture.
    func standsOut(_ on: Bool = true) -> some View { shadow(color: .black.opacity(on ? 0.7 : 0), radius: 1.5).shadow(color: .black.opacity(on ? 0.5 : 0), radius: 5, y: 1).shadow(color: .black.opacity(on ? 0.3 : 0), radius: 12) }
    func enters(_ shown: Bool, x: CGFloat = 0, y: CGFloat, after delay: Double = 0) -> some View { modifier(Entrance(shown: shown, x: x, y: y, delay: delay)) }
    /// The controls leave slowly and return quickly. After a click they return at once, or the button would miss it.
    func goes(_ away: Bool, clicked: Bool) -> some View { animation(away ? .smooth(duration: 0.3) : clicked ? nil : .smooth(duration: 0.18)) { $0.opacity(away ? 0 : 1) } }
}
private struct Entrance: ViewModifier {
    let shown: Bool, x: CGFloat, y: CGFloat, delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.offset(x: shown || reduceMotion ? 0 : x, y: shown || reduceMotion ? 0 : y).opacity(shown ? 1 : 0).animation(shown ? .spring(duration: 0.7, bounce: 0.16).delay(delay) : nil, value: shown)
    }
}

/// Small icons with a larger round area to click.
struct IconStyle: ButtonStyle {
    let reach: CGFloat
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.labelStyle(.iconOnly).opacity(enabled ? 1 : 0.35)
            .gives(configuration.isPressed).animation(.smooth(duration: 0.25), value: enabled)
            .frame(width: reach, height: reach).contentShape(.circle)
    }
}
private extension View {
    /// The button shrinks a little when pressed. The delay makes even a quick click visible.
    func gives(_ pressed: Bool) -> some View {
        scaleEffect(pressed ? 0.82 : 1).animation(pressed ? .easeOut(duration: 0.1) : .spring(duration: 0.4, bounce: 0.45).delay(0.06), value: pressed)
    }
}

/// A symbol that turns into another one. The symbol effects of Apple draw it again for every frame and slow down the app.
struct Symbol: View {
    let name: String, small: Double
    /// `small` is the size at which they change. Two symbols that look alike change at full size.
    init(_ name: String, small: Double = 0.5) { (self.name, self.small) = (name, small) }
    var body: some View {
        ZStack { Image(systemName: name).id(name).transition(.scale(scale: small).combined(with: .opacity)) }.animation(.smooth(duration: 0.25), value: name)
    }
}

struct PressStyle: ButtonStyle {
    var depth = 0.95
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? depth : 1).opacity(configuration.isPressed ? 0.85 : 1)
            .animation(configuration.isPressed ? .smooth(duration: 0.09) : .spring(duration: 0.42, bounce: 0.42), value: configuration.isPressed)
    }
}

struct Transport: View {
    @Environment(Player.self) private var player
    static let size: CGFloat = 17
    var body: some View {
        HStack(spacing: 14) {
            SkipButton(forward: false)
            Button { player.toggle() } label: { Label { Text(player.isPlaying ? "Pause" : "Play") } icon: { Symbol(player.isPlaying ? "pause.fill" : "play.fill") } }
                .font(.system(size: Self.size * 1.55)).help(player.isPlaying ? "Pause" : "Play")
            SkipButton(forward: true)
        }
        .buttonStyle(IconStyle(reach: 40)).disabled(!player.hasTrack)
    }
}

struct SkipButton: View {
    @Environment(Player.self) private var player
    let forward: Bool
    var body: some View {
        Button(forward ? "Next" : "Previous", systemImage: forward ? "forward.fill" : "backward.fill") { forward ? player.next() : player.previous() }
            .font(.system(size: Transport.size)).disabled(player.isAd).help(forward ? "Next" : "Previous")
    }
}

/// The part of the bar that was already played. When the song ends it keeps its length and fades.
private struct Played: View {
    let part: Double, tint: Color
    var body: some View { GeometryReader { Rectangle().fill(tint).frame(width: $0.size.width * part) } }
}
private extension View {
    func turns(with lap: Int) -> some View {
        ZStack { id(lap).transition(.asymmetric(insertion: .opacity.animation(.smooth(duration: 0.45).delay(0.25)), removal: .opacity.animation(.smooth(duration: 0.55)))) }.animation(.smooth(duration: 0.55), value: lap)
    }
}

struct PositionBar: View {
    @Environment(Player.self) private var player
    let tint: Color
    var overClip = false   // over a clip, the bar must be visible on light and on dark
    @State private var hovering = false
    var body: some View {
        let end = max(player.duration, 1), active = hovering || player.scrub != nil
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(.black.opacity(overClip ? 0.4 : 0))
                Rectangle().fill(.white.opacity(overClip ? 0.36 : 0.2))
                Played(part: min(player.shownPosition / end, 1), tint: tint).turns(with: player.lap)
            }
            .clipShape(.capsule).frame(height: active ? 10 : 6).frame(maxHeight: .infinity).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { player.scrub = min(max(0, $0.location.x / g.size.width), 1) * player.duration }
                .onEnded { _ in if let t = player.scrub { player.scrub = nil; player.seek(t) } })
        }
        .onHover { hovering = $0 }.animation(.smooth(duration: 0.2), value: active)
        .allowsHitTesting(!player.isAd && player.hasTrack)
        .allowsWindowActivationEvents()   // one click is enough, even when another app is in front
        .accessibilityRepresentation {
            Slider(value: Binding { min(player.position, end) } set: { player.seek($0) }, in: 0...end)
                .accessibilityLabel("Position in song").accessibilityValue(clock(player.position))
        }
    }
}

/// Looks like the small slider of Apple, which is slow when its color changes.
struct VolumeBar: View {
    @Environment(Player.self) private var player
    let tint: Color
    @Binding var held: Bool
    @GestureState private var grip: CGFloat?   // where the knob is held, from its middle
    var body: some View {
        @Bindable var player = player
        GeometryReader { g in
            let knob: CGFloat = 16, room = max(g.size.width - knob, 1), x = room * player.volume
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16)).frame(height: 4)
                Capsule().fill(tint).frame(width: x + knob / 2, height: 4)
                Capsule().fill(Color(white: 0.88)).frame(width: knob, height: 12).scaleEffect(min(g.size.width / 44, 1) * (grip == nil ? 1 : 1.2)).offset(x: x)
            }
            .frame(maxHeight: .infinity).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .updating($grip) { d, grip, _ in if grip == nil { grip = abs(d.startLocation.x - x - knob / 2) <= knob / 2 ? d.startLocation.x - x - knob / 2 : 0 } }
                .onChanged { d in if let grip { player.volume = min(max((d.location.x - grip - knob / 2) / room, 0), 1) } })
        }
        .animation(.spring(duration: 0.3, bounce: 0.3), value: grip == nil)
        .onChange(of: grip == nil) { held = grip != nil; if held, player.volume > 0 { player.loud = player.volume } }
        .allowsWindowActivationEvents()
        .accessibilityRepresentation { Slider(value: $player.volume).accessibilityLabel("Volume") }
    }
}

/// YouTube Music shuffles once for each click, so the button lights up only for a moment.
struct ShuffleButton: View {
    @Environment(Player.self) private var player
    @State private var presses = 0
    @State private var lit = false
    var body: some View {
        Button("Shuffle", systemImage: "shuffle") { player.shuffle(); presses += 1; withAnimation(.smooth(duration: 0.15)) { lit = true } }
            .flows(lit ? player.palette.accent : .white.opacity(0.7)).help("Shuffle what comes next")
            .task(id: presses) {
                try? await Task.sleep(for: .seconds(1.2))
                if !Task.isCancelled { withAnimation(.smooth(duration: 0.5)) { lit = false } }
            }
    }
}

struct DockIcon: View {
    let title: String, symbol: String, color: Color
    var on = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label { Text(title) } icon: {
                Group {
                    if symbol == Self.video { Image(nsImage: .clip) }
                    else { Symbol(symbol).fontWeight(symbol == Self.list ? .semibold : .regular) }   // thin lines need more weight to match the others
                }
                .background { Lit(on: on) }
            }
        }
        .buttonStyle(DockStyle(color: color)).help(title).accessibilityAddTraits(on ? .isSelected : [])
    }
    static let video = "clip", list = "list.bullet"
}
/// The light behind a button that is on, because not everyone can tell colors apart.
private struct Lit: View {
    let on: Bool
    var body: some View { Circle().fill(.white.opacity(0.14)).frame(width: 32, height: 32).scaleEffect(on ? 1 : 0.6).opacity(on ? 1 : 0).animation(.smooth(duration: 0.25), value: on) }
}
extension NSImage {
    /// The symbol of Apple has almost square corners, so this one is drawn here.
    static let clip: NSImage = {
        let i = NSImage(size: NSSize(width: 20, height: 16), flipped: false) { _ in
            NSColor.black.set()
            let screen = NSBezierPath(roundedRect: NSRect(x: 0.75, y: 0.95, width: 18.5, height: 14.1), xRadius: 4.6, yRadius: 4.6)
            screen.lineWidth = 1.5; screen.stroke()
            let play = NSBezierPath()
            play.move(to: NSPoint(x: 8.3, y: 5.5)); play.line(to: NSPoint(x: 12.4, y: 8)); play.line(to: NSPoint(x: 8.3, y: 10.5)); play.close()
            play.lineWidth = 1.5; play.lineJoinStyle = .round; play.fill(); play.stroke()
            return true
        }
        i.isTemplate = true
        return i
    }()
}

struct DockStyle: ButtonStyle {
    static let width: CGFloat = 36
    let color: Color
    var written = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.labelStyle(.iconOnly).font(.system(size: 16)).flows(color).opacity(enabled ? 1 : 0.4).padding(.horizontal, written ? 10 : 0).frame(width: written ? nil : Self.width, height: 44).contentShape(.rect)
            .gives(configuration.isPressed)
    }
}

private extension AnyTransition {
    static var unfold: AnyTransition {
        .asymmetric(insertion: .scale(scale: 0.3).combined(with: .opacity).animation(.spring(duration: 0.45, bounce: 0.35).delay(0.14)),
                    removal: .scale(scale: 0.5).combined(with: .opacity).animation(.smooth(duration: 0.18)))
    }
}

/// A pill with one icon. The rest opens when the mouse or the keyboard gets there.
private struct FoldingPill<Icon: View, Rest: View>: View {
    @Binding var open: Bool
    let toward: HorizontalEdge, room: CGFloat
    var grows = false   // the rest grows out of the icon together with the pill
    var held = false
    @ViewBuilder let icon: Icon
    @ViewBuilder let rest: Rest
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @FocusState private var focus: Int?
    @State private var pointed = false
    @State private var turning: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 0) {
            if toward == .leading { folded }
            icon.focused($focus, equals: -1)
            if toward == .trailing { folded }
        }
        .padding(.horizontal, 4).contentShape(.capsule).glassEffect(.regular.interactive(), in: .capsule)
        .onHover { pointed = $0; turn() }
        .onChange(of: held) { turn() }
        .onChange(of: focus) { turn() }
        .onChange(of: voiceOver, initial: true) { turn() }
        .onDisappear { open = false }
    }

    @ViewBuilder private var folded: some View {
        if grows {
            rest.focused($focus, equals: 0).animation(open ? .smooth(duration: 0.12) : .smooth(duration: 0.14).delay(0.14)) { $0.opacity(open ? 1 : 0) }   // only the opacity: the width follows the pill
                .allowsHitTesting(open).frame(width: open ? room : 0)
        } else { waiting }
    }
    private var waiting: some View {
        Group(subviews: rest) { parts in
            HStack(spacing: 0) {
                ForEach(Array(parts.enumerated()), id: \.element.id) { i, part in
                    let n = toward == .trailing ? i : parts.count - 1 - i, still = open || reduceMotion
                    part.focused($focus, equals: i).scaleEffect(still ? 1 : 0.6).offset(x: still ? 0 : toward == .trailing ? -14 : 14).opacity(open ? 1 : 0)
                        .animation(open ? .spring(duration: 0.4, bounce: 0.28).delay(0.05 + 0.06 * Double(n)) : .smooth(duration: 0.18), value: open)
                }
            }
        }
        .allowsHitTesting(open).frame(width: open ? room : 0, alignment: toward == .trailing ? .leading : .trailing).clipped()
    }

    /// The delay ignores a mouse that only passes by, or slips off for a moment.
    private func turn() {
        let wanted = pointed || held || focus != nil || voiceOver
        turning?.cancel()
        guard wanted != open else { return }
        turning = Task {
            try? await Task.sleep(for: .milliseconds(wanted ? 80 : 260))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? .smooth(duration: 0.2) : .spring(duration: 0.45, bounce: wanted ? 0.2 : 0)) { open = wanted }
        }
    }
}

struct SongActions: View {
    @Environment(Player.self) private var player
    @Binding var open: Bool
    @State private var sharing = false   // the Share menu points at its button, so the button has to stay
    static func room(_ player: Player) -> CGFloat { DockStyle.width * (player.signedIn == true ? 2 : 1) }

    var body: some View {
        let dim = Color.white.opacity(0.7)
        FoldingPill(open: $open, toward: .trailing, room: Self.room(player), held: sharing) {
            DockIcon(title: player.liked ? "Unlike" : "Like", symbol: player.liked ? "heart.fill" : "heart", color: player.liked ? player.palette.accent : dim) { player.like() }
        } rest: {
            Group {
                if player.signedIn == true { DockIcon(title: "Save to Playlist", symbol: "text.badge.plus", color: dim) { player.saveSong() } }
                ShareLink(item: player.link ?? WebEngine.home, preview: preview) { Label("Share", systemImage: "square.and.arrow.up") }.buttonStyle(DockStyle(color: dim)).help("Share")
            }
            .disabled(player.link == nil)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSPopover.willShowNotification)) { _ in sharing = open }
        .onReceive(NotificationCenter.default.publisher(for: NSPopover.didCloseNotification)) { _ in sharing = false }
    }

    private var preview: SharePreview<Image, Never> {
        let cover = if case .image(let i) = player.art { i } else { NSApp.applicationIconImage! }
        return SharePreview("\(player.title) · \(player.artist)", image: Image(nsImage: cover))
    }
}

private struct Speaker: View {
    let volume: Double
    var body: some View {
        let cut: CGFloat = volume > 0 ? 0 : 1
        Image(systemName: "speaker.wave.3.fill", variableValue: volume)
            .overlay { Cut().trim(from: 0, to: cut).stroke(style: StrokeStyle(lineWidth: 5, lineCap: .round)).blendMode(.destinationOut) }
            .compositingGroup()
            .overlay { Cut().trim(from: 0, to: cut).stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round)) }
            .animation(.smooth(duration: 0.3), value: cut)
    }
    private struct Cut: Shape {
        func path(in r: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: r.midX - 7.5, y: r.midY - 7.5)); $0.addLine(to: CGPoint(x: r.midX + 7.5, y: r.midY + 7.5)) }
        }
    }
}

/// Click the speaker to mute. The bar also shows for a moment when a key changes the volume.
private struct VolumeActions: View {
    @Environment(Player.self) private var player
    @Binding var open: Bool
    @State private var dragged = false
    @State private var answers = false
    static let room: CGFloat = 80
    var body: some View {
        let sounds = player.volume > 0
        FoldingPill(open: $open, toward: .leading, room: Self.room, grows: true, held: dragged || answers) {
            Button { player.mute() } label: {
                Label { Text(sounds ? "Mute" : "Unmute") } icon: { Speaker(volume: player.volume) }
            }
            .buttonStyle(DockStyle(color: .white.opacity(0.7))).help(sounds ? "Mute" : "Unmute")
        } rest: {
            VolumeBar(tint: player.palette.accent, held: $dragged).help("\(Int((player.volume * 100).rounded()))%").frame(height: 44).padding(.leading, 10).padding(.trailing, 2)
        }
        .task(id: player.volumeKeys) {
            guard player.volumeKeys > 0 else { return }
            answers = true
            try? await Task.sleep(for: .seconds(1.4))
            if !Task.isCancelled { answers = false }
        }
    }
}

/// Only for clips: the quality and the full screen button. The quality you pick stays until you leave Video.
private struct ClipActions: View {
    @Environment(Player.self) private var player
    @Binding var full: Bool
    var body: some View {
        let dim = Color.white.opacity(0.7), picked = player.pickedLines, lines = player.shownLines > 0 ? player.shownLines : picked
        HStack(spacing: 0) {
            if !player.videoLines.isEmpty {
                Menu {
                    Picker("Quality", selection: Binding { picked } set: { player.pickQuality($0) }) {
                        Text("Auto").tag(0)
                        ForEach(player.videoLines, id: \.self) { Text(verbatim: Self.name($0)).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Text(verbatim: lines == 0 ? "Auto" : "\(lines)p").font(.callout.weight(.semibold)).monospacedDigit().contentTransition(.numericText())
                }
                .menuStyle(.button).buttonStyle(DockStyle(color: dim, written: true)).menuIndicator(.hidden).fixedSize().help("Video quality").accessibilityLabel("Video quality").accessibilityValue(lines == 0 ? "Auto" : "\(lines)p").transition(.unfold)
            }
            DockIcon(title: full ? "Exit Full Screen" : "Full Screen", symbol: full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", color: dim) { withAnimation(.smooth(duration: 0.5)) { full.toggle() } }
        }
        .padding(.horizontal, 4).glassEffect(.regular.interactive(), in: .capsule).fixedSize()
        .animation(.spring(duration: 0.45, bounce: 0.2), value: lines).animation(.spring(duration: 0.45, bounce: 0.2), value: player.videoLines.isEmpty)
    }
    private static func name(_ lines: Int) -> String { lines == 2160 ? "2160p 4K" : lines == 2880 ? "2880p 5K" : "\(lines)p" }
}

struct Dock: View {
    nonisolated static let most: CGFloat = 1180, side: CGFloat = 36, foot: CGFloat = 26
    nonisolated static func end(queue: Bool) -> CGFloat { queue ? SongLayout.queue + 16 : side }
    /// How much narrower a page gets with Up Next open. Its middle stays above the play button.
    nonisolated static let queue = end(queue: true) - side
    nonisolated static func span(_ width: CGFloat, queue: Bool) -> (start: CGFloat, end: CGFloat, middle: CGFloat) {
        let room = width - side - end(queue: queue), wide = min(room, most), start = side + (room - wide) / 2
        return (start, start + wide, start + wide / 2)
    }
    @Binding var full: Bool
    @Environment(Player.self) private var player
    @Environment(\.coverFlying) private var flying
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var overClip = false   // the clip fills the screen and has stopped moving
    @State private var heartOpen = false
    @State private var volumeOpen = false
    @State private var answers = false   // when the heart is turned off, it still shows for a moment after its key
    @State private var open = false
    var body: some View {
        @Bindable var player = player
        let accent = player.palette.accent, dim = Color.white.opacity(overClip ? 0.9 : 0.7), onClip = player.mode == .video && !player.isAd, record = !player.mode.isStage && !player.carded
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                Text(clock(player.shownPosition)).turns(with: player.lap).frame(minWidth: 34, alignment: .leading)
                PositionBar(tint: accent, overClip: overClip).frame(height: 32).scaleEffect(x: open || reduceMotion ? 1 : 0.2)
                Text(player.isAd ? "Ad" : player.duration > 0 || !player.hasTrack ? clock(player.duration) : "–:––").turns(with: player.lap).frame(minWidth: 34, alignment: .trailing)
            }
            .font(.callout.weight(.medium)).monospacedDigit().foregroundStyle(.white.opacity(overClip ? 1 : 0.8)).standsOut(overClip).enters(open, y: 30, after: 0.06)
            // One container draws all the glass at once, which is faster.
            GlassEffectContainer(spacing: 0) { DockRow(between: record ? 0 : 1, left: heartOpen ? SongActions.room(player) : 0, right: volumeOpen ? VolumeActions.room : 0) {
                HStack(spacing: 12) {
                    // In its own container, or it would come out of the pill next to it.
                    if player.preferences.heart || answers { GlassEffectContainer { SongActions(open: $heartOpen) }.transition(.unfold) }
                    if onClip { GlassEffectContainer { ClipActions(full: $full) }.transition(.unfold) }
                    if record {
                        Button { player.look(.lyrics) } label: {
                            HStack(spacing: 10) {
                                Disc(art: player.art, bare: flying, spinning: player.isPlaying && !player.isAd && !flying, light: player.palette.accent).frame(width: 40, height: 40).allowsHitTesting(false)
                                    .overlay { Color.clear.frame(width: 40 * DiscView.label, height: 40 * DiscView.label).coverSpot(.dock, radius: 20 * DiscView.label) }
                                VStack(alignment: .leading, spacing: 0) {
                                    Glide(Text(player.title).fontWeight(.semibold)).dissolves(into: player.title)
                                    Glide(Text(player.artist).font(.callout).foregroundStyle(dim)).dissolves(into: player.artist)
                                }
                            }
                            .padding(.leading, 2).padding(.trailing, 16).frame(height: 44).hugged(230).contentShape(.capsule)
                            .glassEffect(.regular.interactive(), in: .capsule)
                        }
                        .buttonStyle(PressStyle()).help(player.name(of: .lyrics)).animation(Player.turn, value: player.title)
                    }
                }
                .enters(open, x: 120, y: 30, after: 0.06)
                .animation(.spring(duration: 0.5, bounce: 0.2), value: player.preferences.heart || answers).animation(.spring(duration: 0.5, bounce: 0.2), value: onClip)
                .task(id: player.likes) {
                    guard player.likes > 0, !player.preferences.heart else { return }
                    answers = true
                    try? await Task.sleep(for: .seconds(1.8))
                    if !Task.isCancelled { answers = false }
                }
                HStack(spacing: 3) {
                    ShuffleButton().fontWeight(.semibold).disabled(player.isAd)
                    Transport()
                    Button { player.toggleRepeat() } label: {
                        Label { Text(["Repeat: Off", "Repeat All", "Repeat One"][player.repeats == .off ? 0 : player.repeats == .all ? 1 : 2]) } icon: { Symbol(player.repeats == .one ? "repeat.1" : "repeat", small: 1).background { Lit(on: player.repeats != .off) } }
                    }
                    .flows(player.repeats == .off ? dim : accent).animation(.smooth(duration: 0.25), value: player.repeats).fontWeight(.semibold).help("Repeat").disabled(player.isAd)
                }
                .buttonStyle(IconStyle(reach: 40)).disabled(!player.hasTrack)
                .padding(.horizontal, 14).frame(height: 52).glassEffect(.regular.interactive(), in: .capsule).fixedSize().enters(open, y: 30)
                HStack(spacing: 12) {
                    GlassEffectContainer { VolumeActions(open: $volumeOpen) }
                    HStack(spacing: 0) {
                        if player.hasLyrics {
                            let on = player.mode.isStage && player.showsLyrics
                            DockIcon(title: on ? "Hide Lyrics" : "Show Lyrics", symbol: on ? "quote.bubble.fill" : "quote.bubble", color: on ? accent : dim, on: on) { player.toggleLyrics() }.disabled(player.isAd).transition(.unfold)
                        }
                        if player.modes.contains(.video) {
                            let on = player.mode == .video
                            DockIcon(title: "Video", symbol: DockIcon.video, color: on ? accent : dim, on: on) { player.look(.video) }.transition(.unfold)
                        }
                        DockIcon(title: "Up Next", symbol: DockIcon.list, color: player.showQueue ? accent : dim, on: player.showQueue) { player.toggleQueue() }
                    }
                    .padding(.horizontal, 4).glassEffect(.regular.interactive(), in: .capsule).fixedSize()
                    .animation(.spring(duration: 0.55, bounce: 0.22), value: player.hasLyrics).animation(.spring(duration: 0.55, bounce: 0.22), value: player.modes)
                }
                .enters(open, x: -120, y: 30, after: 0.06)
            } }
        }
        .frame(maxWidth: Self.most).padding(.leading, Self.side).padding(.trailing, Self.end(queue: player.queueOpen)).padding(.bottom, Self.foot).frame(maxWidth: .infinity)
        .onAppear { open = true }
        .task(id: full) {
            if full { try? await Task.sleep(for: .seconds(0.6)) }
            if !Task.isCancelled { withAnimation(.smooth(duration: full ? 0.5 : 0.3)) { overClip = full } }
        }
    }
}

/// Left side, buttons, right side. The buttons are in the middle of the window, or without the record, in the middle of the free room.
private struct DockRow: Layout {
    /// How much of the second case applies, and how far the pills have opened. The buttons move only if a pill would reach them.
    var between: CGFloat, left: CGFloat, right: CGFloat
    private static let gap: CGFloat = 12
    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(between, .init(left, right)) }
        set { (between, left, right) = (newValue.first, newValue.second.first, newValue.second.second) }
    }
    private func sizes(_ width: CGFloat, _ views: Subviews) -> [CGSize] {
        let transport = views[1].sizeThatFits(.unspecified), side = ProposedViewSize(width: max((width - transport.width) / 2 - Self.gap, 0), height: nil)
        return [views[0].sizeThatFits(side), transport, views[2].sizeThatFits(side)]
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: sizes(width, subviews).map(\.height).max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let s = sizes(bounds.width, subviews), start = s[0].width - left, end = bounds.width - s[2].width + right
        let middle = (bounds.width - s[1].width) / 2, free = (start + end - s[1].width) / 2, x = (middle + (free - middle) * between).rounded()
        let clear = max(min(x, bounds.width - s[2].width - Self.gap - s[1].width), s[0].width + Self.gap)
        for (n, x) in [0, clear, bounds.width - s[2].width].enumerated() {
            subviews[n].place(at: CGPoint(x: bounds.minX + x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(s[n]))
        }
    }
}

private extension View {
    func hugged(_ most: CGFloat) -> some View { Hug(most: most) { self } }
}
private struct Hug: Layout {
    let most: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let own = subviews[0].sizeThatFits(.unspecified)
        return CGSize(width: min(own.width, most, max(proposal.width ?? .infinity, 0)), height: own.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
