// Los hilos en el iPhone (29/12/2026), como en el reloj (Watch/VistaHilos.swift, que no se toca):
//   · arriba, mis preguntas sin contestar (de /m/estado?reloj=1), con «Sí», «No», contestar con lo que quieras (el
//     teclado tiene su dictado) o «Luego» (la escondo); un toque doble no manda dos respuestas;
//   · la lista de los chats de ahora (GET /m/reloj/hilos): título, proyecto, lo que hago en él, un icono naranja si te
//     pregunto algo y lo último que dije; (29/12/2026) los de la pregunta, primero;
//   · al tocar uno, sus últimas frases (GET /m/reloj/hilo?id=) en burbujas, las tuyas a la derecha y las mías a la
//     izquierda, y un campo para contestar a ESE chat («Enviado a…», o «No encuentro ese chat» si el PC no lo tiene).
// Se refresca cada 5 s mientras está en pantalla y al deslizar hacia abajo. Las respuestas van con Lilac.dictar (chat:
// el del hilo, y un id nuevo para que el PC no las lleve dos veces).
import SwiftUI

/// Lo contestado desde la app (una vez por pregunta) y lo dejado para luego.
@MainActor
final class RespuestasMovil: ObservableObject {
    static let shared = RespuestasMovil()
    struct Hecha {
        let texto: String
        let ok: Bool
    }
    @Published private(set) var hechas: [String: Hecha] = [:]
    @Published private(set) var luego: Set<String>
    private static let claveLuego = "preguntasLuegoMovil"

    init() {
        luego = Set((UserDefaults.standard.string(forKey: RespuestasMovil.claveLuego) ?? "").split(separator: "\n").map(String.init))
    }

    func ponerLuego(_ id: String) {
        luego.insert(id)
        UserDefaults.standard.set(Array(luego).suffix(40).joined(separator: "\n"), forKey: RespuestasMovil.claveLuego)
    }

    /// Una respuesta a una de mis preguntas: a su chat, una sola vez. Si no llega, a los 4 s se puede volver a intentar.
    func responder(_ p: EstadoLilac.Pregunta, _ texto: String) {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, hechas[p.id] == nil else { return }
        hechas[p.id] = Hecha(texto: "Enviando «\(t)»…", ok: true)
        Task { @MainActor in
            let base = UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? ""
            var r: Dictado?
            if !base.isEmpty { r = await Lilac.dictar(base, t, chat: p.sid, id: UUID().uuidString) }
            if let a = r?.a {
                hechas[p.id] = Hecha(texto: "«\(t)» enviado a \(a)", ok: true)
                // (Que la isla no la siga enseñando.)
                await ActividadMovil.shared.yaContestada(sid: p.sid, at: p.at)
            } else {
                hechas[p.id] = Hecha(texto: r?.error == "chat" ? "No encuentro ese chat en el PC." : "No he podido enviarlo.", ok: false)
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                hechas[p.id] = nil
            }
        }
    }
}

enum TextosHilos {
    static func modo(_ m: String?) -> String {
        switch m ?? "" {
        case "thinking": return "Pensando"
        case "tool": return "Trabajando"
        case "typing", "writing": return "Escribiendo"
        case "done": return "Terminado"
        case "error": return "Algo ha fallado"
        default: return "En reposo"
        }
    }

    static func icono(_ m: String?) -> String {
        switch m ?? "" {
        case "thinking": return "sparkles"
        case "tool": return "hammer.fill"
        case "typing", "writing": return "pencil"
        case "done": return "checkmark.circle.fill"
        case "error": return "exclamationmark.triangle.fill"
        default: return "circle"
        }
    }

    static func color(_ m: String?) -> Color {
        switch m ?? "" {
        case "thinking", "tool", "typing", "writing": return ColoresIsla.lila
        case "done": return Color(red: 0.35, green: 0.75, blue: 0.55)
        case "error": return .orange
        default: return .secondary
        }
    }

