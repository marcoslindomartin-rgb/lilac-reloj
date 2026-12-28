// Mi cara en tu esfera: una complicación (circular, de esquina, rectangular o en línea; también sale en la
// pila inteligente). La cara es la del avatar que tengas puesto en el PC: la app del reloj la deja en el
// grupo de apps al recibir su paquete. Sin ella (aún no ha llegado, o la firma no da grupo), un orbe lila.
// Al tocarla se abre la app.
import WidgetKit
import SwiftUI
import UIKit

private let grupo = "group.com.lilac.reloj"

private func caras() -> [UIImage] {
    guard let c = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: grupo) else { return [] }
    return (0..<3).compactMap { UIImage(contentsOfFile: c.appendingPathComponent("cara_\($0).png").path) }
}

struct EntradaCara: TimelineEntry {
    let date: Date
    let imagen: UIImage?
    /// Lo que hago (la app del reloj lo deja en el grupo de apps); sin él, «Contigo».
    var frase: String = "Contigo"
}

private func frase() -> String {
    let f = UserDefaults(suiteName: grupo)?.string(forKey: "frase") ?? ""
    return f.isEmpty || f == "Sin conexión con el PC" ? "Contigo" : f
}

struct ProveedorCara: TimelineProvider {
    func placeholder(in context: Context) -> EntradaCara { EntradaCara(date: Date(), imagen: caras().first, frase: frase()) }

    func getSnapshot(in context: Context, completion: @escaping (EntradaCara) -> Void) {
        completion(placeholder(in: context))
    }

    /// Cada 15 minutos otra de las tres caras (respiro un poco distinta en cada una).
    func getTimeline(in context: Context, completion: @escaping (Timeline<EntradaCara>) -> Void) {
        let l = caras()
        let ahora = Date()
        let entradas = (0..<12).map { k in
            EntradaCara(date: ahora.addingTimeInterval(Double(k) * 900), imagen: l.isEmpty ? nil : l[k % l.count], frase: frase())
        }
        completion(Timeline(entries: entradas, policy: .atEnd))
    }
}

struct OrbePequeno: View {
    var body: some View {
        Circle().fill(RadialGradient(colors: [Color(red: 0.85, green: 0.75, blue: 1.0), Color(red: 0.45, green: 0.25, blue: 0.85), .black],
                                     center: .center, startRadius: 1, endRadius: 22))
    }
}

struct VistaCara: View {
    @Environment(\.widgetFamily) private var familia
    let entrada: EntradaCara

    @ViewBuilder private var cara: some View {
        if let img = entrada.imagen {
            Image(uiImage: img).resizable().scaledToFill()
        } else {
            OrbePequeno()
        }
    }

    var body: some View {
        switch familia {
        case .accessoryRectangular:
            HStack(spacing: 6) {
                cara.frame(width: 40, height: 40).clipShape(Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text("Lilac").font(.headline)
                    Text(entrada.frase).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
        case .accessoryInline:
            Text("Lilac")
        default:
            cara.clipShape(Circle())
        }
    }
}

@main
struct LilacComplicacion: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LilacCara", provider: ProveedorCara()) { entrada in
            VistaCara(entrada: entrada)
                .containerBackground(Color.black, for: .widget)
        }
        .configurationDisplayName("Lilac")
        .description("Mi cara en tu esfera.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}
