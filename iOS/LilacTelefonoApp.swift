// La app del iPhone: lleva dentro la del reloj (Apple no instala una sola), le pasa la dirección de Lilac
// y le hace de puente (el iPhone sí está en Tailscale): le pide a Lilac mi estado cuando el reloj lo pide,
// baja el paquete de mi avatar y se lo pasa archivo a archivo, y le lleva a Lilac lo que el reloj mide.
// Con la app abierta, el paquete del avatar que tengas puesto se pasa solo al reloj.
// (28/12/2026) Y además, por su cuenta: yo en 3D en una ventana flotante (Flotante.swift) y una Live Activity en la isla
// dinámica, la pantalla bloqueada y StandBy (ActividadMovil.swift, con su extensión en Actividad/).
// (29/12/2026) Y mis widgets (pantalla de inicio, bloqueada y, en iOS 18, el centro de control): WidgetsMovil.swift.
import AVFoundation
import SwiftUI
import UIKit
import WatchConnectivity

@main
struct LilacTelefonoApp: App {
    @StateObject private var enlace = EnlaceTelefono.shared

    // (28/12/2026) La conexión con el reloj, nada más arrancar: si el reloj despierta la app en segundo plano, que
    // ya esté activa cuando llegan sus mensajes.
    init() { _ = EnlaceTelefono.shared }

    var body: some Scene {
        WindowGroup {
            VistaTelefono().environmentObject(enlace)
        }
    }
}

