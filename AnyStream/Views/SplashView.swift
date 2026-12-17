import SwiftUI

/// Launch splash shown over the app for the first moments after startup:
/// the play mark draws itself (stroke trim) while the wordmark letters
/// stagger in, both with a soft neon glow that pulses, then the whole
/// screen fades away.
struct SplashView: View {
    @State private var drewMark = false
    @State private var filled = false
    @State private var lettersIn = false
    @State private var glowPulse = false
    @State private var shine = false

    private let glowColors: [Color] = [
        Color(red: 0.15, green: 0.75, blue: 1.0),
        Color(red: 0.55, green: 0.35, blue: 1.0),
        Color(red: 1.0, green: 0.35, blue: 0.85),
    ]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Ambient glow pools behind the mark.
            Circle()
                .fill(glowColors[0].opacity(0.28))
                .frame(width: 340, height: 340)
                .blur(radius: 90)
                .offset(x: -70, y: -90)
                .opacity(glowPulse ? 0.9 : 0.45)
            Circle()
                .fill(glowColors[2].opacity(0.20))
                .frame(width: 300, height: 300)
                .blur(radius: 90)
                .offset(x: 90, y: 80)
                .opacity(glowPulse ? 0.5 : 0.9)

            VStack(spacing: 26) {
                playMark
                wordmark
                tagline
            }
        }
        .onAppear(perform: startAnimation)
    }

    // MARK: - Play mark (stroke draws in, then fills)

    private var playMark: some View {
        ZStack {
            // Blurred copy underneath = the neon glow.
            markPath
                .stroke(style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                .foregroundStyle(
                    LinearGradient(colors: glowColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .blur(radius: 16)
                .opacity(filled ? 0.85 : 0.25)

            markPath
                .fill(
                    LinearGradient(colors: glowColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                        .opacity(filled ? 1 : 0)
                )
                .scaleEffect(filled ? 1 : 0.82)

            markPath
                .trim(from: 0, to: drewMark ? 1 : 0)
                .stroke(style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                .foregroundStyle(
                    LinearGradient(colors: glowColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .shadow(color: glowColors[0].opacity(0.8), radius: glowPulse ? 18 : 8)
        }
        .frame(width: 150, height: 150)
    }

    /// Play triangle inside a rounded-square ring, as one continuous path
    /// so `trim` draws ring → triangle without lifting the pen.
    private var markPath: Path {
        var path = Path()
        let ring = Path(roundedRect: CGRect(x: 8, y: 8, width: 134, height: 134), cornerRadius: 34)
        path.addPath(ring)
        // Move to the triangle start (the ring loop is closed, so the pen
        // continues from its end point).
        path.move(to: CGPoint(x: 58, y: 48))
        path.addLines([
            CGPoint(x: 58, y: 102),
            CGPoint(x: 104, y: 75),
            CGPoint(x: 58, y: 48),
        ])
        return path
    }

    // MARK: - Wordmark

    private var wordmark: some View {
        let letters = Array("AnyStream")
        return HStack(spacing: 0) {
            ForEach(Array(letters.enumerated()), id: \.offset) { index, letter in
                Text(String(letter))
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .foregroundStyle(
                        index < 3
                            ? LinearGradient(colors: [glowColors[0], glowColors[1]], startPoint: .leading, endPoint: .trailing)
                            : LinearGradient(colors: [Color.white], startPoint: .leading, endPoint: .trailing)
                    )
                    .shadow(color: glowColors[0].opacity(lettersIn ? 0.55 : 0), radius: 14)
                    .opacity(lettersIn ? 1 : 0)
                    .blur(radius: lettersIn ? 0 : 10)
                    .offset(y: lettersIn ? 0 : 18)
                    .animation(
                        .spring(response: 0.55, dampingFraction: 0.72)
                            .delay(0.55 + Double(index) * 0.07),
                        value: lettersIn
                    )
            }
        }
        // Moving shine sweep across the wordmark.
        .overlay {
            Text("AnyStream")
                .font(.system(size: 52, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .blur(radius: 1)
                .mask(
                    LinearGradient(
                        colors: [.clear, .white.opacity(0.7), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 120)
                    .offset(x: shine ? 340 : -340)
                )
                .opacity(lettersIn ? 1 : 0)
        }
        .accessibilityLabel("AnyStream")
    }

    private var tagline: some View {
        Text("Movies · Series · Anime")
            .font(.caption.weight(.semibold))
            .tracking(3)
            .foregroundStyle(.white.opacity(0.55))
            .opacity(lettersIn ? 1 : 0)
            .animation(.easeOut(duration: 0.6).delay(1.35), value: lettersIn)
    }

    private func startAnimation() {
        withAnimation(.easeInOut(duration: 0.9)) { drewMark = true }
        withAnimation(.easeOut(duration: 0.6).delay(0.85)) { filled = true }
        withAnimation(.easeIn(duration: 0.3).delay(0.6)) { lettersIn = true }
        withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true).delay(0.9)) {
            glowPulse = true
        }
        withAnimation(.easeInOut(duration: 1.4).delay(1.5)) { shine = true }
    }
}
