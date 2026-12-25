import AppKit
import SwiftUI

/// Hears every key, click, scroll and movement over the window, and handles the keys that need no ⌘. While you type, they belong to the text.
struct Keys: NSViewRepresentable {
    @Environment(Player.self) private var player
    let used: (_ clicked: Bool) -> Void
    let leave: () -> Void
    func makeNSView(context: Context) -> KeysView { KeysView() }
    func updateNSView(_ view: KeysView, context: Context) { view.press = { player.press($0) }; view.used = used; view.leave = leave }
}

final class KeysView: NSView {
    var press: (UInt16) -> Bool = { _ in false }
    var used: (_ clicked: Bool) -> Void = { _ in }
    var leave: () -> Void = {}
    private var monitor: Any?
    private var pointer = CGPoint.zero

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] e in
            guard let self, let window, e.window === window else { return e }
            let clicked = e.type == .leftMouseDown || e.type == .rightMouseDown
            used(clicked)
            if clicked { window.contentView?.layoutSubtreeIfNeeded() }   // the buttons are back before the click goes on
            if e.type == .keyDown, e.keyCode == 53, window.attachedSheet == nil, window.styleMask.contains(.fullScreen) { leaveFullScreen(); return nil }
            guard e.type == .keyDown, window.attachedSheet == nil, !(window.firstResponder is NSText),
                  e.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty, press(e.keyCode) else { return e }
            return nil
        }
    }
    /// Esc always leaves full screen, even while you type. macOS ignores it while the window is still growing, so we ask once more.
    private func leaveFullScreen() {
        leave()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.3))
            if let self, window?.styleMask.contains(.fullScreen) == true { leave() }
        }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingAreas.isEmpty { addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)) }
    }
    override func mouseEntered(with event: NSEvent) { used(false) }
    override func mouseMoved(with event: NSEvent) {
        let p = event.locationInWindow
        if hypot(p.x - pointer.x, p.y - pointer.y) > 2 { pointer = p; used(false) }   // a hand that rests on the mouse is not a movement
    }
}

extension Player {
    static let louder = 1.0 / 16   // the same step as the volume keys of the Mac
    func press(_ key: UInt16) -> Bool {
        guard hasTrack else { return false }
        switch key {
        case 49: toggle()
        case 123 where mode.isStage: seek(max(elapsed - 5, 0))
        case 124 where mode.isStage: seek(min(elapsed + 5, max(duration - 1, 0)))
        case 125 where mode.isStage: turn(by: -Self.louder)
        case 126 where mode.isStage: turn(by: Self.louder)
        default: return false
        }
        return true
    }
    func turn(by step: Double) { volumeKeys += 1; withAnimation(.smooth(duration: 0.15)) { volume = min(max(volume + step, 0), 1) } }
    func mute() { volumeKeys += 1; withAnimation(.smooth(duration: 0.3)) { if volume > 0 { loud = volume; volume = 0 } else { volume = loud } } }
    func stop() { if isPlaying { toggle() }; seek(0) }
}