final class EnlaceTelefono: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = EnlaceTelefono()

    @Published var direccion: String = UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? ""
    @Published var aviso = ""
    @Published var paquete = ""
    @Published var enviando = 0

    /// Dónde dejo lo bajado hasta que el reloj lo recibe.
    private let envios: URL = {
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("envios", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    private var enCurso = Set<String>()
    private let candado = NSLock()

    override init() {
        super.init()
        // (Lo que quedó de envíos de hace más de un día: fuera.)
        let viejo = Date().addingTimeInterval(-86400)
        for u in (try? FileManager.default.contentsOfDirectory(at: envios, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            if ((try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) < viejo { try? FileManager.default.removeItem(at: u) }
        }
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    private var dir: String { UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? "" }

    func enviar() {
        UserDefaults.standard.set(direccion, forKey: Lilac.claveDireccion)
        do {
            try WCSession.default.updateApplicationContext(["direccion": direccion])
            aviso = "Enviada al reloj."
        } catch {
            aviso = "No pude enviarla al reloj: \(error.localizedDescription)"
        }
    }

    func probar() async {
        do {
            let e = try await Lilac.pedir(direccion)
            await MainActor.run {
                aviso = "Lilac responde: \(Lilac.frase(e))"
                paquete = Self.textoPaquete(e.reloj?.paquete)
            }
        } catch {
            await MainActor.run { aviso = "Sin respuesta: \(error.localizedDescription)" }
        }
    }

    static func textoPaquete(_ p: EstadoLilac.Paquete?) -> String {
        guard let p else { return "" }
        if p.listo { return "Avatar \(p.avatar): listo para el reloj." }
        if let x = p.progreso { return "Avatar \(p.avatar): preparándolo en el PC (\(Int(x * 100)) %)." }
        return "Avatar \(p.avatar): aún sin preparar (se hace al pedirlo el reloj)."
    }

    /// Con la app abierta: el paquete del avatar de ahora, al reloj (lo que no tenga lo descarta él).
    func sincronizar(forzar: Bool = false) async {
        guard let e = try? await Lilac.pedir(dir), let p = e.reloj?.paquete else { return }
        await MainActor.run { paquete = Self.textoPaquete(p) }
        guard p.listo, let clave = p.clave, WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return }
        let k = "sincronizado-\(p.avatar)-\(clave)"
        if UserDefaults.standard.bool(forKey: k) && !forzar { return }
        guard let r = try? await Lilac.datos(dir, Lilac.rutaPaquete(p.avatar, "indice.json")), r.1 == 200,
              let ind = try? JSONDecoder().decode(IndicePaquete.self, from: r.0) else { return }
        if await pasar(p.avatar, clave: clave, ind.archivosEnOrden.map { $0.nombre }) { UserDefaults.standard.set(true, forKey: k) }
    }

    /// (Que no se pase dos veces el mismo archivo a la vez; fuera de lo asíncrono, como pide Swift.)
    private func reservar(_ k: String) -> Bool {
        candado.lock(); defer { candado.unlock() }
        return enCurso.insert(k).inserted
    }

    private func liberar(_ k: String) {
        candado.lock(); defer { candado.unlock() }
        enCurso.remove(k)
    }

    /// Baja esos archivos de Lilac y se los pasa al reloj, en orden, con el índice primero (así el reloj prepara su
    /// carpeta para este paquete). (28/12/2026) Lo pendiente de otro avatar o de otro paquete se cancela (lo nuevo
    /// esperaba detrás de docenas de archivos viejos, que además pisaban al nuevo); lo que ya va en camino no se repite;
    /// sin la caché (Lilac rehace sus paquetes con los mismos nombres); y si iOS corta el tiempo en segundo plano, se
    /// para (el reloj vuelve a pedir lo que falte).
    @discardableResult
    private func pasar(_ avatar: String, clave: String, _ archivos: [String]) async -> Bool {
        var todos = true
        let corte = Bandera()
        let app = await MainActor.run { UIApplication.shared.beginBackgroundTask(withName: "paquete") { corte.poner() } }
        defer { Task { @MainActor in UIApplication.shared.endBackgroundTask(app) } }
        let s = WCSession.default
        for t in s.outstandingFileTransfers {
            let m = t.file.metadata ?? [:]
            if m["voz"] == nil, (m["avatar"] as? String) != avatar || (m["clave"] as? String) != clave { t.cancel() }
        }
        let enCamino = Set(s.outstandingFileTransfers.compactMap { t -> String? in
            let m = t.file.metadata ?? [:]
            guard (m["avatar"] as? String) == avatar, (m["clave"] as? String) == clave else { return nil }
            return m["archivo"] as? String
        })
        for a in ["indice.json"] + archivos.filter({ $0 != "indice.json" }) {
            if corte.puesta { todos = false; break }
            if enCamino.contains(a) { continue }
            let k = "\(avatar)/\(clave)/\(a)"
            guard reservar(k) else { continue }
            guard let u = Lilac.url(dir, Lilac.rutaPaquete(avatar, a)),
                  let r = try? await URLSession.shared.download(for: URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)) else {
                liberar(k); todos = false; continue
            }
            guard (r.1 as? HTTPURLResponse)?.statusCode == 200 else {
                try? FileManager.default.removeItem(at: r.0); liberar(k); todos = false; continue
            }
            let destino = envios.appendingPathComponent("\(avatar)--\(clave)--\(a)")
            try? FileManager.default.removeItem(at: destino)
            try? FileManager.default.moveItem(at: r.0, to: destino)
            s.transferFile(destino, metadata: ["avatar": avatar, "archivo": a, "clave": clave])
            await MainActor.run { enviando = s.outstandingFileTransfers.count }
        }
        return todos
    }

    /// El WAV de mi voz, en AAC mono a su misma frecuencia (unas diez veces menos).
    static func aAAC(_ wav: Data) -> Data? {
        let tmp = FileManager.default.temporaryDirectory
        let entrada = tmp.appendingPathComponent("voz-\(UUID().uuidString).wav")
        let salida = tmp.appendingPathComponent("voz-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: entrada); try? FileManager.default.removeItem(at: salida) }
        do {
            try wav.write(to: entrada)
            let f = try AVAudioFile(forReading: entrada)
            let formato = f.processingFormat
            guard let buf = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: AVAudioFrameCount(f.length)) else { return nil }
            try f.read(into: buf)
            let ajustes: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: formato.sampleRate,
                AVNumberOfChannelsKey: formato.channelCount,
                AVEncoderBitRateKey: 24_000,
            ]
            // (El archivo se cierra al soltarlo: dentro de su propio bloque.)
            do {
                let o = try AVAudioFile(forWriting: salida, settings: ajustes, commonFormat: formato.commonFormat, interleaved: formato.isInterleaved)
                try o.write(from: buf)
            }
            return try Data(contentsOf: salida)
        } catch {
            return nil
        }
    }

    // MARK: WCSessionDelegate
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}

    /// (29/12/2026) La caja negra del reloj (se cerró de golpe la vez anterior): a Lilac, como informe de cierre.
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let r = userInfo["cierre"] as? [String] else { return }
        let datos: [String: Any] = ["tipo": "cierre", "registro": r, "app": userInfo["app"] as? String ?? "", "por": "iPhone"]
        guard let j = try? JSONSerialization.data(withJSONObject: datos) else { return }
        let d = dir
        guard !d.isEmpty else { return }
        Task { await Lilac.informar(d, j) }
    }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }

    /// Un archivo que ya tiene el reloj: fuera de aquí.
    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        let m = fileTransfer.file.metadata ?? [:]
        if let a = m["avatar"] as? String, let f = m["archivo"] as? String {
            candado.lock(); enCurso.remove("\(a)/\((m["clave"] as? String) ?? "")/\(f)"); candado.unlock()
        }
        if error == nil { try? FileManager.default.removeItem(at: fileTransfer.file.fileURL) }
        DispatchQueue.main.async { self.enviando = session.outstandingFileTransfers.count }
    }

    /// Lo que pide el reloj: mi estado o el índice de un paquete (se le contesta), sus archivos (se le
    /// pasan luego) o que lleve a Lilac lo que ha medido.
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        responder(message, replyHandler)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        responder(message, nil)
    }

    private func responder(_ m: [String: Any], _ contestar: (([String: Any]) -> Void)?) {
        let d = dir
        switch m["pedir"] as? String {
        case "estado":
            // (Solo lo del reloj, sin caché y con tope de 5 s: antes iba el estado entero y esperaba hasta un minuto.)
            let q = "reloj=1" + ((m["oye"] as? Bool) == true ? "&oye=1" : "")
            Task {
                let r = try? await Lilac.datos(d, "/m/estado", consulta: q, espera: 5)
                contestar?(r.flatMap { $0.1 == 200 ? ["json": $0.0] as [String: Any] : nil } ?? [:])
            }
        case "indice":
            guard let a = m["avatar"] as? String else { contestar?([:]); return }
            Task {
                let r = try? await Lilac.datos(d, Lilac.rutaPaquete(a, "indice.json"))
                contestar?(r.map { ["json": $0.0, "codigo": $0.1] as [String: Any] } ?? [:])
            }
        case "archivos":
            contestar?(["ok": true])
            guard let a = m["avatar"] as? String, let c = m["clave"] as? String, let l = m["archivos"] as? [String] else { return }
            Task { await pasar(a, clave: c, l) }
        case "informe":
            contestar?(["ok": true])
            if let j = m["json"] as? Data { Task { await Lilac.informar(d, j) } }
        case "voz":
            // Una frase mía para el reloj: en AAC, que cabe en la respuesta; si es muy larga, como archivo.
            guard let id = m["id"] as? Int else { contestar?([:]); return }
            Task {
                guard let r = try? await Lilac.datos(d, Lilac.rutaVoz(id)), r.1 == 200, let aac = Self.aAAC(r.0) else { contestar?([:]); return }
                if aac.count <= 60_000 { contestar?(["audio": aac]); return }
                contestar?(["archivo": true])
                let f = envios.appendingPathComponent("voz-\(id).m4a")
                try? aac.write(to: f, options: .atomic)
                WCSession.default.transferFile(f, metadata: ["voz": id])
            }
        case "texto":
            // Lo que dictaste en el reloj, a Lilac.
            guard let t = m["texto"] as? String else { contestar?([:]); return }
            let chat = m["chat"] as? String
            Task {
                let res = await Lilac.dictar(d, t, chat: chat, id: m["id"] as? String)
                contestar?(res.flatMap { try? JSONEncoder().encode($0) }.map { ["json": $0] as [String: Any] } ?? [:])
            }
        case "saludo":
            Task { let ok = await Lilac.saludo(d); contestar?(["ok": ok]) }
        case "hilos":
            // (28/12/2026) Mis hilos (los chats), para el reloj: sin caché y con tope de 5 s, como el estado.
            Task {
                let r = try? await Lilac.datos(d, "/m/reloj/hilos", espera: 5)
                contestar?(r.flatMap { $0.1 == 200 ? ["json": $0.0] as [String: Any] : nil } ?? [:])
            }
        case "avatares":
            // (29/12/2026) La lista de mis avatares, para el reloj.
            Task {
                let r = try? await Lilac.datos(d, "/m/reloj/avatares", espera: 5)
                contestar?(r.flatMap { $0.1 == 200 ? ["json": $0.0] as [String: Any] : nil } ?? [:])
            }
        case "avatar":
            guard let id = m["id"] as? String, !id.isEmpty else { contestar?([:]); return }
            Task { let ok = await Lilac.ponerAvatar(d, id); contestar?(["ok": ok]) }
        case "visto":
            // (29/12/2026) El reloj ha abierto un hilo con mi pregunta: ya visto.
            guard let chat = m["chat"] as? String, !chat.isEmpty else { contestar?([:]); return }
            Task { let ok = await Lilac.visto(d, chat: chat); contestar?(["ok": ok]) }
        case "hilo":
            // Uno de ellos, por su id.
            guard let id = m["id"] as? String, !id.isEmpty else { contestar?([:]); return }
            Task {
                let r = try? await Lilac.datos(d, "/m/reloj/hilo", consulta: "id=\(id)", espera: 5)
                contestar?(r.flatMap { $0.1 == 200 ? ["json": $0.0] as [String: Any] : nil } ?? [:])
            }
        default:
            contestar?([:])
        }
    }
}

