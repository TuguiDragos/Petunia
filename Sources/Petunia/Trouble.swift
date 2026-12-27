import SwiftUI

/// Why a song does not play.
enum Trouble: LocalizedError, Equatable {
    case account, refused(String), silence
    var errorDescription: String? {
        switch self {
        case .account: "YouTube asks you to sign in"
        case .refused: "YouTube does not play this song"
        case .silence: "YouTube Music does not answer"
        }
    }
    var text: String {
        switch self {
        case .account: "This song needs an account. YouTube may want to check your age, or that you are not a robot."
        case .refused(let why): why.isEmpty ? "It may have been removed, or it may not be available in your country." : "YouTube says: \(why)"
        case .silence: "Check your connection and try again."
        }
    }
}

extension View {
    func troubles(of player: Player) -> some View {
        alert(isPresented: Binding { player.trouble != nil } set: { if !$0 { player.trouble = nil } }, error: player.trouble) { trouble in
            switch trouble {
            case .account: Button("Sign in with Google") { player.signIn() }.keyboardShortcut(.defaultAction)
            case .refused:
                Button("Next Song") { player.next() }.keyboardShortcut(.defaultAction)
                Button("Try Again") { player.retry() }
            case .silence: Button("Try Again") { player.retry() }.keyboardShortcut(.defaultAction)
            }
            Button("Not Now", role: .cancel) {}
        } message: { Text($0.text) }
        .dialogSeverity(.standard)   // without the yellow triangle
    }
}
