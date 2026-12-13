import SwiftUI

/// Plain ObservableObjects instead of @State, so the app also builds with only
/// the Command Line Tools installed (they lack the SwiftUI macro plugin).
final class EditorUIState: ObservableObject {
    @Published var showSettings = false
}

struct ContentView: View {
    @EnvironmentObject private var store: ScriptStore
    @EnvironmentObject private var prompter: PrompterController

    var body: some View {
        NavigationSplitView {
            List(selection: $store.selection) {
                ForEach(store.scripts) { script in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(script.displayTitle)
                            .lineLimit(1)
                        Text(script.preview)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 2)
                    .tag(script.id)
                    .contextMenu {
                        Button("Show in Notch") { prompter.show(script.id) }
                        Button("Duplicate") { store.duplicate(script.id) }
                        Divider()
                        Button("Delete", role: .destructive) { store.delete(script.id) }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
            .toolbar {
                ToolbarItemGroup {
                    Button { store.importScripts() } label: {
                        Label("Import", systemImage: "square.and.arrow.down")
                    }
                    .help("Import text files (⌘O)")
                    Button { store.newScript() } label: {
                        Label("New Script", systemImage: "plus")
                    }
                    .help("New script (⌘N)")
                }
            }
        } detail: {
            if let id = store.selection, store.script(id) != nil {
                EditorView(script: store.binding(id))
                    .id(id)
            } else {
                emptyState
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Text("No script selected")
                .font(.system(size: 28, design: .serif))
            Button("New Script") { store.newScript() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.06))
    }
}

struct EditorView: View {
    @Binding var script: Script
    @EnvironmentObject private var prompter: PrompterController
    @StateObject private var ui = EditorUIState()
    @FocusState private var focus: Field?

    private enum Field { case title, body }

    private var isPlayingThis: Bool {
        prompter.isShowing && prompter.scriptID == script.id
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.13), Color(white: 0.03)],
                           startPoint: .topTrailing, endPoint: .bottomLeading)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 20) {
                TextField("Untitled", text: $script.title)
                    .font(.system(size: 42, weight: .regular, design: .serif))
                    .textFieldStyle(.plain)
                    .focused($focus, equals: .title)
                    .onSubmit { focus = .body }

                ZStack(alignment: .topLeading) {
                    if script.body.isEmpty {
                        Text("Start typing your script…")
                            .font(.system(size: 14, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $script.body)
                        .font(.system(size: 14, design: .monospaced))
                        .lineSpacing(7)
                        .scrollContentBackground(.hidden)
                        .scrollIndicators(.never)
                        .focused($focus, equals: .body)
                }
            }
            .frame(maxWidth: 600)
            .padding(.horizontal, 48)
            .padding(.top, 76)
            .padding(.bottom, 24)
        }
        .overlay(alignment: .topTrailing) { topBar }
        .overlay(alignment: .bottomLeading) { settingsButton }
        .overlay(alignment: .bottomTrailing) {
            Text("About \(script.readingTime) to read")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.white.opacity(0.06), in: Capsule())
                .padding(16)
        }
        .onAppear {
            if script.title.isEmpty && script.body.isEmpty {
                DispatchQueue.main.async { focus = .title }
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Menu {
                Picker("How it scrolls", selection: $prompter.mode) {
                    ForEach(ScrollMode.allCases) { m in
                        Label(m.title, systemImage: m.symbol).tag(m)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(prompter.mode.title, systemImage: prompter.mode.symbol)
                    .font(.system(size: 11, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("How the text moves")

            if prompter.mode != .words {
                SpeedStepper()
            }

            Button { prompter.toggle(script.id) } label: {
                HStack(spacing: 6) {
                    Image(systemName: isPlayingThis ? "stop.fill" : "play.fill")
                    Text(isPlayingThis ? "Stop" : "Start")
                }
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(isPlayingThis ? Color.white.opacity(0.1) : Color.accentColor, in: Capsule())
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .help(isPlayingThis ? "Hide the prompter (⌘P)" : "Show this script in the notch (⌘P)")
        }
        .padding(16)
    }

    private var settingsButton: some View {
        Button { ui.showSettings.toggle() } label: {
            Image(systemName: "gearshape")
                .frame(width: 30, height: 30)
                .background(.white.opacity(0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .help("Settings")
        .padding(16)
        .popover(isPresented: $ui.showSettings, arrowEdge: .top) {
            SettingsView().environmentObject(prompter)
        }
    }
}

/// − 4 + with a tortoise and a hare. Big, obvious, one click per step.
struct SpeedStepper: View {
    @EnvironmentObject private var prompter: PrompterController

    var body: some View {
        HStack(spacing: 0) {
            Button { prompter.slower() } label: {
                Image(systemName: "tortoise.fill").frame(width: 28, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Slower (⌃⌥,)")

            VStack(spacing: -1) {
                Text("\(Int(prompter.speedLevel))")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("SPEED").font(.system(size: 7, weight: .semibold)).opacity(0.6)
            }
            .frame(width: 34)

            Button { prompter.faster() } label: {
                Image(systemName: "hare.fill").frame(width: 28, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Faster (⌃⌥.)")
        }
        .padding(.horizontal, 2)
        .background(.white.opacity(0.08), in: Capsule())
    }
}

struct SettingsView: View {
    @EnvironmentObject private var prompter: PrompterController
    private static let languages = SpeechFollower.supportedLanguages()

    var body: some View {
        Form {
            Section("How the text moves") {
                Picker("Scrolling", selection: $prompter.mode) {
                    ForEach(ScrollMode.allCases) { m in
                        Text(m.title).tag(m)
                    }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                Text(prompter.mode.explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if prompter.mode == .words {
                    Picker("Language you speak", selection: $prompter.speechLanguage) {
                        ForEach(Self.languages) { lang in
                            Text(lang.name).tag(lang.id)
                        }
                    }
                } else {
                    LabeledContent("Speed") {
                        HStack {
                            Image(systemName: "tortoise.fill").foregroundStyle(.secondary)
                            Slider(value: $prompter.speedLevel, in: 1...10, step: 1)
                            Image(systemName: "hare.fill").foregroundStyle(.secondary)
                            Text("\(Int(prompter.speedLevel))").monospacedDigit().frame(width: 18)
                        }
                    }
                }
            }

            Section("Microphone") {
                LabeledContent("Level") {
                    MicMeter(level: prompter.micLevel, speaking: prompter.isSpeaking, active: prompter.isShowing)
                }
                LabeledContent("Sensitivity") {
                    HStack {
                        Text("Low").font(.caption).foregroundStyle(.secondary)
                        Slider(value: $prompter.sensitivity, in: 0...1)
                        Text("High").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !prompter.isShowing {
                    Text("Start the prompter to test your microphone here.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if prompter.effectiveMode == .words {
                    Text(prompter.heard.isEmpty ? "Say something…" : "Hearing: “\(prompter.heard)”")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if let problem = prompter.micProblem ?? prompter.speechProblem {
                    Text(problem).font(.caption).foregroundStyle(.orange)
                }
            }

            Section("Look") {
                LabeledContent("Text size") {
                    HStack {
                        Text("A").font(.system(size: 10))
                        Slider(value: $prompter.fontSize, in: 10...40, step: 1)
                        Text("A").font(.system(size: 16))
                    }
                }
                Toggle("3-second countdown before starting", isOn: $prompter.countdownEnabled)
            }

            Section("Shortcuts (work in any app)") {
                ShortcutRow(keys: "⌃⌥P", action: "Show / hide the prompter")
                ShortcutRow(keys: "⌃⌥Space", action: "Pause / resume")
                ShortcutRow(keys: "⌃⌥.  ⌃⌥,", action: "Faster / slower")
                ShortcutRow(keys: "⌃⌥]  ⌃⌥[", action: "Skip ahead / go back")
                ShortcutRow(keys: "⌃⌥R", action: "Back to the top")
                ShortcutRow(keys: "⌃⌥M", action: "Change scroll mode")
                Text("⌃ is Control, ⌥ is Option. Hover over the prompter to pause it, scroll to move through the text, drag its edges to resize, and drag it down to pull it out of the notch.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 380, height: 560)
    }
}

struct ShortcutRow: View {
    let keys: String
    let action: String
    var body: some View {
        LabeledContent(action) {
            Text(keys).font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
        }
    }
}

struct MicMeter: View {
    let level: Double
    let speaking: Bool
    let active: Bool

    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule()
                        .fill(speaking ? Color.green : Color.white.opacity(0.4))
                        .frame(width: max(4, geo.size.width * level))
                }
            }
            .frame(height: 6)
            Text(!active ? "Off" : (speaking ? "Talking" : "Quiet"))
                .font(.caption)
                .foregroundStyle(speaking ? .green : .secondary)
                .frame(width: 44, alignment: .leading)
        }
        .frame(minWidth: 160)
    }
}
