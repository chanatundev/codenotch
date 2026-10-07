import SwiftUI

/// A short burst around the notch when a provider's usage window resets.
struct ConfettiView: View {
    let onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animate = false

    private struct Particle: Identifiable {
        let id = UUID()
        let color: Color
        let x: CGFloat
        let y: CGFloat
        let rotation: Double
        let scale: CGFloat
    }

    private let particles: [Particle] = {
        let colors = [Palette.ample, Palette.watch, Palette.critical,
                      Palette.generationFast, Color.mint, Color.purple]
        return (0..<28).map { _ in
            let angle = Double.random(in: 0...(2 * .pi))
            let distance = CGFloat.random(in: 42...132)
            return Particle(
                color: colors.randomElement() ?? Palette.ample,
                x: cos(angle) * distance,
                y: sin(angle) * distance + CGFloat.random(in: 16...52),
                rotation: Double.random(in: 180...720),
                scale: CGFloat.random(in: 0.65...1.15)
            )
        }
    }()

    var body: some View {
        Group {
            if reduceMotion {
                Color.clear
                    .onAppear(perform: onFinished)
            } else {
                ZStack {
                    ForEach(particles) { particle in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(particle.color)
                            .frame(width: 7 * particle.scale, height: 4 * particle.scale)
                            .offset(x: animate ? particle.x : 0,
                                    y: animate ? particle.y : 0)
                            .rotationEffect(.degrees(animate ? particle.rotation : 0))
                            .opacity(animate ? 0 : 1)
                    }
                }
                .onAppear {
                    withAnimation(.easeOut(duration: 1.45)) { animate = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.55, execute: onFinished)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
