// Los hilos en el iPhone (29/12/2026), como en el reloj (Watch/VistaHilos.swift, que no se toca):
//   · arriba, mis preguntas sin contestar (de /m/estado?reloj=1), con «Sí», «No», contestar con lo que quieras (el
//     micro abre el campo: el teclado tiene su dictado) o «Luego» (la escondo); un toque doble no manda dos respuestas;
//   · la lista de los chats de ahora (GET /m/reloj/hilos): título, proyecto, lo que hago en él, un punto ámbar si te
//     pregunto algo y lo último que dije; los de la pregunta, primero; con buscador;
//   · al tocar uno, sus últimas frases (GET /m/reloj/hilo?id=) en burbujas, las tuyas a la derecha (gris oscuro) y las
//     mías a la izquierda (violeta), y un campo para contestar a ESE chat («Enviado a…», o «No encuentro ese chat» si
//     el PC no lo tiene). Abrir uno con mi pregunta la marca como vista (Lilac.visto).
// (29/12/2026, diseño nuevo, Marcos: «el interface es feísimo y básico») La pestaña «Hilos», oscura, con tarjetas; la
// lista la comparte con «Mis chats» de Inicio (AlmacenHilos).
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
        default: return "text.bubble.fill"
        }
    }

    static func color(_ m: String?) -> Color {
        switch m ?? "" {
        case "thinking", "tool", "typing", "writing": return Tema.lilaClaro
        case "done": return Tema.verdeClaro
        case "error": return Tema.rojo
        default: return Tema.secundario
        }
    }

    /// ¿Hago algo ahora en ese chat? (Su icono late.)
    static func vivo(_ m: String?) -> Bool { ["thinking", "tool", "typing", "writing"].contains(m ?? "") }

    /// «hace 5 min», si sé cuándo (en segundos o en milisegundos).
    static func cuando(_ t: Double?) -> String? {
        guard let t, t > 0 else { return nil }
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "es_ES")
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

/// Una pregunta mía, en ámbar: «Sí», «No», el micro (contéstame lo que quieras, con el dictado del teclado) o «Luego».
struct TarjetaPreguntaMovil: View {
    @ObservedObject private var respuestas = RespuestasMovil.shared
    let pregunta: EstadoLilac.Pregunta
    @State private var texto = ""
    @State private var escribir = false
    @FocusState private var foco: Bool

    init(pregunta: EstadoLilac.Pregunta) { self.pregunta = pregunta }