    /// «hace 5 min», si sé cuándo (en segundos o en milisegundos).
    static func cuando(_ t: Double?) -> String? {
        guard let t, t > 0 else { return nil }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f.localizedString(for: Date(timeIntervalSince1970: t > 1e12 ? t / 1000 : t), relativeTo: Date())
    }

    static func pregunta(_ p: EstadoLilac.Pregunta) -> String {
        if let t = p.texto, !t.isEmpty { return t }
        return p.tipo == "permiso" ? "Necesito tu permiso." : "Tengo una pregunta."
    }

    static func dia(_ r: EstadoLilac.Resumen) -> String {
        let m = r.minutos ?? 0
        let d = m <= 0 ? "" : m >= 60 ? " · \(m / 60) h \(m % 60) min" : " · \(m) min"
        return r.tareas == 0 ? "Hoy aún no he terminado ninguna tarea." + d : "Hoy: \(r.tareas) \(r.tareas == 1 ? "tarea" : "tareas")" + d
    }
}

/// Una pregunta mía: «Sí», «No», contestarme lo que quieras o «Luego».
struct TarjetaPreguntaMovil: View {
    @ObservedObject private var respuestas = RespuestasMovil.shared
    let pregunta: EstadoLilac.Pregunta
    @State private var texto = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "questionmark.bubble.fill").foregroundStyle(.orange)
                Text(pregunta.chat).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(TextosHilos.pregunta(pregunta))
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            if let h = respuestas.hechas[pregunta.id] {
                Text(h.texto).font(.footnote).foregroundStyle(h.ok ? Color.green : Color.orange)
            } else if pregunta.responder == true {
                HStack(spacing: 8) {
                    Button { respuestas.responder(pregunta, "Sí") } label: { Label("Sí", systemImage: "checkmark").foregroundStyle(.white) }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(red: 0.3, green: 0.65, blue: 0.45))
                    Button { respuestas.responder(pregunta, "No") } label: { Label("No", systemImage: "xmark") }
                        .buttonStyle(.bordered)
                    Spacer(minLength: 0)
                    Button("Luego") { respuestas.ponerLuego(pregunta.id) }
                        .buttonStyle(.borderless)
                        .font(.footnote)
                }
                HStack(spacing: 8) {
                    TextField("O contéstame lo que quieras…", text: $texto)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.send)
                        .onSubmit { respuestas.responder(pregunta, texto) }
                    Button { respuestas.responder(pregunta, texto) } label: { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                        .buttonStyle(.borderless)
                        .tint(ColoresIsla.lila)
                        .disabled(texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } else {
                HStack {
                    Text(pregunta.tipo == "permiso" ? "Los permisos, en la app de Claude." : "Ese chat no está abierto en el PC: contéstame allí.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Luego") { respuestas.ponerLuego(pregunta.id) }
                        .buttonStyle(.borderless)
                        .font(.footnote)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Un chat en la lista.
struct FilaHilo: View {
    let hilo: Hilo

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: TextosHilos.icono(hilo.mode))
                .foregroundStyle(TextosHilos.color(hilo.mode))
                .frame(width: 20)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(hilo.titulo).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                    Spacer(minLength: 0)
                    if hilo.pregunta != nil { Image(systemName: "questionmark.circle.fill").foregroundStyle(.orange) }
                }
                Text([hilo.proyecto, TextosHilos.modo(hilo.mode), hilo.abierto == false ? "cerrado en el PC" : nil, TextosHilos.cuando(hilo.t)]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let u = hilo.ultima, !u.isEmpty {
                    Text(u).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary).padding(.top, 4)
        }
        .contentShape(Rectangle())
    }
}

/// Una frase: las tuyas a la derecha, las mías a la izquierda.
struct BurbujaHilo: View {
    let frase: FraseHilo

    var body: some View {
        let tuya = frase.quien == "tu"
        HStack {
            if tuya { Spacer(minLength: 44) }
            Text(frase.texto)
                .font(.callout)
                .foregroundStyle(tuya ? Color.primary : Color.white)
                .textSelection(.enabled)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(tuya ? Color(uiColor: .secondarySystemBackground) : Color(red: 0.4, green: 0.29, blue: 0.78), in: RoundedRectangle(cornerRadius: 16))
            if !tuya { Spacer(minLength: 44) }
        }
    }
}

