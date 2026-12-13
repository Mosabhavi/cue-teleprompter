import AppKit

/// One word of the script: where it is in the text, and a simplified form for matching.
struct ScriptWord {
    let range: NSRange
    let norm: String
}

enum WordTools {
    /// Lowercase, no accents or Arabic diacritics, letters and digits only.
    static func normalize(_ s: String) -> String {
        var out = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        out = out.replacingOccurrences(of: "ة", with: "ه")
                 .replacingOccurrences(of: "ى", with: "ي")
        return String(out.filter { $0.isLetter || $0.isNumber })
    }

    static func words(in text: String) -> [ScriptWord] {
        var result: [ScriptWord] = []
        let ns = text as NSString
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length),
                               options: [.byWords, .localized]) { sub, range, _, _ in
            guard let sub else { return }
            let n = normalize(sub)
            if !n.isEmpty { result.append(ScriptWord(range: range, norm: n)) }
        }
        return result
    }

    /// "Close enough": same word, a shared long prefix, or one typo apart.
    static func similar(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let la = a.count, lb = b.count
        if min(la, lb) >= 4 && (a.hasPrefix(b) || b.hasPrefix(a)) { return true }
        if max(la, lb) >= 5 && abs(la - lb) <= 1 { return levenshtein(a, b) <= 1 }
        return false
    }

    static func levenshtein(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }

    /// Finds where in the script the last few spoken words are.
    /// Returns the index of the script word that matches the last spoken word.
    static func bestMatch(spoken tail: [String], in words: [ScriptWord], near current: Int) -> Int? {
        guard !words.isEmpty, !tail.isEmpty else { return nil }
        let lo = max(0, current - 10)
        let hi = min(words.count - 1, current + 80)
        guard lo <= hi else { return nil }

        var best: (score: Double, index: Int)?
        for i in lo...hi {
            var si = tail.count - 1
            var wi = i
            var score = 0.0
            var skips = 0
            while si >= 0, wi >= 0, i - wi <= tail.count + 3 {
                if similar(tail[si], words[wi].norm) {
                    score += 1 + Double(min(tail[si].count, 8)) / 8
                    si -= 1
                    wi -= 1
                } else if skips < 2 {
                    skips += 1
                    if wi > 0, similar(tail[si], words[wi - 1].norm) { wi -= 1 } else { si -= 1 }
                } else {
                    break
                }
            }
            let d = i - current
            let nearby = d >= -1 && d <= 3
            guard score >= 2.2 || (nearby && score >= 1.5) else { continue }
            let penalty = d < 0 ? Double(-d) * 0.35 : Double(max(0, d - 3)) * 0.03
            let total = score - penalty
            if total > (best?.score ?? -.infinity) { best = (total, i) }
        }
        return best?.index
    }
}

/// Lays out the script with TextKit so we know exactly where every word is on screen.
@MainActor
final class PrompterLayout {
    let storage = NSTextStorage()
    let manager = NSLayoutManager()
    let container = NSTextContainer()

    private(set) var text = ""
    private(set) var width: CGFloat = 0
    private(set) var fontSize: CGFloat = 0
    private(set) var words: [ScriptWord] = []
    private var lastColoring: (Int?, Bool) = (nil, false)

    init() {
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
    }

    @discardableResult
    func update(text: String, width: CGFloat, fontSize: CGFloat) -> Bool {
        let width = max(width, 50)
        guard text != self.text || abs(width - self.width) > 0.5 || fontSize != self.fontSize else { return false }
        let textChanged = text != self.text || fontSize != self.fontSize
        self.width = width
        container.size = NSSize(width: width, height: .greatestFiniteMagnitude)

        if textChanged {
            self.text = text
            self.fontSize = fontSize
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            para.lineSpacing = fontSize * 0.35
            para.baseWritingDirection = .natural
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .medium),
                .foregroundColor: NSColor.white,
                .paragraphStyle: para,
            ]
            storage.setAttributedString(NSAttributedString(string: text, attributes: attrs))
            words = WordTools.words(in: text)
            lastColoring = (nil, false)
        }
        manager.ensureLayout(for: container)
        return true
    }

    var height: CGFloat { manager.usedRect(for: container).height }

    var lineHeight: CGFloat {
        manager.defaultLineHeight(for: NSFont.monospacedSystemFont(ofSize: max(fontSize, 1), weight: .medium)) + fontSize * 0.35
    }

    /// Top of the line that holds this word.
    func y(ofWord index: Int) -> CGFloat {
        guard !words.isEmpty, storage.length > 0 else { return 0 }
        let w = words[min(max(index, 0), words.count - 1)]
        let glyph = manager.glyphIndexForCharacter(at: min(w.range.location, storage.length - 1))
        return manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
    }

    /// The word nearest to a vertical position in the text.
    func wordIndex(atY y: CGFloat) -> Int {
        guard !words.isEmpty, storage.length > 0 else { return 0 }
        let point = NSPoint(x: width / 2, y: max(0, y))
        let char = manager.characterIndex(for: point, in: container, fractionOfDistanceBetweenInsertionPoints: nil)
        var lo = 0, hi = words.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if NSMaxRange(words[mid].range) <= char { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// Dims words already read and tints the next word, when following speech.
    func color(readUpTo next: Int?, following: Bool) {
        guard lastColoring.0 != next || lastColoring.1 != following else { return }
        lastColoring = (next, following)
        let full = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.addAttribute(.foregroundColor, value: NSColor.white, range: full)
        if following, let next, !words.isEmpty {
            let n = min(max(next, 0), words.count)
            let readEnd = n > 0 ? NSMaxRange(words[n - 1].range) : 0
            if readEnd > 0 {
                storage.addAttribute(.foregroundColor, value: NSColor.white.withAlphaComponent(0.38),
                                     range: NSRange(location: 0, length: readEnd))
            }
            if n < words.count {
                storage.addAttribute(.foregroundColor,
                                     value: NSColor(calibratedRed: 0.78, green: 0.74, blue: 1, alpha: 1),
                                     range: words[n].range)
            }
        }
        storage.endEditing()
    }
}

/// Draws the laid-out script, shifted up by `offset`. Mouse events pass through to SwiftUI.
final class PrompterTextNSView: NSView {
    var layout: PrompterLayout?
    var offset: CGFloat = 0 { didSet { if abs(oldValue - offset) > 0.01 { needsDisplay = true } } }
    var onResize: ((CGSize) -> Void)?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        onResize?(newSize)
    }

    /// Space above the first line, so the script starts near the reading line.
    var topPadding: CGFloat { bounds.height * 0.22 }

    override func draw(_ dirtyRect: NSRect) {
        guard let layout, layout.storage.length > 0 else { return }
        let originY = topPadding - offset
        let visible = NSRect(x: 0, y: -originY, width: bounds.width, height: bounds.height)
        let glyphs = layout.manager.glyphRange(forBoundingRect: visible, in: layout.container)
        guard glyphs.length > 0 else { return }

        layout.manager.drawGlyphs(forGlyphRange: glyphs, at: NSPoint(x: 0, y: originY))
    }
}