    private var forma: RoundedRectangle { RoundedRectangle(cornerRadius: 24, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: pregunta.tipo == "permiso" ? "hand.raised.fill" : "questionmark.bubble.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Tema.ambar)
                    .symbolEffect(.pulse, isActive: respuestas.hechas[pregunta.id] == nil)
                Text(pregunta.tipo == "permiso" ? "Necesito tu permiso" : "Te pregunto")
                    .font(Tema.letra(.subheadline, .bold))
                    .foregroundStyle(Tema.ambarTitulo)
                Spacer(minLength: 4)
                if let c = TextosHilos.cuando(pregunta.at) {
                    Text(c)
                        .font(Tema.letra(.caption))
                        .foregroundStyle(Tema.ambarTitulo.opacity(0.6))
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(TextosHilos.pregunta(pregunta))
                    .font(Tema.letra(.title3, .semibold))
                    .foregroundStyle(Tema.texto)
                    .fixedSize(horizontal: false, vertical: true)
                Text(pregunta.chat)
                    .font(Tema.letra(.footnote))
                    .foregroundStyle(Tema.ambarTitulo.opacity(0.65))
                    .lineLimit(1)
            }
            if let h = respuestas.hechas[pregunta.id] {
                Label(h.texto, systemImage: h.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(Tema.letra(.subheadline, .semibold))
                    .foregroundStyle(h.ok ? Tema.verdeClaro : Tema.ambarTitulo)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if pregunta.responder == true {
                botones
                if escribir { campo.transition(.move(edge: .top).combined(with: .opacity)) }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Label(pregunta.tipo == "permiso" ? "Los permisos, en la app de Claude." : "Ese chat no está abierto en el PC: contéstame allí.",
                          systemImage: "info.circle")
                        .font(Tema.letra(.footnote))
                        .foregroundStyle(Tema.ambarTitulo.opacity(0.75))
                    Spacer(minLength: 4)
                    luego
                }
            }
        }
        .padding(18)
        .background(forma.fill(LinearGradient(colors: [Color(hex: 0x36250F), Tema.ambarFondo], startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(forma.strokeBorder(Tema.ambar.opacity(0.3), lineWidth: 1))
        .shadow(color: Tema.ambar.opacity(0.12), radius: 18, y: 8)
        .animation(Tema.muelle, value: escribir)
        .animation(Tema.muelle, value: respuestas.hechas[pregunta.id]?.texto)
        .sensoryFeedback(.success, trigger: respuestas.hechas[pregunta.id]?.ok == true)
    }

    private var botones: some View {
        HStack(spacing: 10) {
            Button { respuestas.responder(pregunta, "Sí") } label: {
                Label("Sí", systemImage: "checkmark")
                    .font(Tema.letra(.body, .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Capsule().fill(Tema.verde))
            }
            Button { respuestas.responder(pregunta, "No") } label: {
                Label("No", systemImage: "xmark")
                    .font(Tema.letra(.body, .bold))
                    .foregroundStyle(Tema.texto)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
            }
            Button {
                escribir.toggle()
                foco = escribir
            } label: {
                Image(systemName: escribir ? "keyboard.chevron.compact.down" : "mic.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Tema.ambarTitulo)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(Tema.ambar.opacity(escribir ? 0.34 : 0.18)))
            }
            .accessibilityLabel("Contestar con lo que quieras")
            luego
        }
        .buttonStyle(EstiloPulsar())
    }

    private var luego: some View {
        Button("Luego") { withAnimation(Tema.muelle) { respuestas.ponerLuego(pregunta.id) } }
            .font(Tema.letra(.subheadline, .semibold))
            .foregroundStyle(Tema.ambarTitulo.opacity(0.75))
            .padding(.horizontal, 2)
            .buttonStyle(EstiloPulsar())
    }

    private var campo: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("", text: $texto, prompt: Text("Contéstame lo que quieras…").foregroundStyle(Tema.ambarTitulo.opacity(0.45)))
                    .focused($foco)
                    .font(Tema.letra(.body))
                    .foregroundStyle(Tema.texto)
                    .submitLabel(.send)
                    .onSubmit { responderTexto() }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.black.opacity(0.28)))
                Button { responderTexto() } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Tema.ambarFondo)
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(vacio ? Tema.ambarTitulo.opacity(0.3) : Tema.ambarTitulo))
                }
                .buttonStyle(EstiloPulsar())
                .disabled(vacio)
            }
            Label("Con el micro del teclado me lo puedes dictar.", systemImage: "mic")
                .font(Tema.letra(.caption))
                .foregroundStyle(Tema.ambarTitulo.opacity(0.55))
        }
    }

    private var vacio: Bool { texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func responderTexto() {
        guard !vacio else { return }
        foco = false
        respuestas.responder(pregunta, texto)
    }
}

/// Un chat en la lista: su icono, el título, el proyecto y cuándo; un punto ámbar si te pregunto algo y, en la lista
/// completa, lo último que dije.
struct FilaHilo: View {
    let hilo: Hilo
    var compacta = false

    private var subtitulo: String {
        [hilo.proyecto, hilo.abierto == false && !compacta ? "cerrado en el PC" : nil, TextosHilos.cuando(hilo.t)]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: compacta ? .center : .top, spacing: 12) {
            IconoModo(modo: hilo.mode, tamano: compacta ? 36 : 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(hilo.titulo)
                    .font(Tema.letra(.body, .semibold))
                    .foregroundStyle(Tema.texto)
                    .lineLimit(1)
                if !subtitulo.isEmpty {
                    Text(subtitulo)
                        .font(Tema.letra(.footnote))
                        .foregroundStyle(Tema.secundario)
                        .lineLimit(1)
                }
                if !compacta, let u = hilo.ultima, !u.isEmpty {
                    Text(u)
                        .font(Tema.letra(.subheadline))
                        .foregroundStyle(Tema.texto.opacity(0.7))
                        .lineLimit(2)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 4)
            if hilo.pregunta != nil { PuntoAmbar().padding(.top, compacta ? 0 : 6) }
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Tema.secundario.opacity(0.6))
                .padding(.top, compacta ? 0 : 6)
        }
        .contentShape(Rectangle())
    }
}