/// La pantalla de los hilos (en la app, bajo mi ventana pequeña: así la ventana flotante sigue pudiendo salir).
/// (29/12/2026) El hilo que pide abrir el aviso de la isla (lilacreloj://hilo/<id>).
final class PeticionHilo: ObservableObject {
    static let shared = PeticionHilo()
    @Published var sid: String?
}

struct VistaHilosMovil: View {
    @ObservedObject private var vigia = VigiaMovil.shared
    @ObservedObject private var respuestas = RespuestasMovil.shared
    @State private var lista: [Hilo] = []
    @State private var cargando = true
    @State private var sinConexion = false
    @State private var elegidoId: String?
    @State private var elegidoGuardado: Hilo?
    @State private var frases: [FraseHilo] = []
    @State private var texto = ""
    @State private var enviando = false
    @State private var resultado: (texto: String, ok: Bool)?

    private var dir: String { UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? "" }

    private var elegido: Hilo? {
        guard let id = elegidoId else { return nil }
        return lista.first { $0.id == id } ?? elegidoGuardado
    }

    private var preguntas: [EstadoLilac.Pregunta] {
        (vigia.estado?.reloj?.preguntas ?? []).filter { !respuestas.luego.contains($0.id) }.sorted { $0.at > $1.at }
    }

    /// (29/12/2026) Los chats con mi pregunta (los del icono naranja), primero; dentro de cada grupo, como los manda el PC.
    private var listaOrdenada: [Hilo] {
        lista.filter { $0.pregunta != nil } + lista.filter { $0.pregunta == nil }
    }

