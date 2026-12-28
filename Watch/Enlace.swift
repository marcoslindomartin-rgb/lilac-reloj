// Cómo llega el reloj a Lilac: directo a su dirección (con el iPhone cerca, el reloj puede salir por la red
// del iPhone) y, si no responde, pidiéndoselo al iPhone, que sí está en Tailscale. La dirección la manda la
// app del iPhone (o se escribe en los ajustes del reloj).
//
// Además trae el paquete del avatar que tengas puesto en el PC: primero su índice, luego sus archivos (lo
// que se ve antes que nada primero). Directo si se puede; si no, el iPhone los baja y me los pasa.
import Foundation
import WatchConnectivity

final class Enlace: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = Enlace()

    @Published var direccion: String = UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? ""
    @Published var estado: EstadoLilac?
    @Published var via: String = ""
    @Published var ultima: Date?
    /// El avatar que se ve (el último que tiene ya algo que enseñar) y cómo va el que se está trayendo.
    @Published var visto: AvatarVisto?
    @Published var trayendo: (avatar: String, hechos: Int, total: Int)?
    @Published var preparandoEnPC: Double?
    /// Lo último que dictaste y cuándo (para decirte adónde fue).
    @Published var dictado: (resultado: Dictado?, cuando: Date)?
    /// Me estás viendo con mi voz puesta (lo pone la vista).
    var oye = false

    private let almacen = Almacen.shared
    private var directoVa = false
    private var pedidoAlTelefono: [String: Date] = [:]
    private var descargando = false

    override init() {
        super.init()
        VozReloj.shared.enlace = self
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
        // (Al abrir: el último paquete que se vio, sin esperar al PC.)
        if let a = UserDefaults.standard.string(forKey: "avatarVisto"), let ind = almacen.indice(a) {
            let v = AvatarVisto(avatar: a, indice: ind)
            if v.listo { visto = v }
        }
    }

    func guardar(_ d: String) {
        DispatchQueue.main.async {
            self.direccion = d
            UserDefaults.standard.set(d, forKey: Lilac.claveDireccion)
        }
    }

    // MARK: El estado

    @MainActor
    func actualizar() async {
        if !direccion.isEmpty, let e = try? await Lilac.pedir(direccion, oye: oye) {
            directoVa = true
            recibir(e, "directo")
            return
        }
        directoVa = false
        if let e = await porTelefono() {
            recibir(e, "por el iPhone")
            return
        }
        // Sin respuesta un rato: lo digo; si fue hace poco, dejo lo último.
        if let u = ultima, Date().timeIntervalSince(u) < 120 { return }
        estado = nil
        via = ""
    }

    @MainActor
    private func recibir(_ e: EstadoLilac, _ v: String) {
        estado = e
        via = v
        ultima = Date()
        if let p = e.reloj?.paquete { comprobarPaquete(p) }
        VozReloj.shared.nuevas(e)
    }

    /// ¿Me ha contado el PC hace poco lo que hace? (Si no, vivo por mi cuenta.)
    var sigoAlPC: Bool {
        guard let u = ultima, estado?.reloj != nil else { return false }
        return Date().timeIntervalSince(u) < 6
    }

    private func porTelefono() async -> EstadoLilac? {
        guard let r = await mensaje(["pedir": "estado", "oye": oye]), let d = r["json"] as? Data else { return nil }
        return try? JSONDecoder().decode(EstadoLilac.self, from: d)
    }

    private func mensaje(_ m: [String: Any]) async -> [String: Any]? {
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else { return nil }
        // (28/12/2026) Una sola respuesta: con el iPhone yéndose y viniendo, WatchConnectivity puede dar la contestación
        // y además un error; reanudar dos veces la espera cierra la app de golpe. La segunda se descarta.
        return await withCheckedContinuation { (cont: CheckedContinuation<[String: Any]?, Never>) in
            let una = UnaVez()
            s.sendMessage(m, replyHandler: { r in if una.primera() { cont.resume(returning: r) } }, errorHandler: { _ in if una.primera() { cont.resume(returning: nil) } })
        }
    }

    /// ¿Ni el PC ni el iPhone contestan ahora? (La vista pregunta entonces más despacio.)
    var sinNadie: Bool { estado == nil && via.isEmpty }

    // MARK: El paquete

    @MainActor
    private func comprobarPaquete(_ p: EstadoLilac.Paquete) {
        preparandoEnPC = p.listo ? nil : (p.progreso ?? 0)
        guard p.listo, let clave = p.clave, !descargando else { return }
        let local = almacen.indice(p.avatar)
        if local?.clave == clave, let ind = local, almacen.faltan(p.avatar, ind).isEmpty {
            mostrar(p.avatar, ind)
            return
        }
        descargando = true
        let avatar = p.avatar
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.traer(avatar, clave: clave)
            self.descargando = false
        }
    }

    /// Que se vea este avatar (en cuanto tiene algo que enseñar; su 3D, al llegar, lo carga la vista).
    @MainActor
    private func mostrar(_ avatar: String, _ ind: IndicePaquete) {
        if visto?.avatar == avatar, visto?.indice == ind { return }
        let v = AvatarVisto(avatar: avatar, indice: ind)
        guard v.listo else { return }
        visto = v
        UserDefaults.standard.set(avatar, forKey: "avatarVisto")
        almacen.marcarUsado(avatar)
        almacen.limpiar(guardando: avatar)
        almacen.compartirCaras(avatar, ind)
    }

    @MainActor
    private func traer(_ avatar: String, clave: String) async {
        // 1. El índice.
        var ind = almacen.indice(avatar)
        if ind?.clave != clave {
            guard let d = await indice(avatar), let nuevo = almacen.guardarIndice(avatar, d) else { return }
            ind = nuevo
        }
        guard let ind else { return }
        // 2. Los archivos que faltan, en orden. Directo, uno a uno; si no, todos al iPhone de una vez.
        var faltan = almacen.faltan(avatar, ind)
        let total = ind.archivosEnOrden.count
        trayendo = (avatar, total - faltan.count, total)
        if directoVa {
            while let a = faltan.first {
                guard await bajar(avatar, a.nombre) else { break }
                faltan.removeFirst()
                trayendo = (avatar, total - faltan.count, total)
                mostrar(avatar, ind)
            }
        }
        if !faltan.isEmpty { pedirAlTelefono(avatar, clave: clave, faltan.map { $0.nombre }) }
        if faltan.isEmpty { trayendo = nil }
        mostrar(avatar, ind)
    }

    private func indice(_ avatar: String) async -> Data? {
        let ruta = Lilac.rutaPaquete(avatar, "indice.json")
        if directoVa, let r = try? await Lilac.datos(direccion, ruta), r.1 == 200 { return r.0 }
        guard let r = await mensaje(["pedir": "indice", "avatar": avatar]), (r["codigo"] as? Int) == 200 else { return nil }
        return r["json"] as? Data
    }

    private func bajar(_ avatar: String, _ archivo: String) async -> Bool {
        guard let u = Lilac.url(direccion, Lilac.rutaPaquete(avatar, archivo)),
              let r = try? await URLSession.shared.download(from: u),
              (r.1 as? HTTPURLResponse)?.statusCode == 200 else { return false }
        almacen.poner(avatar, archivo, desde: r.0)
        return true
    }

    /// Que el iPhone me pase esos archivos (sin repetir la petición en dos minutos).
    private func pedirAlTelefono(_ avatar: String, clave: String, _ archivos: [String]) {
        let k = "\(avatar)/\(clave)"
        if let t = pedidoAlTelefono[k], Date().timeIntervalSince(t) < 120 { return }
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else { return }
        pedidoAlTelefono[k] = Date()
        s.sendMessage(["pedir": "archivos", "avatar": avatar, "clave": clave, "archivos": archivos], replyHandler: nil, errorHandler: nil)
    }

    // MARK: Mi voz y lo que me dictas

    /// El audio de una frase mía: directo, o por el iPhone (que me la pasa en AAC).
    func audioVoz(_ id: Int) async -> Data? {
        if directoVa, let r = try? await Lilac.datos(direccion, Lilac.rutaVoz(id)), r.1 == 200 { return r.0 }
        guard let r = await mensaje(["pedir": "voz", "id": id]) else { return nil }
        return r["audio"] as? Data
    }

    /// Lo que has dictado, a Lilac: directo o por el iPhone. Luego te digo adónde fue.
    @MainActor
    func dictar(_ texto: String, chat: String? = nil) async {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var res: Dictado?
        if !direccion.isEmpty { res = await Lilac.dictar(direccion, t, chat: chat) }
        var m: [String: Any] = ["pedir": "texto", "texto": t]
        if let chat { m["chat"] = chat }
        if res == nil, let r = await mensaje(m), let d = r["json"] as? Data {
            res = try? JSONDecoder().decode(Dictado.self, from: d)
        }
        dictado = (res, Date())
    }

    /// El saludo de la mañana (Lilac decide si ya lo dijo hoy): directo o por el iPhone.
    func saludo() async {
        if !direccion.isEmpty, await Lilac.saludo(direccion) { return }
        _ = await mensaje(["pedir": "saludo"])
    }

    // MARK: Lo que mido, al PC

    func informar(_ datos: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: datos) else { return }
        let dir = direccion, directo = directoVa
        Task {
            if directo { await Lilac.informar(dir, d); return }
            let s = WCSession.default
            if s.activationState == .activated, s.isReachable { s.sendMessage(["pedir": "informe", "json": d], replyHandler: nil, errorHandler: nil) }
        }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if let d = session.receivedApplicationContext["direccion"] as? String, !d.isEmpty { guardar(d) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        if let d = applicationContext["direccion"] as? String, !d.isEmpty { guardar(d) }
    }

    /// Un archivo del paquete que me pasa el iPhone. (Hay que moverlo antes de volver: luego se borra.)
    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // (Una frase mía larga, que no cabía en un mensaje.)
        if file.metadata?["voz"] != nil {
            if let d = try? Data(contentsOf: file.fileURL) { Task { @MainActor in VozReloj.shared.reproducir(d) } }
            return
        }
        guard let m = file.metadata, let avatar = m["avatar"] as? String, let archivo = m["archivo"] as? String else { return }
        almacen.poner(avatar, archivo, desde: file.fileURL)
        Task { @MainActor [weak self] in
            guard let self, let ind = self.almacen.indice(avatar) else { return }
            let total = ind.archivosEnOrden.count, faltan = self.almacen.faltan(avatar, ind).count
            self.trayendo = faltan == 0 ? nil : (avatar, total - faltan, total)
            self.mostrar(avatar, ind)
        }
    }
}

/// Que algo pase una sola vez, venga de donde venga (hilos de WatchConnectivity).
final class UnaVez: @unchecked Sendable {
    private let candado = NSLock()
    private var hecho = false
    func primera() -> Bool {
        candado.lock(); defer { candado.unlock() }
        if hecho { return false }
        hecho = true
        return true
    }
}
