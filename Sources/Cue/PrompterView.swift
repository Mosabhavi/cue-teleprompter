import SwiftUI
import AppKit

/// The black shape that hangs from the top of the screen, with the small
/// inward curves at the top corners that make it look like part of the notch.
struct NotchShape: Shape {
    var topRadius: CGFloat = 8
    var bottomRadius: CGFloat = 20

    func path(in rect: CGRect) -> Path {
        let t = topRadius, b = bottomRadius
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY + t),
                       control: CGPoint(x: rect.minX + t, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t + b, y: rect.maxY),
                       control: CGPoint(x: rect.minX + t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - t, y: rect.maxY - b),
                       control: CGPoint(x: rect.maxX - t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                       control: CGPoint(x: rect.maxX - t, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

/// Hosts the TextKit view the controller draws the script into.
struct PrompterTextRepresentable: NSViewRepresentable {
    let controller: PrompterController
    func makeNSView(context: Context) -> PrompterTextNSView { controller.textView }
    func updateNSView(_ nsView: PrompterTextNSView, context: Context) {}
}

struct PrompterView: View {
    @EnvironmentObject private var c: PrompterController

    private var shape: AnyShape {
        c.isDocked
            ? AnyShape(NotchShape())
            : AnyShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    var body: some View {
        let topInset: CGFloat = c.isDocked ? c.notchHeight + 2 : 12
        let sideInset: CGFloat = c.isDocked ? 26 : 18

        ZStack(alignment: .top) {
            Color.black

            glow

            ZStack {
                PrompterTextRepresentable(controller: c)
                edgeFades
            }
            .padding(.top, topInset)
            .padding(.horizontal, sideInset)
            .padding(.bottom, 4)
            .allowsHitTesting(false)

            if let toast = c.toast {
                Text(toast)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color(white: 0.16).opacity(0.95), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, topInset)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }

            if c.countdown > 0 {
                Text("\(c.countdown)")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, topInset)
                    .background(Color.black.opacity(0.6))
                    .allowsHitTesting(false)
            }

            if c.isUserPaused && !c.isHovering {
                Label("Paused", systemImage: "pause.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color(white: 0.15), in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 8)
                    .allowsHitTesting(false)
            }

            if c.isHovering {
                hoverOverlay
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: c.toast)
        .clipShape(shape)
        .contentShape(shape)
        .overlay { resizeHandles(topInset: topInset) }
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { _ in c.drag() }
                .onEnded { _ in c.endDrag() }
        )
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.15)) { c.isHovering = inside }
        }
    }

    private var edgeFades: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 16)
            Spacer(minLength: 0)
            LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                .frame(height: 26)
        }
    }

    // A soft purple glow at the bottom that follows your voice.
    private var glow: some View {
        Ellipse()
            .fill(RadialGradient(colors: [Color(red: 0.42, green: 0.33, blue: 1.0), .clear],
                                 center: .center, startRadius: 0, endRadius: 110))
            .frame(width: 240, height: 80)
            .blur(radius: 12)
            .offset(y: 40)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .opacity(c.effectiveMode == .steady ? 0 : 0.2 + Double(c.level) * 0.8)
            .opacity(c.isShowing ? 1 : 0)
            .allowsHitTesting(false)
    }

    private var hoverOverlay: some View {
        VStack(spacing: 4) {
            Spacer()
            if let problem = c.micProblem ?? c.speechProblem {
                Text(problem)
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 30)
            } else if c.effectiveMode == .words && !c.heard.isEmpty {
                Text("Hearing: “\(c.heard)”")
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .truncationMode(.head)
                    .padding(.horizontal, 30)
            }
            ViewThatFits(in: .horizontal) {
                PrompterControls(compact: false)
                PrompterControls(compact: true)
            }
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 10)
    }

    @ViewBuilder
    private func resizeHandles(topInset: CGFloat) -> some View {
        ZStack {
            ResizeHandle(edges: .left, cursor: .resizeLeftRight)
                .frame(width: 8)
                .padding(.top, topInset)
                .frame(maxWidth: .infinity, alignment: .leading)
            ResizeHandle(edges: .right, cursor: .resizeLeftRight)
                .frame(width: 8)
                .padding(.top, topInset)
                .frame(maxWidth: .infinity, alignment: .trailing)
            ResizeHandle(edges: .bottom, cursor: .resizeUpDown)
                .frame(height: 6)
                .padding(.horizontal, 30)
                .frame(maxHeight: .infinity, alignment: .bottom)
            ResizeHandle(edges: [.left, .bottom], cursor: .crosshair)
                .frame(width: 18, height: 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            ResizeHandle(edges: [.right, .bottom], cursor: .crosshair)
                .frame(width: 18, height: 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
    }
}

struct ResizeHandle: View {
    let edges: ResizeEdges
    let cursor: NSCursor
    @EnvironmentObject private var c: PrompterController

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .onHover { inside in inside ? cursor.push() : NSCursor.pop() }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in c.resize(edges) }
                    .onEnded { _ in c.endResize() }
            )
    }
}

/// The pill of buttons that appears when you hover over the prompter.
struct PrompterControls: View {
    let compact: Bool
    @EnvironmentObject private var c: PrompterController

    var body: some View {
        HStack(spacing: 2) {
            Button { c.cycleMode() } label: {
                HStack(spacing: 4) {
                    Image(systemName: c.mode.symbol)
                    if !compact { Text(shortName).font(.system(size: 10, weight: .semibold)) }
                }
                .padding(.horizontal, 6)
                .frame(height: 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.9))
            .help("\(c.mode.title) — click to switch")

            divider

            if c.effectiveMode == .words {
                Text("Auto speed")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.horizontal, 6)
            } else {
                icon("tortoise.fill", help: "Slower (⌃⌥↓)") { c.slower() }
                Text("\(Int(c.speedLevel))")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .frame(minWidth: 16)
                icon("hare.fill", help: "Faster (⌃⌥↑)") { c.faster() }
            }

            divider

            if !compact {
                icon("textformat.size.smaller", help: "Smaller text") { c.smallerText() }
                icon("textformat.size.larger", help: "Bigger text") { c.biggerText() }
                divider
            }
            icon("arrow.counterclockwise", help: "Back to the top (⌃⌥R)") { c.restart() }
            icon(c.isDocked ? "pip.exit" : "pip.enter", help: c.isDocked ? "Pull out of the notch" : "Put back in the notch") {
                c.isDocked ? c.popOut() : c.dock(animated: true)
            }
            icon("xmark", help: "Close (⌃⌥P)") { c.hide() }
        }
        .padding(3)
        .background(Color(white: 0.13).opacity(0.95), in: Capsule())
        .fixedSize()
    }

    private var shortName: String {
        switch c.mode {
        case .words: return "Words"
        case .voice: return "Talk"
        case .steady: return "Steady"
        }
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.15)).frame(width: 1, height: 14).padding(.horizontal, 2)
    }

    private func icon(_ name: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.85))
        .help(help)
    }
}