    var body: some View {
        Group {
            if let h = elegido { detalle(h) } else { listaVista }
        }
        .onReceive(PeticionHilo.shared.$sid) { s in
            guard let s else { return }
            PeticionHilo.shared.sid = nil
            // (29/12/2026) Vacío: la lista (lilacreloj://hilos, desde mis widgets sin pregunta).
            if s.isEmpty {
                elegidoId = nil
                frases = []
            } else {
                abrirPorId(s)
            }
        }
        .task(id: elegidoId) {
            // La lista y, si hay uno abierto, sus frases: ya y cada 5 s mientras se vea.
            while !Task.isCancelled {
                await cargar()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    private func cargar() async {
        let d = dir
        guard !d.isEmpty else { cargando = false; sinConexion = true; return }
        if let l = await Lilac.hilos(d) {
            lista = l
            sinConexion = false
            // (Pruebas del simulador: abrir uno sin tocar.)
            if let p = UserDefaults.standard.string(forKey: "pruebaHilo"), elegidoId == nil, let h = l.first(where: { $0.id == p }) {
                UserDefaults.standard.removeObject(forKey: "pruebaHilo")
                abrir(h)
            }
        } else {
            sinConexion = true
        }
        cargando = false
        if let id = elegidoId, let f = await Lilac.hilo(d, id), id == elegidoId { frases = f }
    }

    private func abrir(_ h: Hilo) {
        elegidoGuardado = h
        frases = []
        texto = ""
        resultado = nil
        elegidoId = h.id
        // (29/12/2026, Marcos: «el hilo pendiente no se actualiza una vez visto».) Abierto: mi pregunta, vista.
        if h.pregunta != nil {
            let d = dir
            Task { if await Lilac.visto(d, chat: h.id) { await cargar() } }
        }
    }

    /// Abrir un hilo por su id (desde el aviso de la isla): el de la lista o, si aún no está, uno provisional.
    private func abrirPorId(_ id: String) {
        if let h = lista.first(where: { $0.id == id }) { abrir(h); return }
        abrir(Hilo(id: id, titulo: "Chat", proyecto: nil, mode: nil, abierto: nil, pregunta: "", tipo: nil, ultima: nil, t: nil))
    }

    // MARK: La lista

    private var listaVista: some View {
        List {
            if !preguntas.isEmpty {
                Section("Te pregunto") {
                    ForEach(preguntas) { p in TarjetaPreguntaMovil(pregunta: p) }
                }
            }
            Section {
                if lista.isEmpty {
                    Text(cargando ? "Mirando los chats…" : sinConexion ? "Sin conexión con el PC." : "No hay chats de estos días.")
                        .foregroundStyle(.secondary)
                }
                ForEach(listaOrdenada) { h in
                    Button { abrir(h) } label: { FilaHilo(hilo: h) }
                        .buttonStyle(.plain)
                }
            } header: {
                Text("Mis chats")
            } footer: {
                if let r = vigia.estado?.reloj?.resumen { Text(TextosHilos.dia(r)) }
            }
        }
        .listStyle(.insetGrouped)
        // Deslizar hacia abajo: mis preguntas (el estado) y los chats, ya.
        .refreshable {
            await vigia.pedirYa()
            await cargar()
        }
    }

    // MARK: Un hilo

    private func detalle(_ h: Hilo) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { elegidoId = nil; frases = [] } label: { Label("Hilos", systemImage: "chevron.left") }
                VStack(alignment: .leading, spacing: 1) {
                    Text(h.titulo).font(.headline).lineLimit(1)
                    Text([h.proyecto, TextosHilos.modo(h.mode)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: TextosHilos.icono(h.mode)).foregroundStyle(TextosHilos.color(h.mode))
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            Divider()
            ScrollViewReader { sv in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if frases.isEmpty { Text("Leyendo el chat…").font(.footnote).foregroundStyle(.secondary).padding(.top, 20) }
                        ForEach(Array(frases.enumerated()), id: \.offset) { _, f in BurbujaHilo(frase: f) }
                        // Mi pregunta en este chat, si la hay.
                        if let p = (vigia.estado?.reloj?.preguntas ?? []).first(where: { $0.sid == h.id }) {
                            TarjetaPreguntaMovil(pregunta: p)
                                .padding(12)
                                .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                        }
                        Color.clear.frame(height: 1).id("fin")
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 10)
                }
                .scrollDismissesKeyboard(.interactively)
                // (29/12/2026) Deslizar hacia abajo: lo último de este chat y mi pregunta, ya.
                .refreshable {
                    await vigia.pedirYa()
                    if let f = await Lilac.hilo(dir, h.id), elegidoId == h.id { frases = f }
                }
                .onChange(of: frases) { _, _ in withAnimation { sv.scrollTo("fin", anchor: .bottom) } }
            }
            barra(h)
        }
    }

    /// Contestar a este chat (el teclado tiene su dictado).
    private func barra(_ h: Hilo) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let r = resultado {
                Text(r.texto).font(.caption).foregroundStyle(r.ok ? Color.green : Color.orange)
            }
            HStack(spacing: 8) {
                TextField("Contesta a este chat…", text: $texto, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.roundedBorder)
                Button { enviar(h) } label: {
                    Image(systemName: enviando ? "hourglass" : "arrow.up.circle.fill").font(.title)
                }
                .tint(ColoresIsla.lila)
                .disabled(enviando || texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func enviar(_ h: Hilo) {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        // (Mientras va una, no sale otra: un toque doble no la manda dos veces.)
        guard !t.isEmpty, !enviando else { return }
        enviando = true
        resultado = ("Enviando…", true)
        let d = dir
        Task { @MainActor in
            var r: Dictado?
            if !d.isEmpty { r = await Lilac.dictar(d, t, chat: h.id, id: UUID().uuidString) }
            enviando = false
            if let a = r?.a {
                resultado = ("Enviado a \(a)", true)
                texto = ""
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if elegidoId == h.id, let f = await Lilac.hilo(d, h.id) { frases = f }
            } else {
                resultado = (r?.error == "chat" ? "No encuentro ese chat en el PC." : "No he podido enviarlo.", false)
            }
        }
    }
}
