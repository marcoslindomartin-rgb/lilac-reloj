// Cómo llega el reloj a Lilac: directo a su dirección (con el iPhone cerca, el reloj puede salir por la red
// del iPhone) y, si no responde, pidiéndoselo al iPhone, que sí está en Tailscale. La dirección la manda la
// app del iPhone (o se escribe en los ajustes del reloj).
//
// Además trae el paquete del avatar que tengas puesto en el PC: primero su índice, luego sus archivos (lo
// que se ve antes que nada primero). Directo si se puede; si no, el iPhone los baja y me los pasa.
//
// (28/12/2026, repaso de fallos) Toda espera tiene tope; si el directo acaba de fallar no se reintenta en 30 s
// (cada estado tardaba 6 s más); un cambio de avatar a media descarga corta la del viejo; los archivos de otro
// paquete (de otra clave, que el iPhone pasaba horas después) se descartan; la voz que llega por archivo solo suena
// si es la que espero.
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
    private var directoFallo = Date.distantPast
    private var pedidoAlTelefono: [String: Date] = [:]
    private var actualizando = false
    // La descarga en curso: de qué avatar y clave, para cortarla si cambias de avatar.
    private var tareaTraer: Task<Void, Never>?
    private var trayendoDe: String?

    override init() {
        super.init()
        VozReloj.shared.enlace = self
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
        // (Al abrir: el último paquete que se vio, sin esperar al PC; y sus caras, a la complicación.)
        if let a = UserDefaults.standard.string(forKey: "avatarVisto"), let ind = almacen.indice(a) {
            let v = AvatarVisto(avatar: a, indice: ind)
            if v.listo { visto = v; almacen.compartirCaras(a, ind) }
        }
    }

    func guardar(_ d: String) {
        DispatchQueue.main.async {
            self.direccion = d
            UserDefaults.standard.set(d, forKey: Lilac.claveDireccion)
        }
    }

    /// ¿Pruebo el directo? Si ya iba, sí; si acaba de fallar, solo cada 30 s (si no, cada intento tarda su espera).
    @MainActor
    private var probarDirecto: Bool {
        !direccion.isEmpty && (directoVa || Date().timeIntervalSince(directoFallo) > 30)
    }

    @MainActor
    private func directoFalla() { directoVa = false; directoFallo = Date() }

    // MARK: El estado

    @MainActor
    func actualizar() async {
        // (Uno cada vez: si el anterior aún espera, este no se suma.)
        guard !actualizando else { return }
        actualizando = true
        defer { actualizando = false }
        if probarDirecto {
            if let e = try? await Lilac.pedir(direccion, oye: oye) {
                directoVa = true
                recibir(e, "directo")
                return
            }
            // (Cancelada al subir o bajar la muñeca: no es que el directo falle.)
            if Task.isCancelled { return }
            directoFalla()
        }
        if let e = await porTelefono() {
            recibir(e, "por el iPhone")
            return
        }
        // Sin respuesta un rato: lo digo; si fue hace poco, dejo lo último (sin seguirlo: ver sigoAlPC).
        if let u = ultima, Date().timeIntervalSince(u) < 120 { return }
        if !via.isEmpty { CajaNegra.shared.apunta("conexión: sin nadie") }
        estado = nil
        via = ""
    }

    @MainActor
    private func recibir(_ e: EstadoLilac, _ v: String) {
        if v != via { CajaNegra.shared.apunta("conexión: \(v)") }
        estado = e
        via = v
        // (Si la vez anterior la app se cerró de golpe: su caja negra, a Lilac, hasta que llegue.)
        if let r = CajaNegra.shared.cierrePendiente(), Date().timeIntervalSince(intentoCierre) > 60 {
            intentoCierre = Date()
            informarCierre(r)
        }
        ultima = Date()
        if let p = e.reloj?.paquete { comprobarPaquete(p) }
        // (Mis frases nuevas, a la cola solo si me ves y oyes; si no, solo se apuntan como dichas.)
        VozReloj.shared.nuevas(e, encolar: oye)
    }

    /// ¿Me ha contado el PC hace poco lo que hace? (Si no, vivo por mi cuenta.)
    var sigoAlPC: Bool {
        guard let u = ultima, estado?.reloj != nil else { return false }
        return Date().timeIntervalSince(u) < 6
    }

    /// ¿Ni el PC ni el iPhone contestan desde hace un rato? (La vista pregunta entonces cada 5 s.)
    var sinNadie: Bool { ultima.map { Date().timeIntervalSince($0) > 10 } ?? true }

    private func porTelefono() async -> EstadoLilac? {
        guard let r = await mensaje(["pedir": "estado", "oye": oye]), let d = r["json"] as? Data else { return nil }
        return try? JSONDecoder().decode(EstadoLilac.self, from: d)
    }

    /// Un mensaje al iPhone y su respuesta, con tope de tiempo (si WatchConnectivity no contesta nunca, la espera
    /// no se queda colgada para siempre: se paraba el bucle de la vista y la voz).
    private func mensaje(_ m: [String: Any], tope: Double = 8) async -> [String: Any]? {
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else { return nil }
        // (28/12/2026) Una sola respuesta: con el iPhone yéndose y viniendo, WatchConnectivity puede dar la contestación
        // y además un error; reanudar dos veces la espera cierra la app de golpe. La segunda (o el tope) se descarta.
        return await withCheckedContinuation { (cont: CheckedContinuation<[String: Any]?, Never>) in
            let una = UnaVez()
            s.sendMessage(m, replyHandler: { r in if una.primera() { cont.resume(returning: r) } }, errorHandler: { _ in if una.primera() { cont.resume(returning: nil) } })
            DispatchQueue.global().asyncAfter(deadline: .now() + tope) { if una.primera() { cont.resume(returning: nil) } }
        }
    }

    // MARK: El paquete

    @MainActor
    private func comprobarPaquete(_ p: EstadoLilac.Paquete) {
        preparandoEnPC = p.listo ? nil : (p.progreso ?? 0)
        guard p.listo, let clave = p.clave else { return }
        let k = "\(p.avatar)/\(clave)"
        let local = almacen.indice(p.avatar)
        if local?.clave == clave, let ind = local, almacen.faltan(p.avatar, ind).isEmpty {
            tareaTraer?.cancel(); tareaTraer = nil; trayendoDe = nil
            if trayendo?.avatar != p.avatar { trayendo = nil }
            mostrar(p.avatar, ind)
            return
        }
        // (Ya se trae este: se deja. Si se traía otro avatar o clave, se corta y se empieza este.)
        if trayendoDe == k, tareaTraer != nil { return }
        tareaTraer?.cancel()
        if trayendo?.avatar != p.avatar { trayendo = nil }
        trayendoDe = k
        let avatar = p.avatar
        CajaNegra.shared.apunta("paquete nuevo: \(avatar) \(clave.prefix(6))")
        tareaTraer = Task { @MainActor [weak self] in
            await self?.traer(avatar, clave: clave)
            if self?.trayendoDe == k { self?.tareaTraer = nil; self?.trayendoDe = nil }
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
            guard let d = await indice(avatar), !Task.isCancelled, let nuevo = almacen.guardarIndice(avatar, d) else { return }
            ind = nuevo
        }
        guard let ind, !Task.isCancelled else { return }
        // 2. Los archivos que faltan, en orden. Directo, uno a uno; si no, todos al iPhone de una vez.
        var faltan = almacen.faltan(avatar, ind)
        let total = ind.archivosEnOrden.count
        trayendo = (avatar, total - faltan.count, total)
        // (29/12/2026, Marcos: «antes era más fluido el cambio».) Si ya tengo su figura y su reposo (o su foto), se me ve ya;
        // los movimientos que falten llegan por detrás (mientras, en su lugar, el reposo).
        mostrar(avatar, ind)
        if directoVa {
            while let a = faltan.first, !Task.isCancelled {
                guard await bajar(avatar, a.nombre) else { break }
                faltan.removeFirst()
                guard !Task.isCancelled else { return }
                trayendo = (avatar, total - faltan.count, total)
                mostrar(avatar, ind)
            }
        }
        guard !Task.isCancelled else { return }
        if !faltan.isEmpty { pedirAlTelefono(avatar, clave: clave, faltan.map { $0.nombre }) }
        if faltan.isEmpty { trayendo = nil }
        mostrar(avatar, ind)
    }

    @MainActor
    private func indice(_ avatar: String) async -> Data? {
        let ruta = Lilac.rutaPaquete(avatar, "indice.json")
        if directoVa, let r = try? await Lilac.datos(direccion, ruta), r.1 == 200 { return r.0 }
        guard let r = await mensaje(["pedir": "indice", "avatar": avatar]), (r["codigo"] as? Int) == 200 else { return nil }
        return r["json"] as? Data
    }

    @MainActor
    private func bajar(_ avatar: String, _ archivo: String) async -> Bool {
        // (Sin la caché: Lilac rehace sus paquetes con los mismos nombres.)
        guard let u = Lilac.url(direccion, Lilac.rutaPaquete(avatar, archivo)) else { return false }
        let pedido = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        guard let r = try? await URLSession.shared.download(for: pedido) else { return false }
        guard (r.1 as? HTTPURLResponse)?.statusCode == 200 else { try? FileManager.default.removeItem(at: r.0); return false }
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

    /// El audio de una frase mía: directo, o por el iPhone (que me la pasa en AAC). Si es larga, el iPhone la manda
    /// como archivo: entonces `porArchivo` (Voz.swift la espera un rato).
    @MainActor
    func audioVoz(_ id: Int) async -> (audio: Data?, porArchivo: Bool) {
        if directoVa, let r = try? await Lilac.datos(direccion, Lilac.rutaVoz(id)), r.1 == 200 { return (r.0, false) }
        guard let r = await mensaje(["pedir": "voz", "id": id], tope: 15) else { return (nil, false) }
        return (r["audio"] as? Data, (r["archivo"] as? Bool) == true)
    }

    /// Lo que has dictado, a Lilac: directo o por el iPhone, con el mismo id (no llega dos veces). Luego te digo
    /// adónde fue.
    @MainActor
    func dictar(_ texto: String, chat: String? = nil, id fijo: String? = nil) async {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let id = fijo ?? UUID().uuidString
        var res: Dictado?
        if probarDirecto {
            res = await Lilac.dictar(direccion, t, chat: chat, id: id, espera: 6)
            if res == nil { directoFalla() }
        }
        var m: [String: Any] = ["pedir": "texto", "texto": t, "id": id]
        if let chat { m["chat"] = chat }
        if res == nil, let r = await mensaje(m, tope: 12), let d = r["json"] as? Data {
            res = try? JSONDecoder().decode(Dictado.self, from: d)
        }
        dictado = (res, Date())
    }

    /// El saludo de la mañana (Lilac decide si ya lo dijo hoy): directo o por el iPhone. ¿Llegó?
    @MainActor
    func saludo() async -> Bool {
        if probarDirecto, await Lilac.saludo(direccion) { return true }
        return ((await mensaje(["pedir": "saludo"]))?["ok"] as? Bool) == true
    }

    // MARK: Los hilos

    /// Los chats de ahora (directo o por el iPhone).
    @MainActor
    func hilos() async -> [Hilo]? {
        if probarDirecto {
            if let h = await Lilac.hilos(direccion) { return h }
        }
        guard let r = await mensaje(["pedir": "hilos"]), let d = r["json"] as? Data else { return nil }
        return (try? JSONDecoder().decode(ListaHilos.self, from: d))?.hilos
    }

    /// Las últimas frases de un chat (directo o por el iPhone).
    @MainActor
    func hilo(_ id: String) async -> [FraseHilo]? {
        if probarDirecto {
            if let f = await Lilac.hilo(direccion, id) { return f }
        }
        guard let r = await mensaje(["pedir": "hilo", "id": id]), let d = r["json"] as? Data else { return nil }
        return (try? JSONDecoder().decode(FrasesHilo.self, from: d))?.frases
    }

    /// (29/12/2026) Mis avatares, y cambiar a uno (directo o por el iPhone).
    @MainActor
    func avatares() async -> [AvatarLilac]? {
        if probarDirecto, let l = await Lilac.avatares(direccion) { return l }
        guard let r = await mensaje(["pedir": "avatares"]), let d = r["json"] as? Data else { return nil }
        return (try? JSONDecoder().decode(ListaAvatares.self, from: d))?.avatares
    }

    @MainActor
    func ponerAvatar(_ id: String) async -> Bool {
        if probarDirecto, await Lilac.ponerAvatar(direccion, id) { return true }
        return ((await mensaje(["pedir": "avatar", "id": id]))?["ok"] as? Bool) == true
    }

    /// (29/12/2026) Un hilo con mi pregunta, abierto aquí: visto (directo o por el iPhone).
    @MainActor
    func visto(_ chat: String) async {
        if probarDirecto, await Lilac.visto(direccion, chat: chat) { return }
        _ = await mensaje(["pedir": "visto", "chat": chat])
    }

    // MARK: Lo que mido, al PC

    private var intentoCierre = Date.distantPast

    /// La caja negra: directo (con su respuesta) o al iPhone (que contesta al recibirla). Solo entonces se borra.
    private func informarCierre(_ r: [String]) {
        guard let d = try? JSONSerialization.data(withJSONObject: ["tipo": "cierre", "registro": r, "app": CajaNegra.version]) else { return }
        Task { @MainActor in
            if self.directoVa, await Lilac.informar(self.direccion, d) { CajaNegra.shared.cierreEnviado(); return }
            let s = WCSession.default
            if s.activationState == .activated, s.isReachable {
                s.sendMessage(["pedir": "informe", "json": d], replyHandler: { _ in CajaNegra.shared.cierreEnviado() }, errorHandler: nil)
            }
        }
    }

    func informar(_ datos: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: datos) else { return }
        Task { @MainActor in
            if self.directoVa { await Lilac.informar(self.direccion, d); return }
            let s = WCSession.default
            if s.activationState == .activated, s.isReachable { s.sendMessage(["pedir": "informe", "json": d], replyHandler: nil, errorHandler: nil) }
        }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if let d = session.receivedApplicationContext["direccion"] as? String, !d.isEmpty { guardar(d) }
        // (La caja negra de la vez anterior, al iPhone ya: la cola de WatchConnectivity la entrega aunque yo me cierre.)
        if activationState == .activated, let r = CajaNegra.shared.cierrePendiente() {
            session.transferUserInfo(["cierre": r, "app": CajaNegra.version])
            CajaNegra.shared.cierreEnviado()
            CajaNegra.shared.apunta("caja negra: al iPhone")
        }
    }

    /// La esfera que me manda el iPhone (transferCurrentComplicationUserInfo): a la complicación.
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let f = userInfo["esfera"] as? [String: Any] else { return }
        Esfera.poner(frase: f["frase"] as? String ?? "", preguntas: f["preguntas"] as? Int ?? 0, pregunta: f["pregunta"] as? String ?? "")
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        if let d = applicationContext["direccion"] as? String, !d.isEmpty { guardar(d) }
    }

    /// Un archivo que me pasa el iPhone. (Hay que moverlo antes de volver: luego se borra.)
    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // (Una frase mía larga, que no cabía en un mensaje: solo si es la que espero.)
        if let id = file.metadata?["voz"] as? Int {
            if let d = try? Data(contentsOf: file.fileURL) { Task { @MainActor in VozReloj.shared.archivoLlegado(id, d) } }
            return
        }
        guard let m = file.metadata, let avatar = m["avatar"] as? String, let archivo = m["archivo"] as? String else { return }
        let clave = m["clave"] as? String
        // El índice (el iPhone lo manda primero): si es de otra clave, deja la carpeta lista para el paquete nuevo.
        if archivo == "indice.json" {
            if let d = try? Data(contentsOf: file.fileURL) { _ = almacen.guardarIndice(avatar, d) }
        } else {
            // (Un archivo de otro paquete, de antes: fuera; pisaría al nuevo.)
            if let clave, let local = almacen.indice(avatar), local.clave != clave { return }
            almacen.poner(avatar, archivo, desde: file.fileURL)
        }
        let esCara = archivo.hasPrefix("cara_")
        if archivo == "indice.json" || archivo == "figura.l3d" || archivo == "quieta.jpg" { CajaNegra.shared.apunta("llega \(archivo) de \(avatar)") }
        Task { @MainActor [weak self] in
            guard let self, let ind = self.almacen.indice(avatar) else { return }
            let total = ind.archivosEnOrden.count, faltan = self.almacen.faltan(avatar, ind).count
            if self.trayendo?.avatar == avatar || self.trayendo == nil { self.trayendo = faltan == 0 ? nil : (avatar, total - faltan, total) }
            self.mostrar(avatar, ind)
            // (Las caras, a la complicación según llegan: si no, se quedaba con el orbe o el avatar anterior.)
            if esCara, self.visto?.avatar == avatar { self.almacen.compartirCaras(avatar, ind) }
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