/// Una frase: las tuyas a la derecha, en gris oscuro; las mías a la izquierda, en violeta.
struct BurbujaHilo: View {
    let frase: FraseHilo

    var body: some View {
        let tuya = frase.quien == "tu"
        HStack {
            if tuya { Spacer(minLength: 52) }
            Text(frase.texto)
                .font(Tema.letra(.callout))
                .foregroundStyle(Tema.texto)
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: tuya ? 20 : 6,
                                                   bottomTrailingRadius: tuya ? 6 : 20, topTrailingRadius: 20, style: .continuous)
                    .fill(tuya ? Tema.burbujaTuya : Tema.burbujaMia))
            if !tuya { Spacer(minLength: 52) }
        }
    }
}

/// (29/12/2026) El hilo que pide abrir el aviso de la isla o un widget (lilacreloj://hilo/<id>), o una fila de «Mis
/// chats» en Inicio. Vacío: la lista.
final class PeticionHilo: ObservableObject {
    static let shared = PeticionHilo()
    @Published var sid: String?
}

/// (29/12/2026) La lista de mis chats, para Inicio («Mis chats») y para la pestaña Hilos: la piden las dos mientras se
/// ven (cada pocos segundos y al deslizar hacia abajo).
@MainActor
final class AlmacenHilos: ObservableObject {
    static let shared = AlmacenHilos()
    @Published private(set) var lista: [Hilo] = []
    @Published private(set) var cargando = true
    @Published private(set) var sinConexion = false
    private var enCurso = false

    var sinDireccion: Bool { (UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? "").isEmpty }

    /// Los chats con mi pregunta (los del punto ámbar), primero; dentro de cada grupo, como los manda el PC.
    var ordenada: [Hilo] { lista.filter { $0.pregunta != nil } + lista.filter { $0.pregunta == nil } }

    func cargar() async {
        let d = UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? ""
        guard !d.isEmpty else { cargando = false; sinConexion = true; return }
        guard !enCurso else { return }
        enCurso = true
        defer { enCurso = false }
        if let l = await Lilac.hilos(d) {
            if l != lista { withAnimation(Tema.muelle) { lista = l } }
            sinConexion = false
        } else {
            sinConexion = true
        }
        cargando = false
    }
}

/// La pestaña Hilos: mis preguntas, el buscador y la lista; al tocar un chat, sus frases y el campo para contestarle.
struct VistaHilosMovil: View {
    var irAReloj: () -> Void
    @ObservedObject private var vigia = VigiaMovil.shared
    @ObservedObject private var respuestas = RespuestasMovil.shared
    @ObservedObject private var almacen = AlmacenHilos.shared
    @State private var elegidoId: String?
    @State private var elegidoGuardado: Hilo?
    @State private var frases: [FraseHilo] = []
    @State private var texto = ""
    @State private var enviando = false
    @State private var resultado: (texto: String, ok: Bool)?
    @State private var busqueda = ""
    @FocusState private var campo: Bool

    init(irAReloj: @escaping () -> Void = {}) { self.irAReloj = irAReloj }

    private var dir: String { UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? "" }

    private var elegido: Hilo? {
        guard let id = elegidoId else { return nil }
        return almacen.lista.first { $0.id == id } ?? elegidoGuardado
    }

    private var preguntas: [EstadoLilac.Pregunta] {
        (vigia.estado?.reloj?.preguntas ?? []).filter { !respuestas.luego.contains($0.id) }.sorted { $0.at > $1.at }
    }

