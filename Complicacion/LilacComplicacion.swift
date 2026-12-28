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
    /// (29/12/2026) Cuántas preguntas te tengo pendientes, y la primera.
    var preguntas: Int = 0
    var pregunta: String = ""
}

private func frase() -> String {
    let d = UserDefaults(suiteName: grupo)
    let f = d?.string(forKey: "frase") ?? ""
    // (Si hace más de 2 h que no sé nada del PC, no enseño una frase vieja.)
    let cuando = d?.double(forKey: "cuando") ?? 0
    if cuando > 0, Date().timeIntervalSince1970 - cuando > 7200 { return "Contigo" }
    return f.isEmpty || f == "Sin conexión con el PC" ? "Contigo" : f
}

private func pendientes() -> (Int, String) {
    let d = UserDefaults(suiteName: grupo)
    let cuando = d?.double(forKey: "cuando") ?? 0
    if cuando > 0, Date().timeIntervalSince1970 - cuando > 7200 { return (0, "") }
    return (d?.integer(forKey: "preguntas") ?? 0, d?.string(forKey: "pregunta") ?? "")
}

private func entrada(_ fecha: Date, _ img: UIImage?) -> EntradaCara {
    let (n, p) = pendientes()
    return EntradaCara(date: fecha, imagen: img, frase: frase(), preguntas: n, pregunta: p)
}

struct ProveedorCara: TimelineProvider {
    func placeholder(in context: Context) -> EntradaCara { entrada(Date(), caras().first) }

    func getSnapshot(in context: Context, completion: @escaping (EntradaCara) -> Void) {
        completion(placeholder(in: context))
    }

    /// Cada 15 minutos otra de las tres caras (respiro un poco distinta en cada una).
    func getTimeline(in context: Context, completion: @escaping (Timeline<EntradaCara>) -> Void) {
        let l = caras()
        let ahora = Date()
        let entradas = (0..<12).map { k in
            entrada(ahora.addingTimeInterval(Double(k) * 900), l.isEmpty ? nil : l[k % l.count])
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

    /// Un globo naranja con cuántas preguntas te tengo pendientes.
    @ViewBuilder private var globo: some View {
        if entrada.preguntas > 0 {
            Text("\(entrada.preguntas)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(minWidth: 15, minHeight: 15)
                .background(Circle().fill(Color.orange))
                .widgetAccentable()
        }
    }

    private var lineaCorta: String {
        entrada.preguntas == 1 ? "1 pregunta" : entrada.preguntas > 1 ? "\(entrada.preguntas) preguntas" : entrada.frase
    }

    var body: some View {
        switch familia {
        case .accessoryRectangular:
            HStack(spacing: 6) {
                cara.frame(width: 40, height: 40).clipShape(Circle())
                    .overlay(alignment: .topTrailing) { globo.offset(x: 3, y: -3) }
                VStack(alignment: .leading, spacing: 0) {
                    Text("Lilac").font(.headline)
                    if entrada.preguntas > 0 {
                        Text(entrada.pregunta.isEmpty ? lineaCorta : entrada.pregunta)
                            .font(.caption2).foregroundStyle(.orange).lineLimit(2)
                    } else {
                        Text(entrada.frase).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
        case .accessoryInline:
            Text(entrada.preguntas > 0 ? "Lilac · \(lineaCorta)" : "Lilac · \(entrada.frase)")
        case .accessoryCorner:
            cara.clipShape(Circle())
                .widgetLabel { Text(lineaCorta) }
        default:
            cara.clipShape(Circle())
                .overlay(alignment: .topTrailing) { globo }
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
