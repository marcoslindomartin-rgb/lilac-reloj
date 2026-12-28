// Lo de debajo de mí (28/12/2026, Marcos «aplica todas»): qué hago, cómo va el día y mis preguntas sin contestar.
// A cada pregunta le contestas desde aquí: «Sí», «No», dictando, o «Luego» (la escondo hasta que haya otra). La
// respuesta va a ese chat y a ningún otro (si el PC no lo encuentra, te lo digo). Se abre con el botón de abajo a
// la izquierda.
import SwiftUI

struct VistaResumen: View {
    @EnvironmentObject var enlace: Enlace
    @AppStorage("preguntasLuego") private var luegoGuardado = ""
    @State private var enviado: [String: String] = [:]

    private var luego: Set<String> { Set(luegoGuardado.split(separator: "\n").map(String.init)) }

    var body: some View {
        let r = enlace.estado?.reloj
        let ps = (r?.preguntas ?? []).filter { !luego.contains($0.id) }
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Ahora").font(.headline)
                Text(Lilac.frase(enlace.estado)).font(.footnote)
                if let res = r?.resumen {
                    Text(res.tareas == 0 ? "Hoy aún no he terminado ninguna tarea." : "Hoy: \(res.tareas) \(res.tareas == 1 ? "tarea" : "tareas")\(VistaResumen.duracion(res.minutos ?? 0))")
                        .font(.footnote)
                    if let h = res.haciendo, !h.isEmpty { Text("Trabajando en \(h.joined(separator: ", "))").font(.footnote) }
                    if let e = res.errores, e > 0 { Text(e == 1 ? "Un error hoy." : "\(e) errores hoy.").font(.footnote).foregroundStyle(.orange) }
                } else if enlace.estado == nil {
                    Text("Sin conexión con el PC: lo de hoy no lo sé.").font(.footnote).foregroundStyle(.secondary)
                }
                Divider()
                Text(ps.isEmpty ? "No te he dejado ninguna pregunta." : "Te pregunté").font(.headline)
                ForEach(ps) { p in pregunta(p) }
            }
            .padding(.horizontal, 4)
        }
    }

    @ViewBuilder private func pregunta(_ p: EstadoLilac.Pregunta) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(p.chat).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            Text(p.texto?.isEmpty == false ? p.texto! : (p.tipo == "permiso" ? "Necesito tu permiso." : "Tengo una pregunta."))
                .font(.footnote)
            if let e = enviado[p.id] {
                Text(e).font(.caption2).foregroundStyle(.green)
            } else if p.responder == true {
                HStack(spacing: 6) {
                    Button("Sí") { responder(p, "Sí") }.buttonStyle(.bordered)
                    Button("No") { responder(p, "No") }.buttonStyle(.bordered)
                }
                HStack(spacing: 6) {
                    TextFieldLink(prompt: Text("Contesta…")) {
                        Label("Dictar", systemImage: "mic.fill").labelStyle(.iconOnly)
                    } onSubmit: { t in responder(p, t) }
                    .buttonStyle(.bordered)
                    Button("Luego") { ponerLuego(p.id) }.buttonStyle(.bordered)
                }
            } else {
                Text("Ese chat no está abierto en el PC: contéstame allí.").font(.caption2).foregroundStyle(.secondary)
                Button("Luego") { ponerLuego(p.id) }.buttonStyle(.bordered)
            }
        }
        .padding(6)
        .background(Color(red: 0.2, green: 0.14, blue: 0.38).opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
    }

    private func responder(_ p: EstadoLilac.Pregunta, _ t: String) {
        // (Un toque doble no manda dos respuestas: la primera deja «Enviando…» y las siguientes no hacen nada.)
        guard enviado[p.id] == nil else { return }
        enviado[p.id] = "Enviando «\(t)»…"
        Task { @MainActor in
            await enlace.dictar(t, chat: p.sid)
            let r = enlace.dictado?.resultado
            enviado[p.id] = r?.a.map { "«\(t)» enviado a \($0)" } ?? (r?.error == "chat" ? "No encuentro ese chat en el PC." : "No he podido enviarlo.")
        }
    }

    private func ponerLuego(_ id: String) {
        var l = luegoGuardado.split(separator: "\n").map(String.init)
        l.append(id)
        luegoGuardado = l.suffix(30).joined(separator: "\n")
    }

    static func duracion(_ m: Int) -> String {
        guard m > 0 else { return "" }
        return m >= 60 ? " · \(m / 60) h \(m % 60) min" : " · \(m) min"
    }
}
