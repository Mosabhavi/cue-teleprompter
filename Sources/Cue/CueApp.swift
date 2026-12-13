import SwiftUI
import AppKit
import Carbon.HIToolbox

@main
struct CueApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = ScriptStore.shared
    @StateObject private var prompter = PrompterController.shared

    var body: some Scene {
        WindowGroup("Cue", id: "main") {
            ContentView()
                .environmentObject(store)
                .environmentObject(prompter)
                .frame(minWidth: 780, minHeight: 500)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Script") { store.newScript() }
                    .keyboardShortcut("n")
                Button("Import Text Files…") { store.importScripts() }
                    .keyboardShortcut("o")
            }
            CommandMenu("Prompter") {
                Button(prompter.isShowing ? "Hide Prompter" : "Show Prompter") {
                    prompter.toggle(store.selection)
                }
                .keyboardShortcut("p")

                Button(prompter.isUserPaused ? "Resume" : "Pause") { prompter.togglePause() }
                    .keyboardShortcut(.space, modifiers: [.control, .option])

                Divider()

                Button("Faster") { prompter.faster() }
                    .keyboardShortcut(".", modifiers: [.control, .option])
                Button("Slower") { prompter.slower() }
                    .keyboardShortcut(",", modifiers: [.control, .option])
                Button("Skip Ahead") { prompter.nudge(lines: 2) }
                    .keyboardShortcut("]", modifiers: [.control, .option])
                Button("Go Back") { prompter.nudge(lines: -2) }
                    .keyboardShortcut("[", modifiers: [.control, .option])
                Button("Back to the Top") { prompter.restart() }
                    .keyboardShortcut("r", modifiers: [.control, .option])

                Divider()

                Picker("Scrolling", selection: $prompter.mode) {
                    ForEach(ScrollMode.allCases) { m in Text(m.title).tag(m) }
                }

                Button("Bigger Text") { prompter.biggerText() }
                    .keyboardShortcut("+")
                Button("Smaller Text") { prompter.smallerText() }
                    .keyboardShortcut("-")

                Divider()

                Button(prompter.isDocked ? "Pull Out of Notch" : "Put Back in Notch") {
                    prompter.isDocked ? prompter.popOut() : prompter.dock(animated: true)
                }
                .disabled(!prompter.isShowing)
            }
        }

        MenuBarExtra("Cue", systemImage: "text.bubble") {
            MenuBarContent()
                .environmentObject(store)
                .environmentObject(prompter)
        }
    }
}

/// The small menu in the menu bar: start a script without opening the main window.
struct MenuBarContent: View {
    @EnvironmentObject private var store: ScriptStore
    @EnvironmentObject private var prompter: PrompterController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if prompter.isShowing {
            Button("Hide Prompter") { prompter.hide() }
            Button(prompter.isUserPaused ? "Resume" : "Pause") { prompter.togglePause() }
        }
        Section("Show in notch") {
            ForEach(store.scripts.prefix(12)) { script in
                Button(script.displayTitle) { prompter.show(script.id) }
            }
        }
        Divider()
        Button("Open Cue…") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Quit Cue") { NSApp.terminate(nil) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        registerHotKeys()
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { ScriptStore.shared.saveNow() }
    }

    /// ⌃⌥ shortcuts that work even while another app (Zoom, Meet, Keynote…) is in front.
    private func registerHotKeys() {
        let keys = HotKeys.shared
        keys.register(keyCode: kVK_ANSI_P) {
            MainActor.assumeIsolated { PrompterController.shared.toggle() }
        }
        keys.register(keyCode: kVK_Space) {
            MainActor.assumeIsolated { PrompterController.shared.togglePause() }
        }
        keys.register(keyCode: kVK_ANSI_Period) {
            MainActor.assumeIsolated { PrompterController.shared.faster() }
        }
        keys.register(keyCode: kVK_ANSI_Comma) {
            MainActor.assumeIsolated { PrompterController.shared.slower() }
        }
        keys.register(keyCode: kVK_ANSI_RightBracket) {
            MainActor.assumeIsolated { PrompterController.shared.nudge(lines: 2) }
        }
        keys.register(keyCode: kVK_ANSI_LeftBracket) {
            MainActor.assumeIsolated { PrompterController.shared.nudge(lines: -2) }
        }
        keys.register(keyCode: kVK_ANSI_R) {
            MainActor.assumeIsolated { PrompterController.shared.restart() }
        }
        keys.register(keyCode: kVK_ANSI_M) {
            MainActor.assumeIsolated { PrompterController.shared.cycleMode() }
        }
    }
}
