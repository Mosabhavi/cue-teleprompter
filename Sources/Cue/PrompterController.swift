import SwiftUI
import AppKit
import AVFoundation
import Combine

enum ScrollMode: String, CaseIterable, Identifiable {
    case words   // speech recognition: follows the words you say
    case voice   // moves while you talk, stops when you stop
    case steady  // always moves at a fixed speed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .words: return "Follows my words"
        case .voice: return "Moves when I talk"
        case .steady: return "Steady speed"
        }
    }

    var explanation: String {
        switch self {
        case .words: return "Listens to what you say and keeps your place in the script."
        case .voice: return "Scrolls while you're talking and stops when you're quiet."
        case .steady: return "Scrolls at the same speed the whole time."
        }
    }

    var symbol: String {
        switch self {
        case .words: return "text.bubble"
        case .voice: return "waveform"
        case .steady: return "arrow.down"
        }
    }
}

struct ResizeEdges: OptionSet {
    let rawValue: Int
    static let left = ResizeEdges(rawValue: 1)
    static let right = ResizeEdges(rawValue: 2)
    static let bottom = ResizeEdges(rawValue: 4)
}

/// Owns the notch panel, the scroll position, the microphone and speech recognition.
@MainActor
final class PrompterController: ObservableObject {
    static let shared = PrompterController()

    // MARK: State shown by the views
    @Published private(set) var isShowing = false
    @Published private(set) var isDocked = true
    @Published private(set) var scriptID: Script.ID?
    @Published var isHovering = false
    @Published private(set) var isUserPaused = false
    @Published private(set) var isSpeaking = false
    @Published private(set) var level: CGFloat = 0          // 0...1, drives the glow
    @Published private(set) var micLevel: Double = 0        // 0...1, the meter in Settings
    @Published private(set) var micProblem: String?
    @Published private(set) var speechProblem: String?
    @Published private(set) var heard = ""                  // last words recognized
    @Published private(set) var toast: String?
    @Published private(set) var countdown = 0

    // MARK: Settings (saved)
    @Published var mode: ScrollMode {
        didSet { defaults.set(mode.rawValue, forKey: "mode"); modeChanged() }
    }
    /// 1 (slow) ... 10 (fast)
    @Published var speedLevel: Double {
        didSet {
            let clamped = min(max(speedLevel.rounded(), 1), 10)
            if clamped != speedLevel { speedLevel = clamped }
            defaults.set(speedLevel, forKey: "speedLevel")
        }
    }
    @Published var fontSize: Double {
        didSet { defaults.set(fontSize, forKey: "fontSize"); relayout() }
    }
    @Published var sensitivity: Double {   // 0...1
        didSet { defaults.set(sensitivity, forKey: "sensitivity") }
    }
    @Published var speechLanguage: String {
        didSet {
            defaults.set(speechLanguage, forKey: "speechLanguage")
            if isShowing && mode == .words { startSpeech() }
        }
    }
    @Published var countdownEnabled: Bool {
        didSet { defaults.set(countdownEnabled, forKey: "countdownEnabled") }
    }

    /// What's actually happening, after falling back when the mic or speech recognition is unavailable.
    var effectiveMode: ScrollMode {
        if micProblem != nil { return .steady }
        if mode == .words && speechProblem != nil { return .voice }
        return mode
    }

    var speedPointsPerSecond: CGFloat {
        CGFloat(6 + speedLevel * 7) * CGFloat(fontSize / 15)
    }

    // MARK: Text
    let layout = PrompterLayout()
    let textView = PrompterTextNSView()
    private var offset: CGFloat = 0 { didSet { textView.offset = offset } }
    private var currentWord = 0
    private var lastTail: [String] = []

    // MARK: Internals
    private let defaults = UserDefaults.standard
    private var panel: PrompterPanel?
    private let listener = VoiceListener()
    private let follower = SpeechFollower()
    private var timer: Timer?
    private var scrollMonitor: Any?
    private var storeWatch: AnyCancellable?
    private var velocity: CGFloat = 0
    private var noiseFloor: Float = -60
    private var lastVoice = Date.distantPast
    private var toastToken = UUID()
    private var countdownToken = UUID()

