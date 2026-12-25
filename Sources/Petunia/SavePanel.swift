import SwiftUI

/// Without a song, only a new playlist is made.
struct Saving: Identifiable {
    let id = UUID()
    var video = "", title = ""
}

struct SavePanel: View {
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    let saving: Saving
    @State private var playlists: [CatalogItem]?
    @State private var marked: Set<String> = []
    @State private var busy: Set<String> = []
    @State private var note: String?
    @State private var name = ""
    @FocusState private var naming: Bool

    private var alone: Bool { saving.video.isEmpty }
    private var clean: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(alone ? "New Playlist" : "Save to Playlist").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    if !alone { Glide(Text(saving.title).foregroundStyle(.secondary)) }
                }
                Spacer()
                Button(marked.isEmpty ? "Cancel" : "Done") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(QuietStyle(height: 32))
            }
            HStack(spacing: 8) {
                TextField(alone ? "Name" : "New playlist", text: $name).textFieldStyle(.plain).focused($naming).onSubmit(create)
                    .padding(.horizontal, 14).frame(height: 36).background(.white.opacity(0.1), in: .capsule)
                Button("Create", action: create).buttonStyle(QuietStyle()).disabled(clean.isEmpty || !busy.isEmpty)
            }
            if let note { Text(note).font(.callout).foregroundStyle(.secondary) }
            if !alone { list }
        }
        .padding(22).frame(width: 400, height: alone ? nil : 480, alignment: .top)
        .task {
            if alone { naming = true } else { playlists = await player.engine?.playlists(for: saving.video) ?? [] }
        }
    }

    @ViewBuilder private var list: some View {
        if let playlists {
            if playlists.isEmpty {
                Text("You have no playlists of your own yet").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) { ForEach(playlists, id: \.play) { row($0) } }
                }
                .scrollIndicators(.never)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func row(_ p: CatalogItem) -> some View {
        let on = marked.contains(p.play)
        return Button { toggle(p) } label: {
            HStack(spacing: 12) {
                ItemArt(item: p, radius: 7, size: .row).frame(width: 44, height: 44).clipped()
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.title).fontWeight(.medium)
                    if !p.subtitle.isEmpty { Text(p.subtitle).font(.callout).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                Symbol(on ? "checkmark.circle.fill" : "plus.circle").font(.title3).foregroundStyle(on ? player.palette.accent : .white.opacity(0.55))
                    .opacity(busy.contains(p.play) ? 0.3 : 1)
            }
            .padding(.horizontal, 10).frame(height: 58).background(.white.opacity(on ? 0.08 : 0), in: .rect(cornerRadius: 12)).contentShape(.rect)
        }
        .buttonStyle(PressStyle(depth: 0.985)).disabled(busy.contains(p.play)).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func toggle(_ p: CatalogItem) {
        let on = !marked.contains(p.play)
        busy.insert(p.play); note = nil
        Task {
            let answer = await player.engine?.save(saving.video, in: p.play, on) ?? .failed
            withAnimation(.smooth(duration: 0.25)) {
                busy.remove(p.play)
                switch answer {
                case .done: if on { marked.insert(p.play) } else { marked.remove(p.play) }
                case .alreadyThere: marked.insert(p.play); note = "It was already in \(p.title)."
                case .failed: note = "YouTube Music did not save it. Try again."
                }
            }
        }
    }

    private func create() {
        guard !clean.isEmpty, busy.isEmpty else { return }
        let title = clean
        busy.insert("new"); note = nil
        Task {
            let id = await player.engine?.createPlaylist(title, with: saving.video) ?? ""
            busy.remove("new")
            guard !id.isEmpty else { note = "YouTube Music did not create it. Try again."; return }
            player.playlistsChanged()
            if alone { return dismiss() }
            var made = CatalogItem(id: 0, title: title); made.play = id; made.subtitle = "1 track"
            withAnimation(.smooth) { playlists = [made] + (playlists ?? []); marked.insert(id); name = "" }
        }
    }
}
