// Mientras no tengo aún el paquete de tu avatar: un orbe lila que respira, y cómo va.
import SwiftUI

struct Orbe: View {
    var texto: String
    var progreso: Double?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let pulso = 0.5 + 0.5 * sin(t * 1.6)
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(RadialGradient(colors: [Color(red: 0.85, green: 0.75, blue: 1.0), Color(red: 0.45, green: 0.25, blue: 0.85), .clear],
                                             center: .center, startRadius: 2, endRadius: 46 + 6 * pulso))
                        .frame(width: 100, height: 100)
                        .opacity(0.75 + 0.25 * pulso)
                    if let p = progreso {
                        Circle()
                            .trim(from: 0, to: max(0.02, min(1, p)))
                            .stroke(Color(red: 0.78, green: 0.66, blue: 1.0), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 84, height: 84)
                    }
                }
                Text(texto)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
