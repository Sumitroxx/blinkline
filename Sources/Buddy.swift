// Buddy: the two eyes that live in the notch. They follow the pointer, blink, and show how things are going.
import AppKit
import SwiftUI

enum Mood: String { case idle, curious, happy, alert, sleepy, focused, groove, hot, hungry, wink }

/// Where the pointer is, seen from the eyes. Its own object, so only the eyes redraw when the mouse moves.
final class Gaze: ObservableObject {
    static let shared = Gaze()
    @Published private(set) var look = CGSize.zero
    func aim(_ p: CGPoint, from c: CGPoint) {
        let dx = p.x - c.x, dy = c.y - p.y, d = max(1, hypot(dx, dy)), k = min(1, d / 180)
        let n = CGSize(width: (dx / d * k * 4).rounded(toPlaces: 1), height: (dy / d * k * 3).rounded(toPlaces: 1))
        if n != look { look = n }
    }
}
extension CGFloat { func rounded(toPlaces p: Int) -> CGFloat { let m = pow(10, CGFloat(p)); return (self * m).rounded() / m } }

/// One eye: a soft capsule whose lids can close from above (tired, focused) or below (smiling).
struct EyeShape: Shape {
    var w: CGFloat, h: CGFloat, top: CGFloat, bottom: CGFloat, tilt: CGFloat
    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat>> {
        get { .init(.init(w, h), .init(.init(top, bottom), tilt)) }
        set { w = newValue.first.first; h = newValue.first.second; top = newValue.second.first.first; bottom = newValue.second.first.second; tilt = newValue.second.second }
    }
    func path(in r: CGRect) -> Path {
        let H = max(1.2, h), b = CGRect(x: r.midX - w / 2, y: r.midY - H / 2, width: w, height: H)
        var p = Path(roundedRect: b, cornerRadius: min(w, H) / 2, style: .continuous)
        if bottom > 0.02 { p = p.subtracting(Path(ellipseIn: CGRect(x: b.midX - w * 0.68, y: b.maxY - H * bottom, width: w * 1.36, height: H * 1.5))) }
        if top > 0.02 {
            var lid = Path(); let y = b.minY + H * top, s = tilt * w / 2
            lid.move(to: CGPoint(x: b.minX - 3, y: b.minY - 6)); lid.addLine(to: CGPoint(x: b.maxX + 3, y: b.minY - 6)); lid.addLine(to: CGPoint(x: b.maxX + 3, y: y + s)); lid.addLine(to: CGPoint(x: b.minX - 3, y: y - s)); lid.closeSubpath()
            p = p.subtracting(lid)
        }
        return p
    }
}

struct Buddy: View {
    var mood: Mood, size: CGFloat = 1, color: Color = .white
    @ObservedObject private var gaze = Gaze.shared
    @Local private var blink = false
    @Local private var beat = false

    private func eye(_ left: Bool) -> EyeShape {
        let k = size, s: CGFloat = left ? 1 : -1
        if blink { return EyeShape(w: 11 * k, h: 1.6 * k, top: 0, bottom: 0, tilt: 0) }
        switch mood {
        case .idle: return EyeShape(w: 8.5 * k, h: 13 * k, top: 0, bottom: 0, tilt: 0)
        case .curious: return EyeShape(w: 9 * k, h: (left ? 14.5 : 12) * k, top: 0, bottom: 0, tilt: 0)
        case .happy: return EyeShape(w: 13 * k, h: 13 * k, top: 0, bottom: 0.56, tilt: 0)
        case .alert: return EyeShape(w: 12.5 * k, h: 16 * k, top: 0, bottom: 0, tilt: 0)
        case .sleepy: return EyeShape(w: 11 * k, h: 9 * k, top: 0.62, bottom: 0, tilt: 0)
        case .focused: return EyeShape(w: 10 * k, h: 13 * k, top: 0.34, bottom: 0, tilt: 0.42 * s)
        case .groove: return EyeShape(w: 12 * k, h: 11.5 * k, top: 0, bottom: 0.54, tilt: 0)
        case .hot: return EyeShape(w: 9.5 * k, h: 12.5 * k, top: 0.26, bottom: 0, tilt: -0.5 * s)
        case .hungry: return EyeShape(w: 13 * k, h: 14 * k, top: 0, bottom: 0, tilt: 0)
        case .wink: return left ? EyeShape(w: 12 * k, h: 1.8 * k, top: 0, bottom: 0, tilt: 0) : EyeShape(w: 10 * k, h: 14 * k, top: 0, bottom: 0, tilt: 0)
        }
    }
    private var still: Bool { mood == .happy || mood == .groove || mood == .sleepy }
    var body: some View {
        let look = still ? CGSize(width: gaze.look.width * 0.4, height: 0) : gaze.look
        HStack(spacing: 6 * size) {
            eye(true).fill(color).frame(width: 14 * size, height: 18 * size)
            eye(false).fill(color).frame(width: 14 * size, height: 18 * size)
        }
        .offset(x: look.width * size, y: look.height * size)
        .animation(Move.calm ? nil : .spring(response: 0.22, dampingFraction: 0.7), value: gaze.look)
        .animation(.easeOut(duration: 0.07), value: blink)
        .animation(Move.pop, value: mood)
        .overlay(alignment: .topTrailing) {
            if mood == .hot { Image(systemName: "drop.fill").font(.system(size: 6 * size)).foregroundStyle(Color(hex: 0x6EC8FF)).offset(x: 5 * size, y: beat ? 3 * size : -2 * size).opacity(beat ? 0.2 : 1).transition(.opacity) }
            if mood == .sleepy { Text("z").font(.system(size: 9 * size, weight: .heavy, design: .rounded)).foregroundStyle(color.opacity(0.7)).offset(x: 7 * size, y: beat ? -7 * size : 0).opacity(beat ? 0 : 1).transition(.opacity) }
        }
        .onChange(of: mood, initial: true) { _, m in
            beat = false; guard !Move.calm, m == .hot || m == .sleepy else { return }
            withAnimation(.easeOut(duration: 1.6).repeatCount(3, autoreverses: false)) { beat = true }
        }
        .task {     // blinks only while the eyes are on screen
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64.random(in: 2_200_000_000...5_600_000_000))
                if Task.isCancelled { break }
                for _ in 0..<(Int.random(in: 0..<5) == 0 ? 2 : 1) {
                    blink = true; try? await Task.sleep(nanoseconds: 95_000_000); blink = false; try? await Task.sleep(nanoseconds: 110_000_000)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
