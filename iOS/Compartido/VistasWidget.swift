// Cómo se me ve en los widgets del iPhone (29/12/2026):
//   · pequeño (pantalla de inicio y StandBy): mi cara, lo que hago y un globo naranja con mis preguntas pendientes;
//   · mediano: además, mi pregunta más reciente y mi día (tareas y minutos);
//   · pantalla bloqueada: mi cara con el número (circular), la frase o la pregunta (rectangular) y una línea.
// Si hace más de 2 h que la app no sabe del PC, lo digo suave («Hace rato que no sé del PC»).
// Las usan la extensión (Actividad/WidgetsLilac.swift) y, en las pruebas, la app (para verlas en una captura); por eso
// la familia va como parámetro y no del entorno.
import SwiftUI
import UIKit
import WidgetKit

struct EntradaLilac: TimelineEntry {
    let date: Date
    let datos: DatosWidget?

    /// ¿Hace más de 2 h que no sé del PC (a la hora de esta entrada)?
    var viejos: Bool { datos.map { date.timeIntervalSince($0.hora) >= DatosWidget.caduca } ?? false }
    /// ¿Mi día es el de hoy? (Pasada la medianoche, las tareas de ayer no se enseñan.)
    var deHoy: Bool { datos.map { Calendar.current.isDate($0.hora, inSameDayAs: date) } ?? false }
    var modo: String { viejos ? "sin" : (datos?.modo ?? "idle") }
    var preguntas: Int { datos?.preguntas ?? 0 }

    /// (En StandBy y en la pila inteligente: con una pregunta mía, arriba.)
    var relevance: TimelineEntryRelevance? {
        guard datos != nil, !viejos else { return TimelineEntryRelevance(score: 0) }
        if preguntas > 0 { return TimelineEntryRelevance(score: 80) }
        return TimelineEntryRelevance(score: ["thinking", "tool", "typing", "writing"].contains(modo) ? 30 : 5)
    }

    /// Las entradas de ahora en adelante: ahora, cuando los datos pasen de 2 h y a medianoche (sin gastar recargas:
    /// cambian solas). Después, nada hasta que la app vuelva a avisar.
    static func linea(_ d: DatosWidget?, desde ahora: Date) -> [EntradaLilac] {
        var fechas = [ahora]
        if let d {
            let caduca = d.hora.addingTimeInterval(DatosWidget.caduca)
            if caduca > ahora { fechas.append(caduca) }
            let cal = Calendar.current
            if let manana = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: d.hora)), manana > ahora { fechas.append(manana) }
        }
        return fechas.sorted().map { EntradaLilac(date: $0, datos: d) }
    }

    static let ejemplo = EntradaLilac(date: Date(), datos: .ejemplo)
}

enum TextosWidget {
    static let viejos = "Hace rato que no sé del PC"
    static let sinDatos = "Ábreme en el iPhone para empezar"

    static func simbolo(_ modo: String) -> String {
        switch modo {
        case "thinking": return "sparkles"
        case "tool": return "hammer.fill"
        case "typing", "writing": return "pencil"
        case "done": return "checkmark"
        case "error": return "exclamationmark.triangle.fill"
        case "sin": return "wifi.slash"
        default: return "moon.zzz.fill"
        }
    }

    static func cuantas(_ n: Int) -> String { n == 1 ? "Te pregunto algo" : "\(n) preguntas para ti" }
}

/// El fondo de los de la pantalla de inicio (en los modos tintados de iOS 18, el sistema lo quita).
struct FondoWidget: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.2, green: 0.13, blue: 0.4), ColoresIsla.fondo], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Mi cara: la del avatar (la deja la app en el grupo de apps) o, sin ella, mi orbe.
struct CaraWidget: View {
    var modo: String
    var borde: CGFloat = 2

    var body: some View {
        if let img = CaraIsla.imagen() {
            imagen(img)
                .scaledToFill()
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(ColoresIsla.de(modo).opacity(0.9), lineWidth: borde))
                .aspectRatio(1, contentMode: .fit)
        } else {
            OrbeIsla(modo: modo)
        }
    }

    /// (iOS 18, pantalla de inicio tintada: mi cara, en color igualmente.)
    @ViewBuilder private func imagen(_ img: UIImage) -> some View {
        if #available(iOS 18.0, *) {
            Image(uiImage: img).resizable().widgetAccentedRenderingMode(.fullColor)
        } else {
            Image(uiImage: img).resizable()
        }
    }
}

/// El globo naranja con cuántas preguntas mías esperan.
struct GloboPreguntas: View {
    let n: Int
    var lado: CGFloat = 28

    var body: some View {
        ZStack {
            Image(systemName: "bubble.left.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Color.orange)
            Text(n > 99 ? "99+" : "\(n)")
                .font(.system(size: lado * 0.46, weight: .heavy, design: .rounded))
                .foregroundStyle(.black)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, lado * 0.12)
                .offset(y: -lado * 0.07)
        }
        .frame(width: lado, height: lado)
        .shadow(color: .black.opacity(0.4), radius: 1.5, y: 1)
    }
}

