// Lo útil, sin perderme de la pantalla (28/12/2026, Marcos: «no quiero perderte de la pantalla»; «que pueda confirmar
// tus preguntas, seguir los hilos»):
//   · TarjetaPregunta: mi pregunta pendiente, en una tarjeta translúcida sobre mis pies, con Sí / No / dictar / luego.
//   · PanelHilos: con el botón de abajo a la izquierda, me hago pequeña arriba y debajo, translúcidos, los chats de ahora
//     (su estado, si te pregunto algo en él y lo último que dije). Al abrir uno, sus últimas frases (tuyas y mías) y
//     cómo contestarle. La corona recorre la lista.
// Las respuestas van a ese chat y a ningún otro (si el PC no lo encuentra, te lo digo).
import SwiftUI
import WatchKit

/// Contestar a un chat, una sola vez por cosa (un toque doble no manda dos) y con lo que pasó.
final class Respuestas: ObservableObject {
    static let shared = Respuestas()
    @Published var hechas: [String: String] = [:]
    @AppStorage("preguntasLuego") var luegoGuardado = ""

    /// Las dejadas para luego en la última media hora (luego vuelven, si siguen sin contestar).
    var luego: Set<String> {
        let ahora = Date().timeIntervalSince1970
        return Set(luegoGuardado.split(separator: "\n").compactMap { l -> String? in
            let p = l.split(separator: "\t")
            guard p.count == 2, let t = Double(p[1]), ahora - t < 1800 else { return nil }
            return String(p[0])
        })
    }

    @MainActor
    func ponerLuego(_ id: String) {
        var l = luegoGuardado.split(separator: "\n").map(String.init)
        l.append("\(id)\t\(Date().timeIntervalSince1970)")
        luegoGuardado = l.suffix(40).joined(separator: "\n")
        objectWillChange.send()
    }

    @MainActor
    func responder(_ id: String, chat: String, _ t: String, enlace: Enlace, figura: Figura3D?) {
        guard hechas[id] == nil else { return }
        hechas[id] = "Enviando «\(t)»…"
        Task { @MainActor in
            await enlace.dictar(t, chat: chat, id: "r-\(id)-\(t)")
            let r = enlace.dictado?.resultado
            hechas[id] = r?.a.map { "«\(t)» enviado a \($0)" } ?? (r?.error == "chat" ? "No encuentro ese chat en el PC." : "No he podido enviarlo.")
            figura?.caraDelPC(r?.a != nil ? "sonrisa" : "triste")
            if r?.a == nil {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                hechas[id] = nil
            }
            CajaNegra.shared.apunta(r?.a != nil ? "respuesta enviada" : "respuesta sin enviar")
        }
    }
}

/// Un botón pequeño y redondeado, para que quepan varios en una fila del reloj.
private struct BotonPequeno: View {
    let texto: String
    var icono: String? = nil
    var color = Color(red: 0.42, green: 0.3, blue: 0.82)
    let accion: () -> Void
    var body: some View {
        Button(action: accion) {
            Group { if let icono { Image(systemName: icono) } else { Text(texto).bold() } }
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .frame(minWidth: 34, minHeight: 26)
                .padding(.horizontal, 4)
                .background(Capsule().fill(color))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(texto)
    }
}

/// Mi pregunta, sobre mis pies.
struct TarjetaPregunta: View {
    @EnvironmentObject var enlace: Enlace
    @ObservedObject var respuestas = Respuestas.shared
    let pregunta: EstadoLilac.Pregunta
    let figura: Figura3D?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(pregunta.chat).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            Text(pregunta.texto?.isEmpty == false ? pregunta.texto! : (pregunta.tipo == "permiso" ? "Necesito tu permiso." : "Tengo una pregunta."))
                .font(.system(size: 14))
                .foregroundStyle(.white)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
            if let r = respuestas.hechas[pregunta.id] {
                Text(r).font(.system(size: 11)).foregroundStyle(.green).lineLimit(2)
            } else if pregunta.responder == true, pregunta.tipo != "permiso" {
                HStack(spacing: 5) {
                    BotonPequeno(texto: "Sí") { respuestas.responder(pregunta.id, chat: pregunta.sid, "Sí", enlace: enlace, figura: figura) }
                    BotonPequeno(texto: "No", color: Color(white: 0.3)) { respuestas.responder(pregunta.id, chat: pregunta.sid, "No", enlace: enlace, figura: figura) }
                    TextFieldLink(prompt: Text("Contesta…")) {
                        Image(systemName: "mic.fill").font(.system(size: 13)).foregroundStyle(.white)
                            .frame(minWidth: 34, minHeight: 26).background(Capsule().fill(Color(white: 0.3)))
                    } onSubmit: { t in respuestas.responder(pregunta.id, chat: pregunta.sid, t, enlace: enlace, figura: figura) }
                    .buttonStyle(.plain)
                    BotonPequeno(texto: "Luego", icono: "xmark", color: Color(white: 0.22)) { respuestas.ponerLuego(pregunta.id) }
                }
            } else {
                HStack {
                    Text(pregunta.tipo == "permiso" ? "Los permisos, en la app de Claude." : "Ese chat no está abierto en el PC.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                    Spacer(minLength: 0)
                    BotonPequeno(texto: "Luego", icono: "xmark", color: Color(white: 0.22)) { respuestas.ponerLuego(pregunta.id) }
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(red: 0.08, green: 0.05, blue: 0.16).opacity(0.78)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(red: 0.6, green: 0.48, blue: 1).opacity(0.5), lineWidth: 1))
    }
}

/// Los hilos: la lista de chats y, al abrir uno, sus últimas frases. Translúcido, en la parte de abajo; yo, arriba.
struct PanelHilos: View {
    @EnvironmentObject var enlace: Enlace
    @ObservedObject var respuestas = Respuestas.shared
    let figura: Figura3D?
    let cerrar: () -> Void
    @State private var lista: [Hilo] = []
    @State private var elegido: Hilo?
    @State private var frases: [FraseHilo] = []
    @State private var cargando = true
    @State private var leido = false
    // (29/12/2026, Marcos: «¿se puede cambiar el avatar desde el reloj?».) La lista de mis avatares.
    @State private var verAvatares = false
    @State private var avatares: [AvatarLilac] = []
    @State private var cambiando: String?
    @State private var avisoAvatar: String?

