import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct Script: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var body: String

    var displayTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled" : title
    }

    var preview: String {
        body.split(whereSeparator: \.isNewline).first.map(String.init) ?? "No text yet"
    }

    /// Estimated speaking time at ~150 words per minute.
    var readingTime: String {
        let words = body.split(whereSeparator: { $0.isWhitespace }).count
        let seconds = Int((Double(words) / 150.0 * 60.0).rounded())
        return "\(seconds / 60):" + String(format: "%02d", seconds % 60)
    }

    static let welcome = Script(
        title: "Welcome to Cue",
        body: """
        This is Cue.
        A small teleprompter that lives in the notch on your Mac.

        Your notes sit right below your camera, so your eyes stay on the people you're talking to. Nobody on the call can see them.

        Try reading this out loud. Cue listens and follows along, word by word. If you stop talking, it waits for you.

        Hover over it to hold it still. Scroll to move through the text. Drag its edges to make it wider or taller.

        Drag it down to pull it out of the notch, and drag it back up to put it home.

        Press Control Option P to show or hide it from any app.

        Click the plus button in the sidebar to write your own script.
        """
    )
}

@MainActor
final class ScriptStore: ObservableObject {
    static let shared = ScriptStore()

    @Published var scripts: [Script] = [] {
        didSet { scheduleSave() }
    }
    @Published var selection: Script.ID?

    private let fileURL: URL
    private var pendingSave: DispatchWorkItem?

    init() {
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Cue", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("scripts.json")

        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Script].self, from: data) {
            scripts = saved
        }
        if scripts.isEmpty { scripts = [Script.welcome] }
        selection = scripts.first?.id
    }

    func script(_ id: Script.ID?) -> Script? {
        guard let id else { return nil }
        return scripts.first { $0.id == id }
    }

    /// A binding looked up by id, so it never points at a stale array index.
    func binding(_ id: Script.ID) -> Binding<Script> {
        Binding(
            get: { self.scripts.first { $0.id == id } ?? Script(title: "", body: "") },
            set: { newValue in
                if let i = self.scripts.firstIndex(where: { $0.id == id }) {
                    self.scripts[i] = newValue
                }
            }
        )
    }

    func newScript() {
        let s = Script(title: "", body: "")
        scripts.insert(s, at: 0)
        selection = s.id
    }

    func duplicate(_ id: Script.ID) {
        guard let i = scripts.firstIndex(where: { $0.id == id }) else { return }
        var copy = scripts[i]
        copy.id = UUID()
        copy.title = scripts[i].displayTitle + " copy"
        scripts.insert(copy, at: i + 1)
        selection = copy.id
    }

    /// Lets you pick .txt / .md files and adds each one as a script.
    func importScripts() {
        let panel = NSOpenPanel()
        var types: [UTType] = [.plainText]
        if let md = UTType(filenameExtension: "md") { types.append(md) }
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = true
        panel.message = "Choose text files to add as scripts"
        guard panel.runModal() == .OK else { return }
        var lastID: Script.ID?
        for url in panel.urls {
            guard let text = try? String(contentsOf: url, encoding: .utf8)
                    ?? String(contentsOf: url, encoding: .isoLatin1) else { continue }
            let s = Script(title: url.deletingPathExtension().lastPathComponent, body: text)
            scripts.insert(s, at: 0)
            lastID = s.id
        }
        if let lastID { selection = lastID }
    }

    func delete(_ id: Script.ID) {
        guard let i = scripts.firstIndex(where: { $0.id == id }) else { return }
        scripts.remove(at: i)
        if PrompterController.shared.scriptID == id { PrompterController.shared.hide() }
        if selection == id {
            selection = scripts.indices.contains(i) ? scripts[i].id : scripts.last?.id
        }
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let strongSelf = self else { return }
            MainActor.assumeIsolated { strongSelf.saveNow() }
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func saveNow() {
        pendingSave?.cancel()
        if let data = try? JSONEncoder().encode(scripts) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