/// El que toca por familia.
struct VistaWidgetLilac: View {
    let entrada: EntradaLilac
    let familia: WidgetFamily

    var body: some View {
        switch familia {
        case .systemMedium: WidgetMedianoLilac(e: entrada)
        case .accessoryCircular: WidgetCircularLilac(e: entrada)
        case .accessoryRectangular: WidgetRectangularLilac(e: entrada)
        case .accessoryInline: WidgetEnLineaLilac(e: entrada)
        default: WidgetPequenoLilac(e: entrada)
        }
    }
}

/// Mi cara con el globo encima, a la derecha.
struct CaraConGlobo: View {
    let e: EntradaLilac
    var lado: CGFloat

    var body: some View {
        CaraWidget(modo: e.modo)
            .frame(width: lado, height: lado)
            .overlay(alignment: .topTrailing) {
                if e.preguntas > 0 { GloboPreguntas(n: e.preguntas, lado: lado * 0.5).offset(x: lado * 0.2, y: -lado * 0.1) }
            }
    }
}

struct WidgetPequenoLilac: View {
    let e: EntradaLilac

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 0) {
                CaraConGlobo(e: e, lado: 60)
                Spacer(minLength: 0)
                Image(systemName: TextosWidget.simbolo(e.modo))
                    .font(.footnote)
                    .foregroundStyle(ColoresIsla.de(e.modo))
            }
            Spacer(minLength: 0)
            Text(e.datos?.frase ?? TextosWidget.sinDatos)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(e.viejos ? 2 : 3)
                .minimumScaleFactor(0.8)
            if e.viejos {
                Text(TextosWidget.viejos)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct WidgetMedianoLilac: View {
    let e: EntradaLilac

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                CaraConGlobo(e: e, lado: 66)
                Spacer(minLength: 0)
                Text(e.datos?.frase ?? TextosWidget.sinDatos)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
            }
            .frame(width: 116, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                pregunta
                Spacer(minLength: 0)
                pie
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var pregunta: some View {
        if let d = e.datos, d.preguntas > 0 {
            HStack(spacing: 4) {
                Image(systemName: "questionmark.bubble.fill").foregroundStyle(.orange)
                Text(d.preguntas > 1 ? "Te pregunto (\(d.preguntas) esperan)" : "Te pregunto")
                    .lineLimit(1)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white.opacity(0.8))
            if let c = d.chat, !c.isEmpty {
                Text(c)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Text(d.pregunta ?? "Tengo una pregunta.")
                .font(.footnote)
                .foregroundStyle(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.85)
        } else if e.datos != nil {
            Label("Nada pendiente para ti", systemImage: "checkmark.bubble")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    @ViewBuilder private var pie: some View {
        if e.viejos {
            Text(TextosWidget.viejos)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
        } else if let d = e.datos {
            HStack(spacing: 4) {
                if e.deHoy, let dia = d.dia { Text(dia).lineLimit(1).minimumScaleFactor(0.8) }
                Spacer(minLength: 0)
                Text(d.hora, style: .time)
            }
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.6))
        }
    }
}

struct WidgetCircularLilac: View {
    let e: EntradaLilac

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            CaraWidget(modo: e.modo, borde: 1.5).padding(4)
        }
        .overlay(alignment: .bottomTrailing) {
            if e.preguntas > 0 {
                Text(e.preguntas > 9 ? "9+" : "\(e.preguntas)")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(.black)
                    .frame(minWidth: 21, minHeight: 21)
                    .background(Circle().fill(Color.orange))
                    .widgetAccentable()
            }
        }
    }
}

struct WidgetRectangularLilac: View {
    let e: EntradaLilac

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                CaraWidget(modo: e.modo, borde: 1).frame(width: 18, height: 18)
                if e.preguntas > 0 {
                    Image(systemName: "questionmark.bubble.fill").widgetAccentable()
                    Text(e.preguntas > 1 ? "\(e.preguntas) preguntas" : "Te pregunto").lineLimit(1)
                } else {
                    Text("Lilac")
                }
            }
            .font(.headline)
            Text(texto)
                .font(.caption)
                .lineLimit(e.viejos ? 1 : 2)
            if e.viejos {
                Text(TextosWidget.viejos)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var texto: String {
        guard let d = e.datos else { return TextosWidget.sinDatos }
        if d.preguntas > 0 { return d.pregunta ?? "Tengo una pregunta." }
        return d.frase
    }
}

struct WidgetEnLineaLilac: View {
    let e: EntradaLilac

    var body: some View {
        Label(texto, systemImage: e.preguntas > 0 && !e.viejos ? "questionmark.bubble.fill" : TextosWidget.simbolo(e.modo))
    }

    private var texto: String {
        guard let d = e.datos else { return "Lilac: ábreme en el iPhone" }
        if e.viejos { return TextosWidget.viejos }
        if d.preguntas > 0 { return TextosWidget.cuantas(d.preguntas) }
        return d.frase
    }
}