/// (29/12/2026) Las tres pestañas de la app.
enum Pestana: String {
    case inicio, hilos, reloj
}

/// (29/12/2026, diseño nuevo, Marcos: «la propia app hay que modernizarla; el interface es feísimo y básico») La app,
/// siempre oscura, con tres pestañas abajo: Inicio (yo en grande, la ventana flotante, «Háblame», mis avatares, mi
/// pregunta y mis chats), Hilos (todos los chats, con buscador, y uno abierto) y Reloj (la dirección de Lilac, el reloj y
/// este iPhone). La capa de la ventana flotante sigue siempre en pantalla (en grande en Inicio, en pequeño en las otras
/// dos), para que la ventana pueda salir sola al salir de la app desde cualquiera.
struct VistaTelefono: View {
    @EnvironmentObject var enlace: EnlaceTelefono
    @Environment(\.scenePhase) private var fase
    @ObservedObject private var vigia = VigiaMovil.shared
    @ObservedObject private var respuestas = RespuestasMovil.shared
    @ObservedObject private var avisos = AvisosApp.shared
    // (Pruebas del simulador: la vista previa de la Live Activity.)
    @State private var previa = UserDefaults.standard.bool(forKey: "pruebaVistas")
    @State private var previaWidgets = UserDefaults.standard.bool(forKey: "pruebaWidgets")
    @State private var pestana = VistaTelefono.pestanaInicial()