    private var dockedSize: CGSize
    private var floatingFrame: NSRect?
    private var gestureStartMouse: NSPoint = .zero
    private var gestureStartFrame: NSRect = .zero
    private var gesturing = false

    private let minSize = CGSize(width: 240, height: 90)
    private let maxSize = CGSize(width: 1100, height: 800)
    private let readingLine: CGFloat = 0.35   // where the current line sits, from the top

    init() {
        let d = UserDefaults.standard
        mode = ScrollMode(rawValue: d.string(forKey: "mode") ?? "") ?? .words
        speedLevel = d.object(forKey: "speedLevel") as? Double ?? 4
        fontSize = d.object(forKey: "fontSize") as? Double ?? 15
        sensitivity = d.object(forKey: "sensitivity") as? Double ?? 0.6
        speechLanguage = d.string(forKey: "speechLanguage") ?? SpeechFollower.bestLanguage(for: Locale.current.identifier)
        countdownEnabled = d.object(forKey: "countdownEnabled") as? Bool ?? false
        let w = d.object(forKey: "dockedWidth") as? Double ?? 400
        let h = d.object(forKey: "dockedHeight") as? Double ?? 160
        dockedSize = CGSize(width: w, height: h)

        textView.layout = layout
        textView.onResize = { [weak self] _ in self?.relayout() }

        follower.onTranscript = { [weak self] text in self?.handleTranscript(text) }
        follower.onProblem = { [weak self] message in
            self?.speechProblem = message
            self?.recolor()
        }
        follower.onRestart = { [weak self] in self?.lastTail = [] }

        storeWatch = ScriptStore.shared.$scripts.sink { [weak self] _ in
            Task { @MainActor [weak self] in self?.relayout() }
        }
    }

    // MARK: Screen geometry

    /// The built-in display with a notch, or the main display.
    var notchScreen: NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    var notchHeight: CGFloat {
        let inset = notchScreen.safeAreaInsets.top
        return inset > 0 ? inset : NSStatusBar.system.thickness
    }

    private func dockedFrame() -> NSRect {
        let f = notchScreen.frame
        return NSRect(x: f.midX - dockedSize.width / 2, y: f.maxY - dockedSize.height,
                      width: dockedSize.width, height: dockedSize.height)
    }

    private func defaultFloatingFrame() -> NSRect {
        let v = notchScreen.visibleFrame
        return NSRect(x: v.midX - dockedSize.width / 2, y: v.maxY - dockedSize.height - 60,
                      width: dockedSize.width, height: dockedSize.height)
    }

    // MARK: Show / hide

    func toggle(_ id: Script.ID? = nil) {
        if isShowing && (id == nil || id == scriptID) { hide() } else { show(id) }
    }

    func show(_ id: Script.ID? = nil) {
        guard let target = id ?? ScriptStore.shared.selection ?? scriptID ?? ScriptStore.shared.scripts.first?.id
        else { return }
        let switching = target != scriptID
        scriptID = target

        if panel == nil { makePanel() }
        guard let panel else { return }
        panel.setFrame(isDocked ? dockedFrame() : (floatingFrame ?? defaultFloatingFrame()), display: true)
        panel.orderFrontRegardless()
        relayout()

        if switching || !isShowing { restart() }
        guard !isShowing else { return }
        isShowing = true
        isUserPaused = false
        startListening()
        startTimer()
        installScrollMonitor()
    }

    func hide() {
        panel?.orderOut(nil)
        listener.stop()
        follower.stop()
        timer?.invalidate()
        timer = nil
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
        countdownToken = UUID()
        countdown = 0
        isShowing = false
        isHovering = false
        isSpeaking = false
        level = 0
        micLevel = 0
    }

