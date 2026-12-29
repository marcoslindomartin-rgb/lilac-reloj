// Mis widgets del iPhone desde la app (29/12/2026):
//   · EscritorWidget: con cada estado que llega del PC (VigiaMovil, cada 2 s mientras la app vive), lo que enseñan los
//     widgets, al grupo de apps (DatosWidget). iOS da pocas recargas al día, así que solo se piden cuando cambia algo
//     que se ve: mis preguntas (o mi cara), al momento; lo demás (la frase, mi día), como mucho cada 10 min; y, si nada
//     cambia, una cada hora y media, para que no digan «Hace rato que no sé del PC» mientras sí sé. Al salir de la app,
//     lo que quedara pendiente.
//   · PeticionFlotante: lilacreloj://flotante y el botón «Lilac» del centro de control: la ventana flotante en cuanto
//     se pueda.
//   · VistaPreviaWidgets: (pruebas del simulador) los widgets dibujados dentro de la app, para verlos en una captura.
import SwiftUI
import UIKit
import WidgetKit

@MainActor
enum EscritorWidget {
    /// Lo que tienen ahora los widgets (lo de la última recarga, o lo que había en el grupo al abrir la app).
    private static var mostrado: DatosWidget?
    private static var leido = false
    /// Lo último que sé (puede estar esperando su recarga) y lo último escrito en el grupo.
    private static var ultimo: DatosWidget?
    private static var escrito: DatosWidget?
    private static var cuandoRecarga = Date.distantPast

    /// Lo que enseñan los widgets con este estado.
    static func datos(_ e: EstadoLilac, hora: Date = Date()) -> DatosWidget {
        let ps = (e.reloj?.preguntas ?? []).sorted { $0.at > $1.at }
        let p = ps.first
        let texto = p.map { p -> String in
            let t = (p.texto ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? (p.tipo == "permiso" ? "Necesito tu permiso." : "Tengo una pregunta.") : String(t.prefix(200))
        }
        let r = e.reloj?.resumen
        return DatosWidget(frase: Lilac.frase(e), modo: e.estado?.mode ?? "idle", preguntas: ps.count, pregunta: texto,
                           chat: p.map { String($0.chat.prefix(60)) }, sid: p?.sid, tareas: r?.tareas, minutos: r?.minutos,
                           hora: hora, cara: UserDefaults.standard.string(forKey: CaraIsla.claveCara))
    }

    /// Un estado nuevo del PC.
    static func recibir(_ e: EstadoLilac) {
        let ahora = Date()
        let d = datos(e, hora: ahora)
        ultimo = d
        if !leido {
            leido = true
            mostrado = DatosWidget.leer()
        }
        // (Al grupo, si cambia algo o cada 5 min: si iOS dibuja los widgets por su cuenta, que lean lo de ahora.)
        let alDia = escrito.map { $0.mismoQue(d) && ahora.timeIntervalSince($0.hora) < 300 } ?? false
        if !alDia {
            d.escribir()
            escrito = d
        }
        guard let m = mostrado else { recargar(d, ahora); return }
        let cambianPreguntas = d.preguntas != m.preguntas || d.sid != m.sid || d.pregunta != m.pregunta
        let cambiaCara = d.cara != m.cara
        // (Antes de que digan «hace rato», o si ya lo dicen; y el primer estado del día.)
        let latido = ahora.timeIntervalSince(m.hora) > 5400
        let otroDia = !Calendar.current.isDate(m.hora, inSameDayAs: ahora)
        let loDemas = !d.mismoQue(m) && ahora.timeIntervalSince(cuandoRecarga) >= 600
        if cambianPreguntas || cambiaCara || latido || otroDia || loDemas { recargar(d, ahora) }
    }

    /// Al salir de la app: lo que quedara por enseñar (con la app aún delante, la recarga no gasta de las del día).
    static func alSalir() {
        guard let d = ultimo, let m = mostrado, !d.mismoQue(m) else { return }
        recargar(d, Date())
    }

    private static func recargar(_ d: DatosWidget, _ ahora: Date) {
        if escrito != d {
            d.escribir()
            escrito = d
        }
        mostrado = d
        cuandoRecarga = ahora
        for k in TiposWidget.todos { WidgetCenter.shared.reloadTimelines(ofKind: k) }
        NSLog("LilacFlotante: widgets al día (%ld preguntas, «%@»)", d.preguntas, d.frase)
    }
}

/// lilacreloj://flotante y el botón «Lilac» del centro de control: abrir la ventana flotante en cuanto se pueda (con la
/// app delante y yo ya en la capa de arriba; iOS no deja abrirla antes). Si en 20 s no se puede, lo digo.
@MainActor
final class PeticionFlotante {
    static let shared = PeticionFlotante()
    private var tarea: Task<Void, Never>?