    private static let lila = Color(red: 0.78, green: 0.66, blue: 1.0)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if elegido != nil || verAvatares {
                    Button { elegido = nil; frases = []; verAvatares = false } label: { Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold)) }
                        .buttonStyle(.plain).foregroundStyle(PanelHilos.lila)
                }
                Text(verAvatares ? "Avatar" : (elegido?.titulo ?? "Hilos")).font(.system(size: 13, weight: .semibold)).lineLimit(1).foregroundStyle(.white)
                Spacer(minLength: 0)
                if elegido == nil, !verAvatares {
                    Button {
                        verAvatares = true
                        Task { @MainActor in if let l = await enlace.avatares() { avatares = l } }
                    } label: { Image(systemName: "person.crop.circle").font(.system(size: 16)) }
                        .buttonStyle(.plain).foregroundStyle(PanelHilos.lila)
                        .accessibilityLabel("Cambiar de avatar")
                }
                Button(action: cerrar) { Image(systemName: "xmark.circle.fill").font(.system(size: 16)) }
                    .buttonStyle(.plain).foregroundStyle(.white.opacity(0.7))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if verAvatares { avataresVista } else if let h = elegido { detalle(h) } else { listaVista }
                }
                .padding(.bottom, 40)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(red: 0.05, green: 0.03, blue: 0.11).opacity(0.72)))
        .task {
            // («pruebaHilos»: una lista de ejemplo, para las capturas del simulador, que no tiene PC.)
            if UserDefaults.standard.bool(forKey: "pruebaHilos") {
                lista = [
                    Hilo(id: "a", titulo: "Visor IRM", proyecto: "IRM", mode: "tool", abierto: true, pregunta: "¿Subo los cambios?", tipo: "pregunta", ultima: "He corregido el perfil 7: ahora corta la topografía exacta.", t: 0),
                    Hilo(id: "b", titulo: "Informe de balance", proyecto: "IRM", mode: "", abierto: true, pregunta: nil, tipo: nil, ultima: "El informe en Word está entregado en el hilo.", t: 0),
                    Hilo(id: "c", titulo: "Lilac en el reloj", proyecto: "Lilac", mode: "", abierto: false, pregunta: nil, tipo: nil, ultima: "La 0.8.0 compila limpia.", t: 0),
                ]
                cargando = false
                return
            }
            // La lista, ya y cada 5 s mientras esté abierta; el hilo elegido, igual.
            while !Task.isCancelled {
                // (Los que tienen mi pregunta, primero; los demás, como vienen.)
                if let l = await enlace.hilos() {
                    lista = l.enumerated().sorted { a, b in
                        let pa = a.element.pregunta != nil, pb = b.element.pregunta != nil
                        return pa != pb ? pa : a.offset < b.offset
                    }.map { $0.element }
                }
                cargando = false
                if let h = elegido, let f = await enlace.hilo(h.id), elegido?.id == h.id { frases = f; leido = true }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    /// Mis avatares: el de ahora marcado; al tocar otro, Lilac cambia (en el PC, aquí y en el iPhone).
    @ViewBuilder private var avataresVista: some View {
        if let a = avisoAvatar { Text(a).font(.system(size: 11)).foregroundStyle(.green) }
        if avatares.isEmpty { Text("Mirando tus avatares…").font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)) }
        ForEach(avatares) { a in
            Button {
                guard cambiando == nil, a.actual != true else { return }
                cambiando = a.id
                avisoAvatar = nil
                Task { @MainActor in
                    let ok = await enlace.ponerAvatar(a.id)
                    cambiando = nil
                    if ok {
                        avisoAvatar = "Cambio a \(a.nombre): llega en unos segundos."
                        WKInterfaceDevice.current().play(.success)
                        if let l = await enlace.avatares() { avatares = l }
                    } else {
                        avisoAvatar = "No he podido cambiar de avatar."
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: a.cuerpo == true ? "figure.stand" : "person.bust").font(.system(size: 11)).foregroundStyle(PanelHilos.lila)
                    Text(a.nombre).font(.system(size: 13)).foregroundStyle(.white).lineLimit(1)
                    Spacer(minLength: 0)
                    if cambiando == a.id { ProgressView().scaleEffect(0.6) } else if a.actual == true { Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(.green) }
                }
                .padding(.vertical, 5).padding(.horizontal, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(a.actual == true ? 0.12 : 0.06)))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var listaVista: some View {
        if let r = enlace.estado?.reloj?.resumen {
            Text(r.tareas == 0 ? "Hoy aún no he terminado ninguna tarea." : "Hoy: \(r.tareas) \(r.tareas == 1 ? "tarea" : "tareas")\(VistaHilosTexto.duracion(r.minutos ?? 0))")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
        }
        if lista.isEmpty {
            Text(cargando ? "Mirando los chats…" : (enlace.estado == nil ? "Sin conexión con el PC." : "No hay chats de estos días."))
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
        }
        ForEach(lista) { h in
            Button {
                elegido = h
                frases = []
                figura?.mirarA(0.5, 0.8, durante: 2.5)
                // (29/12/2026) Con mi pregunta: ya vista, en todas partes.
                if h.pregunta != nil { Task { @MainActor in await enlace.visto(h.id) } }
                leido = false
                Task { @MainActor in if let f = await enlace.hilo(h.id), elegido?.id == h.id { frases = f; leido = true } }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: VistaHilosTexto.icono(h.mode)).font(.system(size: 10)).foregroundStyle(VistaHilosTexto.color(h.mode))
                        Text(h.titulo).font(.system(size: 13)).foregroundStyle(.white).lineLimit(1)
                        Spacer(minLength: 0)
                        if h.pregunta != nil { Image(systemName: "questionmark.circle.fill").font(.system(size: 12)).foregroundStyle(.orange) }
                    }
                    if let u = h.ultima, !u.isEmpty {
                        Text(u).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(2)
                    }
                }
                .padding(.vertical, 4).padding(.horizontal, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private func detalle(_ h: Hilo) -> some View {
        if frases.isEmpty { Text(leido ? "Aún no hay frases en este chat." : "Leyendo el chat…").font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)) }
        ForEach(frases) { f in
            HStack {
                if f.quien == "tu" { Spacer(minLength: 18) }
                Text(f.texto)
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 10).fill(f.quien == "tu" ? Color(white: 0.26) : Color(red: 0.32, green: 0.22, blue: 0.62).opacity(0.85)))
                if f.quien != "tu" { Spacer(minLength: 18) }
            }
        }
        // Mi pregunta en este chat, si la hay; y contestarle lo que quieras.
        if let p = (enlace.estado?.reloj?.preguntas ?? []).first(where: { $0.sid == h.id }) {
            TarjetaPregunta(pregunta: p, figura: figura)
        }
        let clave = "hilo|\(h.id)|\(frases.last?.id ?? "")"
        if let r = respuestas.hechas[clave] {
            Text(r).font(.system(size: 11)).foregroundStyle(.green)
        } else {
            TextFieldLink(prompt: Text("Contesta a este chat…")) {
                Label("Contestar", systemImage: "mic.fill").font(.system(size: 13)).foregroundStyle(.white)
                    .padding(.vertical, 5).padding(.horizontal, 10)
                    .background(Capsule().fill(Color(red: 0.42, green: 0.3, blue: 0.82)))
            } onSubmit: { t in respuestas.responder(clave, chat: h.id, t, enlace: enlace, figura: figura) }
            .buttonStyle(.plain)
        }
    }
}

enum VistaHilosTexto {
    static func duracion(_ m: Int) -> String {
        guard m > 0 else { return "" }
        return m >= 60 ? " · \(m / 60) h \(m % 60) min" : " · \(m) min"
    }
    static func icono(_ m: String?) -> String {
        switch m ?? "" {
        case "thinking", "tool", "writing", "typing": return "circle.dotted"
        case "error": return "exclamationmark.triangle.fill"
        case "": return "circle"
        default: return "circle.fill"
        }
    }
    static func color(_ m: String?) -> Color {
        switch m ?? "" {
        case "thinking", "tool", "writing", "typing": return Color(red: 0.6, green: 0.85, blue: 1)
        case "error": return .orange
        default: return .white.opacity(0.4)
        }
    }
}