    func restart() {
        offset = 0
        velocity = 0
        currentWord = 0
        lastTail = []
        recolor()
        if isShowing && countdownEnabled { runCountdown(3) }
    }

    private func makePanel() {
        let p = PrompterPanel.make()
        let root = PrompterView()
            .environmentObject(self)
            .environmentObject(ScriptStore.shared)
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []   // the window decides its size, not SwiftUI
        p.contentView = host
        panel = p
    }

    // MARK: Controls (menus, hot keys, hover buttons)

    func faster() { changeSpeed(by: 1) }
    func slower() { changeSpeed(by: -1) }

    private func changeSpeed(by delta: Double) {
        speedLevel += delta
        if effectiveMode == .words {
            showToast("Speed \(Int(speedLevel)) · used in Steady & Talk modes")
        } else {
            showToast("Speed \(Int(speedLevel))")
        }
    }

    func togglePause() {
        guard isShowing else { show(); return }
        isUserPaused.toggle()
        showToast(isUserPaused ? "Paused" : "Playing")
    }

    func cycleMode() {
        let all = ScrollMode.allCases
        let i = all.firstIndex(of: mode) ?? 0
        mode = all[(i + 1) % all.count]
        showToast(mode.title)
    }

    /// Jump back (negative) or forward a few lines.
    func nudge(lines: Int) {
        offset = min(max(0, offset + CGFloat(lines) * layout.lineHeight), maxOffset)
        syncWordToReadingLine()
    }

    func biggerText() { fontSize = min(40, fontSize + 1) }
    func smallerText() { fontSize = max(10, fontSize - 1) }