    private var filtrada: [Hilo] {
        let q = busqueda.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return almacen.ordenada }
        return almacen.ordenada.filter { h in
            [h.titulo, h.proyecto ?? "", h.ultima ?? ""].joined(separator: " ").localizedStandardContains(q)
        }
    }

    var body: some View {
        ZStack {
            Tema.fondo.ignoresSafeArea()
            if let h = elegido {
                detalle(h)
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .trailing)))
            } else {
                listaVista
                    .transition(.asymmetric(insertion: .move(edge: .leading).combined(with: .opacity), removal: .opacity))
            }
        }
        .animation(Tema.muelle, value: elegidoId)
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
        await almacen.cargar()
        // (Pruebas del simulador: abrir uno sin tocar.)
        if let p = UserDefaults.standard.string(forKey: "pruebaHilo"), elegidoId == nil, let h = almacen.lista.first(where: { $0.id == p }) {
            UserDefaults.standard.removeObject(forKey: "pruebaHilo")
            abrir(h)
        }
        let d = dir
        if let id = elegidoId, !d.isEmpty, let f = await Lilac.hilo(d, id), id == elegidoId, f != frases { frases = f }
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
            Task { if await Lilac.visto(d, chat: h.id) { await almacen.cargar(); await vigia.pedirYa() } }
        }
    }

    /// Abrir un hilo por su id (desde el aviso de la isla, un widget o Inicio): el de la lista o, si aún no está, uno
    /// provisional.
    private func abrirPorId(_ id: String) {
        if let h = almacen.lista.first(where: { $0.id == id }) { abrir(h); return }
        abrir(Hilo(id: id, titulo: "Chat", proyecto: nil, mode: nil, abierto: nil, pregunta: "", tipo: nil, ultima: nil, t: nil))
    }

    private func cerrarHilo() {
        campo = false
        elegidoId = nil
        frases = []
    }

    // MARK: La lista

    private var subtitulo: String {
        let n = almacen.lista.count
        let p = preguntas.count
        var t = n == 0 ? "" : "\(n) \(n == 1 ? "chat" : "chats")"
        if p > 0 { t += (t.isEmpty ? "" : " · ") + "\(p) \(p == 1 ? "pregunta" : "preguntas")" }
        return t
    }

    private var listaVista: some View {
        ScrollView {
            VStack(spacing: 16) {
                CabeceraPestana(titulo: "Hilos", subtitulo: subtitulo) { MiniYo() }
                    .padding(.top, 8)
                buscador
                if !preguntas.isEmpty, busqueda.isEmpty {
                    VStack(spacing: 10) {
                        TituloApartado(texto: "Te pregunto", icono: "questionmark.bubble.fill", color: Tema.ambarTitulo.opacity(0.8))
                        ForEach(preguntas) { p in
                            TarjetaPreguntaMovil(pregunta: p)
                                .transition(.asymmetric(insertion: .scale(scale: 0.96).combined(with: .opacity), removal: .opacity))
                        }
                    }
                }
                VStack(spacing: 10) {
                    TituloApartado(texto: "Mis chats", icono: "bubble.left.and.bubble.right.fill")
                    tarjetaChats
                }
                if let r = vigia.estado?.reloj?.resumen {
                    Text(TextosHilos.dia(r))
                        .font(Tema.letra(.footnote))
                        .foregroundStyle(Tema.secundario)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .animation(Tema.muelle, value: preguntas.map(\.id))
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        // Deslizar hacia abajo: mis preguntas (el estado) y los chats, ya.
        .refreshable {
            await vigia.pedirYa()
            await almacen.cargar()
        }
    }

    private var buscador: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Tema.secundario)
            TextField("", text: $busqueda, prompt: Text("Buscar en mis chats").foregroundStyle(Tema.secundario))
                .font(Tema.letra(.body))
                .foregroundStyle(Tema.texto)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !busqueda.isEmpty {
                Button { busqueda = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Tema.secundario)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .tarjeta(Tema.tarjeta, radio: 16)
        .animation(Tema.muelle, value: busqueda.isEmpty)
    }

    @ViewBuilder
    private var tarjetaChats: some View {
        VStack(spacing: 0) {
            if almacen.lista.isEmpty {
                if almacen.cargando {
                    VStack(spacing: 12) {
                        ProgressView().tint(Tema.lilaClaro)
                        Text("Mirando los chats…").font(Tema.letra(.subheadline)).foregroundStyle(Tema.secundario)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 34)
                } else if almacen.sinConexion {
                    EstadoVacio(icono: "wifi.slash", titulo: "Sin conexión con el PC",
                                texto: almacen.sinDireccion ? "Aún no sé dónde está Lilac: pon su dirección en Reloj." : "Cuando el PC responda, aquí salen mis chats.",
                                boton: "Ir a Reloj", accion: irAReloj)
                } else {
                    EstadoVacio(icono: "bubble.left.and.bubble.right", titulo: "No hay chats de estos días",
                                texto: "Cuando trabaje en algo, lo verás aquí.")
                }
            } else if filtrada.isEmpty {
                EstadoVacio(icono: "magnifyingglass", titulo: "Nada con «\(busqueda)»", texto: "Prueba con otra palabra.")
            } else {
                ForEach(Array(filtrada.enumerated()), id: \.element.id) { i, h in
                    if i > 0 { Rectangle().fill(Tema.borde).frame(height: 1).padding(.leading, 66) }
                    Button { abrir(h) } label: {
                        FilaHilo(hilo: h)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                    }
                    .buttonStyle(EstiloFila())
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .tarjeta()
    }

    // MARK: Un hilo

    private func detalle(_ h: Hilo) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { cerrarHilo() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Tema.lilaClaro)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Tema.tarjeta2))
                }
                .buttonStyle(EstiloPulsar())
                .accessibilityLabel("Volver a los hilos")
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.titulo)
                        .font(Tema.letra(.headline, .bold))
                        .foregroundStyle(Tema.texto)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Image(systemName: TextosHilos.icono(h.mode))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(TextosHilos.color(h.mode))
                            .symbolEffect(.pulse, isActive: TextosHilos.vivo(h.mode))
                        Text([h.proyecto, TextosHilos.modo(h.mode), TextosHilos.cuando(h.t)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(Tema.letra(.caption))
                            .foregroundStyle(Tema.secundario)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                MiniYo(ancho: 36)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Tema.fondo)
            .overlay(alignment: .bottom) { Rectangle().fill(Tema.borde).frame(height: 1) }
            ScrollViewReader { sv in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if frases.isEmpty {
                            VStack(spacing: 12) {
                                ProgressView().tint(Tema.lilaClaro)
                                Text("Leyendo el chat…").font(Tema.letra(.footnote)).foregroundStyle(Tema.secundario)
                            }
                            .padding(.top, 40)
                        }
                        ForEach(Array(frases.enumerated()), id: \.offset) { _, f in BurbujaHilo(frase: f) }
                        if let u = frases.last, let c = TextosHilos.cuando(u.t) {
                            Text(c)
                                .font(Tema.letra(.caption2))
                                .foregroundStyle(Tema.secundario.opacity(0.8))
                                .frame(maxWidth: .infinity, alignment: u.quien == "tu" ? .trailing : .leading)
                                .padding(.horizontal, 6)
                        }
                        // Mi pregunta en este chat, si la hay.
                        if let p = (vigia.estado?.reloj?.preguntas ?? []).first(where: { $0.sid == h.id }) {
                            TarjetaPreguntaMovil(pregunta: p)
                                .padding(.top, 8)
                        }
                        Color.clear.frame(height: 1).id("fin")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                // (29/12/2026) Deslizar hacia abajo: lo último de este chat y mi pregunta, ya.
                .refreshable {
                    await vigia.pedirYa()
                    if let f = await Lilac.hilo(dir, h.id), elegidoId == h.id { frases = f }
                }
                .onChange(of: frases) { _, _ in withAnimation(Tema.muelle) { sv.scrollTo("fin", anchor: .bottom) } }
                .onChange(of: campo) { _, f in
                    if f { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { withAnimation { sv.scrollTo("fin", anchor: .bottom) } } }
                }
            }
            barra(h)
        }
    }

    /// Contestar a este chat (el teclado tiene su dictado).
    private func barra(_ h: Hilo) -> some View {
        let vacio = texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 6) {
            if let r = resultado {
                Label(r.texto, systemImage: r.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(Tema.letra(.caption, .semibold))
                    .foregroundStyle(r.ok ? Tema.verdeClaro : Tema.ambarTitulo)
                    .padding(.leading, 6)
                    .transition(.opacity)
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField("", text: $texto, prompt: Text("Contesta a este chat…").foregroundStyle(Tema.secundario), axis: .vertical)
                    .lineLimit(1...5)
                    .focused($campo)
                    .font(Tema.letra(.body))
                    .foregroundStyle(Tema.texto)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .tarjeta(Tema.tarjeta2, radio: 22)
                Button { enviar(h) } label: {
                    Image(systemName: enviando ? "hourglass" : "arrow.up")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(vacio ? Tema.secundario : Color.white)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(vacio ? Tema.tarjeta2 : Tema.lila))
                }
                .buttonStyle(EstiloPulsar())
                .disabled(enviando || vacio)
                .accessibilityLabel("Enviar")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Tema.fondo)
        .animation(Tema.muelle, value: resultado?.texto)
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
