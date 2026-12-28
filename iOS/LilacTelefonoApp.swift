// La app del iPhone: lleva dentro la del reloj (Apple no instala una sola), le pasa la dirección de Lilac
// y le hace de puente (el iPhone sí está en Tailscale): le pide a Lilac mi estado cuando el reloj lo pide,
// baja el paquete de mi avatar y se lo pasa archivo a archivo, y le lleva a Lilac lo que el reloj mide.
// Con la app abierta, el paquete del avatar que tengas puesto se pasa solo al reloj.
import AVFoundation
import SwiftUI
import UIKit
import WatchConnectivity

@main
struct LilacTelefonoApp: App {
    @StateObject private var enlace = EnlaceTelefono.shared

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

    /// Baja esos archivos de Lilac y se los pasa al reloj, en orden.
    @discardableResult
    private func pasar(_ avatar: String, clave: String, _ archivos: [String]) async -> Bool {
        var todos = true
        let app = await MainActor.run { UIApplication.shared.beginBackgroundTask(withName: "paquete", expirationHandler: nil) }
        defer { Task { @MainActor in UIApplication.shared.endBackgroundTask(app) } }
        for a in archivos {
            let k = "\(avatar)/\(a)"
            guard reservar(k) else { continue }
            guard let u = Lilac.url(dir, Lilac.rutaPaquete(avatar, a)),
                  let r = try? await URLSession.shared.download(from: u),
                  (r.1 as? HTTPURLResponse)?.statusCode == 200 else {
                liberar(k)
                todos = false
                continue
            }
            let destino = envios.appendingPathComponent("\(avatar)--\(a)")
            try? FileManager.default.removeItem(at: destino)
            try? FileManager.default.moveItem(at: r.0, to: destino)
            WCSession.default.transferFile(destino, metadata: ["avatar": avatar, "archivo": a, "clave": clave])
            await MainActor.run { enviando = WCSession.default.outstandingFileTransfers.count }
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
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }

    /// Un archivo que ya tiene el reloj: fuera de aquí.
    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        let m = fileTransfer.file.metadata ?? [:]
        if let a = m["avatar"] as? String, let f = m["archivo"] as? String {
            candado.lock(); enCurso.remove("\(a)/\(f)"); candado.unlock()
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
            guard let u = Lilac.url(d, "/m/estado", consulta: (m["oye"] as? Bool) == true ? "oye=1" : nil) else { contestar?([:]); return }
            URLSession.shared.dataTask(with: u) { datos, _, _ in contestar?(datos.map { ["json": $0] as [String: Any] } ?? [:]) }.resume()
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
                let res = await Lilac.dictar(d, t, chat: chat)
                contestar?(res.flatMap { try? JSONEncoder().encode($0) }.map { ["json": $0] as [String: Any] } ?? [:])
            }
        case "saludo":
            Task { let ok = await Lilac.saludo(d); contestar?(["ok": ok]) }
        default:
            contestar?([:])
        }
    }
}

struct VistaTelefono: View {
    @EnvironmentObject var enlace: EnlaceTelefono
    @Environment(\.scenePhase) private var fase

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://…", text: $enlace.direccion)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Dirección de Lilac")
                } footer: {
                    Text("La misma con la que abres Lilac en el móvil (la de Tailscale, con su puerto).")
                }
                Button("Probar") { Task { await enlace.probar() } }
                Button("Enviar al reloj") { enlace.enviar() }
                if !enlace.aviso.isEmpty { Text(enlace.aviso).font(.footnote) }
                Section("Tu avatar en el reloj") {
                    if !enlace.paquete.isEmpty { Text(enlace.paquete).font(.footnote) }
                    if enlace.enviando > 0 { Text("Pasando al reloj: \(enlace.enviando) archivos por enviar").font(.footnote) }
                    Button("Pasarlo ahora") { Task { await enlace.sincronizar(forzar: true) } }
                }
            }
            .navigationTitle("Lilac en el reloj")
        }
        .task(id: fase) {
            // Con la app delante: cada medio minuto, por si has cambiado de avatar en el PC.
            while !Task.isCancelled, fase == .active {
                await enlace.sincronizar()
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }
}