    /// (La barra de abajo, oscura: una sola vez.)
    private static let barra: Void = Tema.prepararBarra()
    init() { _ = VistaTelefono.barra }

    /// Sin dirección, Reloj (para ponerla); si no, Inicio. (Pruebas del simulador: la que se pida, o Hilos si se pide
    /// abrir un hilo.)
    static func pestanaInicial() -> Pestana {
        let d = UserDefaults.standard
        if let p = d.string(forKey: "pruebaPestana").flatMap(Pestana.init(rawValue:)) { return p }
        if d.string(forKey: "pruebaHilo") != nil { return .hilos }
        return (d.string(forKey: Lilac.claveDireccion) ?? "").isEmpty ? .reloj : .inicio
    }

    private var pendientes: Int {
        (vigia.estado?.reloj?.preguntas ?? []).filter { !respuestas.luego.contains($0.id) && respuestas.hechas[$0.id] == nil }.count
    }

    var body: some View {
        TabView(selection: $pestana) {
            VistaInicio(pestana: $pestana)
                .tabItem { Label("Inicio", systemImage: "sparkles") }
                .tag(Pestana.inicio)
            VistaHilosMovil(irAReloj: { pestana = .reloj })
                .tabItem { Label("Hilos", systemImage: "bubble.left.and.bubble.right.fill") }
                .badge(pendientes)
                .tag(Pestana.hilos)
            VistaRelojMovil()
                .tabItem { Label("Reloj", systemImage: "applewatch") }
                .tag(Pestana.reloj)
        }
        .tint(Tema.lila)
        .preferredColorScheme(.dark)
        .overlay(alignment: .top) {
            if let a = avisos.actual {
                VistaAviso(aviso: a)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .id(a.id)
            }
        }
        // (29/12/2026, Marcos: «no dirige el aviso al hilo».) Al tocar la isla o la pantalla bloqueada con mi pregunta,
        // se abre su hilo (lilacreloj://hilo/<id>), en Hilos, y queda visto. También desde mis widgets: lilacreloj://hilos,
        // la lista; y lilacreloj://flotante (lo que hace el botón «Lilac» del centro de control): Inicio y la ventana
        // flotante.
        .onOpenURL { url in
            guard url.scheme == "lilacreloj" else { return }
            switch url.host ?? "" {
            case "flotante":
                pestana = .inicio
                PeticionFlotante.shared.pedir()
            case "hilo":
                pestana = .hilos
                let s = url.lastPathComponent
                if !s.isEmpty, s != "/" { PeticionHilo.shared.sid = s }
            default:
                pestana = .hilos
                PeticionHilo.shared.sid = ""
            }
        }
        // (Pruebas del simulador: mis widgets dibujados aquí, para la captura.)
        .fullScreenCover(isPresented: $previaWidgets) { VistaPreviaWidgets() }
        .onAppear {
            Flotante.shared.preparar()
            VigiaMovil.shared.arrancar()
            PeticionFlotante.shared.recoger()
            // (Pruebas del simulador: abrir la ventana flotante sola, sin tocar el botón.)
            if UserDefaults.standard.bool(forKey: "pruebaFlotante") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { if !Flotante.shared.activa { Flotante.shared.alternar() } }
            }
        }
        .onChange(of: fase) { _, f in
            // (29/12/2026) Delante: si el control del centro de control pidió la ventana flotante desde su extensión.
            // Al salir: lo que les quede por enseñar a mis widgets.
            if f == .active { PeticionFlotante.shared.recoger() } else { EscritorWidget.alSalir() }
        }
        // (30/12/2026) La vista previa, con lo que la app prepara para la isla en cada latido (se mueve).
        .sheet(isPresented: $previa) { VistaPreviaIslaViva() }
        .task(id: fase) {
            // Con la app delante: cada medio minuto, por si has cambiado de avatar en el PC.
            while !Task.isCancelled, fase == .active {
                await enlace.sincronizar()
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }
}

/// Una señal que se pone una vez (desde el aviso de iOS de que se acaba el tiempo en segundo plano).
final class Bandera: @unchecked Sendable {
    private let candado = NSLock()
    private var valor = false
    func poner() { candado.lock(); valor = true; candado.unlock() }
    var puesta: Bool { candado.lock(); defer { candado.unlock() }; return valor }
}