    private func showToast(_ text: String) {
        toast = text
        let token = UUID()
        toastToken = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            guard let strongSelf = self else { return }
            MainActor.assumeIsolated {
                if strongSelf.toastToken == token { strongSelf.toast = nil }
            }
        }
    }

    private func runCountdown(_ n: Int) {
        let token = UUID()
        countdownToken = token
        countdownStep(n, token: token)
    }

    private func countdownStep(_ n: Int, token: UUID) {
        guard countdownToken == token else { return }
        countdown = n
        guard n > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let strongSelf = self else { return }
            MainActor.assumeIsolated { strongSelf.countdownStep(n - 1, token: token) }
        }
    }

    // MARK: Text layout

    private var currentText: String {
        let body = ScriptStore.shared.script(scriptID)?.body ?? ""
        return body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "This script is empty.\nType something in the editor."
            : body
    }

    func relayout() {
        let width = textView.bounds.width
        guard width > 1 else { return }
        if layout.update(text: currentText, width: width, fontSize: CGFloat(fontSize)) {
            currentWord = min(currentWord, layout.words.count)
            offset = min(offset, maxOffset)
            recolor()
        }
        textView.needsDisplay = true
    }

    private var maxOffset: CGFloat {
        max(0, textView.topPadding + layout.height - textView.bounds.height * (readingLine + 0.1))
    }

    private func recolor() {
        layout.color(readUpTo: currentWord, following: effectiveMode == .words)
        textView.needsDisplay = true
    }

    private func syncWordToReadingLine() {
        let y = offset + textView.bounds.height * readingLine - textView.topPadding
        currentWord = layout.wordIndex(atY: y)
        lastTail = []
        recolor()
    }

    // MARK: Listening

    private func startListening() {
        micProblem = nil
        let follower = self.follower
        listener.start(
            sink: { buffer in follower.append(buffer) },
            onLevel: { [weak self] db in self?.handle(db: db) },
            onDenied: { [weak self] in
                self?.micProblem = "Microphone access is off. Turn it on in System Settings › Privacy & Security › Microphone, then reopen the prompter. Scrolling at a steady speed for now."
                self?.recolor()
            },
            onFailure: { [weak self] message in
                self?.micProblem = message
                self?.recolor()
            }
        )
        if mode == .words { startSpeech() }
    }

    private func startSpeech() {
        speechProblem = nil
        SpeechFollower.requestAccess { [weak self] granted in
            guard let self, self.isShowing, self.mode == .words else { return }
            if !granted {
                self.speechProblem = "Speech Recognition permission is off. Turn it on in System Settings › Privacy & Security › Speech Recognition. Using voice detection for now."
            } else if let problem = self.follower.start(localeID: self.speechLanguage) {
                self.speechProblem = problem
            }
            self.recolor()
        }
    }

    private func modeChanged() {
        recolor()
        guard isShowing else { return }
        if mode == .words {
            syncWordToReadingLine()
            startSpeech()
        } else {
            follower.stop()
            speechProblem = nil
            recolor()
        }
    }

    private func handleTranscript(_ text: String) {
        let spoken = WordTools.words(in: text).map(\.norm)
        guard !spoken.isEmpty else { return }
        heard = text.split(separator: " ").suffix(7).joined(separator: " ")
        let tail = Array(spoken.suffix(6))
        guard tail != lastTail else { return }
        lastTail = tail
        if let i = WordTools.bestMatch(spoken: tail, in: layout.words, near: currentWord) {
            let next = i + 1
            if next != currentWord {
                currentWord = next
                recolor()
            }
        }
    }

    /// Voice activity: compare loudness against a slowly adapting noise floor.
    private func handle(db: Float) {
        if db < noiseFloor {
            noiseFloor = noiseFloor * 0.7 + db * 0.3          // fall quickly
        } else {
            noiseFloor += (db - noiseFloor) * 0.0015         // rise slowly
        }
        noiseFloor = min(max(noiseFloor, -90), -25)

        let threshold = Float(18 - 12 * sensitivity)         // 18 dB (low) ... 6 dB (high)
        let above = db - noiseFloor
        if above > threshold && db > -62 { lastVoice = Date() }

        let speaking = Date().timeIntervalSince(lastVoice) < 0.8   // keep going between words
        if speaking != isSpeaking { isSpeaking = speaking }

        let target = CGFloat(min(max((above - 3) / 30, 0), 1))
        let newLevel = level * 0.75 + target * 0.25
        if abs(newLevel - level) > 0.01 { level = newLevel }

        let meter = Double(min(max((db + 65) / 50, 0), 1))
        if abs(meter - micLevel) > 0.02 { micLevel = meter }
    }

    // MARK: Scrolling

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let strongSelf = self else { return }
            MainActor.assumeIsolated { strongSelf.tick() }
        }
        RunLoop.main.add(t, forMode: .common)   // keeps ticking while dragging
        timer = t
    }

    private func tick() {
        if countdown > 0 || isHovering || isUserPaused {
            velocity = 0
            return
        }
        switch effectiveMode {
        case .words:
            guard !layout.words.isEmpty else { return }
            let index = min(currentWord, layout.words.count - 1)
            let wanted = textView.topPadding + layout.y(ofWord: index) - textView.bounds.height * readingLine
            let target = min(max(0, wanted), maxOffset)
            let diff = target - offset
            guard abs(diff) > 0.3 else { return }
            // Glide toward the line you're reading; big jumps don't teleport.
            let cap = max(speedPointsPerSecond * 5, 240) / 60
            offset += min(max(diff * 0.09, -cap), cap)

        case .voice, .steady:
            let wants = effectiveMode == .steady || isSpeaking
            let atEnd = offset >= maxOffset - 0.5
            let target: CGFloat = (wants && !atEnd) ? speedPointsPerSecond : 0
            velocity += (target - velocity) * 0.12
            if target == 0 && velocity < 0.5 { velocity = 0 }
            if velocity > 0 { offset = min(offset + velocity / 60, maxOffset) }
        }
    }

    /// Trackpad / mouse wheel over the prompter scrubs the text.
    private func installScrollMonitor() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let panel = self.panel, event.window === panel else { return event }
            let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 12)
            self.offset = min(max(0, self.offset - delta), self.maxOffset)
            self.syncWordToReadingLine()
            return nil
        }
    }

    // MARK: Moving (pull out of / back into the notch)

    private func beginGestureIfNeeded() {
        guard !gesturing else { return }
        gesturing = true
        gestureStartMouse = NSEvent.mouseLocation
        gestureStartFrame = panel?.frame ?? .zero
    }

    func drag() {
        guard let panel else { return }
        beginGestureIfNeeded()
        let m = NSEvent.mouseLocation
        let dx = m.x - gestureStartMouse.x
        let dy = m.y - gestureStartMouse.y

        if isDocked {
            // It sticks to the notch until you pull it down far enough.
            guard dy < -36 else { return }
            withAnimation(.easeOut(duration: 0.2)) { isDocked = false }
        }
        var f = gestureStartFrame
        f.origin.x += dx
        f.origin.y += dy
        panel.setFrame(f, display: true)
    }

    func endDrag() {
        gesturing = false
        guard let panel, !isDocked else { return }
        let screen = notchScreen
        let f = panel.frame
        let nearTop = f.maxY > screen.visibleFrame.maxY - 16
        let nearCenter = abs(f.midX - screen.frame.midX) < 180
        if nearTop && nearCenter {
            dock(animated: true)
        } else {
            floatingFrame = f
        }
    }

    func dock(animated: Bool) {
        guard let panel else { return }
        if !isDocked { floatingFrame = panel.frame }
        withAnimation(.easeInOut(duration: 0.25)) { isDocked = true }
        panel.setFrame(dockedFrame(), display: true, animate: animated)
    }

    func popOut() {
        guard let panel else { return }
        withAnimation(.easeInOut(duration: 0.25)) { isDocked = false }
        panel.setFrame(floatingFrame ?? defaultFloatingFrame(), display: true, animate: true)
    }

    // MARK: Resizing

    func resize(_ edges: ResizeEdges) {
        guard let panel else { return }
        beginGestureIfNeeded()
        let m = NSEvent.mouseLocation
        let dx = m.x - gestureStartMouse.x
        let dy = m.y - gestureStartMouse.y
        let start = gestureStartFrame

        func clampW(_ w: CGFloat) -> CGFloat { min(max(w, minSize.width), maxSize.width) }
        func clampH(_ h: CGFloat) -> CGFloat { min(max(h, minSize.height), maxSize.height) }

        if isDocked {
            // Docked: grows evenly on both sides of the notch, top stays pinned.
            var w = start.width
            if edges.contains(.right) { w += dx * 2 }
            if edges.contains(.left) { w -= dx * 2 }
            var h = start.height
            if edges.contains(.bottom) { h -= dy }
            dockedSize = CGSize(width: clampW(w), height: clampH(h))
            panel.setFrame(dockedFrame(), display: true)
        } else {
            var f = start
            if edges.contains(.right) {
                f.size.width = clampW(start.width + dx)
            }
            if edges.contains(.left) {
                let w = clampW(start.width - dx)
                f.origin.x = start.maxX - w
                f.size.width = w
            }
            if edges.contains(.bottom) {
                let h = clampH(start.height - dy)
                f.origin.y = start.maxY - h
                f.size.height = h
            }
            panel.setFrame(f, display: true)
            floatingFrame = f
        }
    }

    func endResize() {
        gesturing = false
        defaults.set(Double(dockedSize.width), forKey: "dockedWidth")
        defaults.set(Double(dockedSize.height), forKey: "dockedHeight")
    }
}

/// A borderless panel that can sit over the menu bar, never steals focus
/// from your call app, and is hidden from screen sharing.
final class PrompterPanel: NSPanel {
    static func make() -> PrompterPanel {
        let p = PrompterPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 160),
                              styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered,
                              defer: false)
        p.isFloatingPanel = true
        p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.acceptsMouseMovedEvents = true
        p.isMovable = false            // we move it ourselves
        p.sharingType = .none          // keep it out of screen shares / recordings
        return p
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // Allow the window to sit in the menu bar / notch area.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