    func pedir() {
        tarea?.cancel()
        NSLog("LilacFlotante: piden la ventana flotante (control o enlace)")
        tarea = Task { @MainActor in
            for _ in 0..<40 {
                if Task.isCancelled { return }
                let f = Flotante.shared
                if f.activa { return }
                if UIApplication.shared.applicationState == .active, f.posible {
                    f.alternar()
                    return
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            Flotante.shared.aviso = "No he podido abrir la ventana flotante sola: toca «Flotante»."
        }
    }

    /// Si el control lo pidió desde la extensión (queda en el grupo de apps), y hace menos de un minuto.
    func recoger() {
        guard let a = DatosWidget.almacen, let t = a.object(forKey: AbrirFlotanteLilac.clavePedido) as? Double else { return }
        a.removeObject(forKey: AbrirFlotanteLilac.clavePedido)
        if Date().timeIntervalSince1970 - t < 60 { pedir() }
    }
}

/// (Pruebas) Los widgets como se ven en la pantalla de inicio y en la bloqueada: con lo que sé ahora del PC, sin
/// preguntas y como se ven pasadas 2 h sin noticias.
struct VistaPreviaWidgets: View {
    @ObservedObject private var vigia = VigiaMovil.shared
    @Environment(\.dismiss) private var cerrar

    private var real: DatosWidget { vigia.estado.map { EscritorWidget.datos($0) } ?? DatosWidget.leer() ?? .ejemplo }

    private var sinPregunta: DatosWidget {
        var d = real
        d.preguntas = 0
        d.pregunta = nil
        d.chat = nil
        d.sid = nil
        return d
    }

    var body: some View {
        let ahora = Date()
        let fresca = EntradaLilac(date: ahora, datos: real)
        let vieja = EntradaLilac(date: ahora.addingTimeInterval(DatosWidget.caduca + 600), datos: real)
        let libre = EntradaLilac(date: ahora, datos: sinPregunta)
        ZStack {
            LinearGradient(colors: [Color(red: 0.2, green: 0.25, blue: 0.45), Color(red: 0.45, green: 0.3, blue: 0.55)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 10) {
                    Button("Widgets (vista previa de pruebas)") { cerrar() }
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    HStack(spacing: 14) {
                        caja(.systemSmall, fresca)
                        caja(.systemSmall, vieja)
                    }
                    caja(.systemMedium, fresca)
                    caja(.systemMedium, libre)
                    HStack(spacing: 12) {
                        caja(.accessoryCircular, fresca)
                        caja(.accessoryRectangular, fresca)
                    }
                    HStack(spacing: 12) {
                        caja(.accessoryCircular, libre)
                        caja(.accessoryRectangular, vieja)
                    }
                    caja(.accessoryInline, fresca)
                    caja(.accessoryInline, libre)
                }
                .padding(.vertical, 8)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private func caja(_ f: WidgetFamily, _ e: EntradaLilac) -> some View {
        switch f {
        case .systemSmall, .systemMedium:
            VistaWidgetLilac(entrada: e, familia: f)
                .padding(14)
                .frame(width: f == .systemSmall ? 158 : 338, height: 158)
                .background(FondoWidget())
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        case .accessoryInline:
            VistaWidgetLilac(entrada: e, familia: f)
                .font(.subheadline)
                .lineLimit(1)
                .foregroundStyle(.white)
                .frame(width: 320, height: 20)
        default:
            VistaWidgetLilac(entrada: e, familia: f)
                .foregroundStyle(.white)
                .padding(f == .accessoryCircular ? 0 : 6)
                .frame(width: f == .accessoryCircular ? 72 : 172, height: 72)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}
