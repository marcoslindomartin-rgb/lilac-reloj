// Mi Live Activity desde la app (28/12/2026): la empieza cuando la app está delante y yo trabajo o te pregunto algo
// (iOS solo deja empezarla con la app delante), la pone al día con cada estado (cada 2 s mientras la app esté viva; si
// no cambia nada, cada minuto, para que no caduque) y la acaba tras un rato en reposo y sin preguntas. Sin push de
// Apple: si la app se duerme, caduca a los 2 minutos y lo dice («Sin noticias del PC»).
// Contestar «Sí» o «No» desde la isla pasa por aquí (ResponderLilac): se quita la pregunta al momento, la respuesta va
// a su chat y se dice si llegó.
// (30/12/2026, Marcos: «que en la Dynamic Island te muevas o la uses de forma más animada; ahora solo sales pero no haces
// más»; eligió caras según lo que hago, hablar en la isla, botones en la isla e indicador de trabajo.) iOS no deja animar
// una Live Activity por su cuenta, pero sí anima cada cambio de su estado. Así que, mientras la app está viva (delante,
// o fuera con la ventana flotante abierta), un latido cada ~1,5 s pone la figurita siguiente de mi postura (FigurasIsla)
// y, si ando, un poco más allá (x ±0,15, rebotando en los bordes y dándome la vuelta); las vistas animan el paso y funden
// una figurita con la siguiente. La postura sale de lo que hago: hablo (habla, con mis subtítulos), trabajo (anda y piensa,
// por turnos; duda en vez de piensa si te he preguntado algo), acabo de terminar (celebra), te pregunto o algo falla
// (duda), llevo más de 5 minutos en reposo (duerme) o en reposo (reposo). Un busto no anda: se queda en el centro.
// Si nada cambia, no se pone al día; con la app delante (la isla no se ve) solo lo que corre prisa; y si iOS tarda o no
// coge lo que le mando, voy más despacio. Y «Callar» (CallarLilac) y el hilo del chat en el que trabajo, para «Abrir hilo».
import ActivityKit
import Foundation
import UIKit

/// (30/12/2026) Lo último que la app ha preparado para la isla, para la vista previa de las pruebas. Va aparte de
/// ActividadMovil para no redibujar Inicio y Reloj (que miran ActividadMovil) en cada latido.
@MainActor
final class IslaViva: ObservableObject {
    static let shared = IslaViva()
    @Published var estado: AtributosLilac.ContentState?
    /// Si la vista previa está en pantalla (entonces se anima aunque no haya Live Activity).
    var mirando = false
}

@MainActor
final class ActividadMovil: ObservableObject {
    static let shared = ActividadMovil()
    /// Si la quieres (por defecto, sí).
    static let clave = "actividadLilac"
    /// (30/12/2026) Cada cuánto, como mucho, una figurita nueva (s). Si iOS no da abasto, hasta 6 s.
    static let ritmoBase: Double = 1.5
    static let ritmoMaximo: Double = 6
    /// Lo que puede ocupar el estado en JSON (con la figurita en base64): iOS admite 4 KB; con margen.
    static let topeEstado = 3600

    @Published private(set) var viva = false
    @Published var aviso = ""

    private var actividad: Activity<AtributosLilac>?
    private var ultimo: AtributosLilac.ContentState?
    private var cuandoUltimo = Date.distantPast
    private var ocupadaCuando = Date.distantPast
    private var modoAnterior = ""
    private var modoDesde = Date()
    private var ultimoEstado: EstadoLilac?
    /// Lo contestado desde aquí (id de la pregunta → cuándo): no se vuelve a enseñar mientras el PC no la quita.
    private var contestadas: [String: Date] = [:]
    private var avisoIsla: (texto: String, hasta: Date)?
    private var intentoFuera = Date.distantPast

    // (30/12/2026) La isla animada.
    private var bucle: Task<Void, Never>?
    /// Cuándo llegó el último estado del PC (para saber por dónde voy de lo que digo).
    private var recibidoEn = Date()
    /// Cada cuánto, ahora, una figurita nueva; y cuántas veces seguidas ha ido bien.
    private var ritmo = ActividadMovil.ritmoBase
    private var seguidas = 0
    /// Lo último que le mandé a iOS y cuántas veces seguidas no se ha quedado con ello.
    private var enviado: AtributosLilac.ContentState?
    private var perdidos = 0
    private var postura = ""
    private var cuadro = 0
    private var x = 0.5
    /// Hacia dónde ando (1, a la derecha; −1, a la izquierda).
    private var sentido = 1
    /// Desde cuándo trabajo (sin contar los cambios de pensar a usar una herramienta): los turnos de andar y pensar.
    private var trabajoDesde = Date()
    private var trabajaba = false
    /// La última vez que trabajé o te pregunté algo (más de 5 minutos sin nada: duermo).
    private var despiertaCuando = Date()
    /// Lo que me has mandado callar (no se enseña aunque el PC aún lo diga).
    private var callado: String?
    /// El hilo del chat en el que trabajo: su título, su sesión y cuándo lo busqué.
    private var hiloTitulo: String?
    private var hiloSid: String?
    private var hiloBuscado = Date.distantPast

    var activada: Bool { UserDefaults.standard.object(forKey: ActividadMovil.clave) as? Bool ?? true }
    private var dir: String { UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? "" }

    /// Un estado nuevo (nil: sin conexión con el PC).
    func recibir(_ e: EstadoLilac?) async {
        ultimoEstado = e
        recibidoEn = Date()
        if e?.reloj?.dice == nil { callado = nil }
        buscarHilo(e)
        arrancarBucle()
        await poner(e)
    }

    private func poner(_ e: EstadoLilac?) async {
        guard activada, ActivityAuthorizationInfo().areActivitiesEnabled else {
            if IslaViva.shared.estado != nil { IslaViva.shared.estado = nil }
            await terminar()
            return
        }
        let s = contenido(e)
        if IslaViva.shared.estado != s { IslaViva.shared.estado = s }
        let ocupada = s.activa || s.pendientes > 0 || s.aviso != nil
        if ocupada { ocupadaCuando = Date() }
        // (La de antes, si la app se cerró con ella puesta: se sigue con esa.)
        if actividad == nil { actividad = Activity<AtributosLilac>.activities.first { $0.activityState == .active || $0.activityState == .stale } }
        if let a = actividad, a.activityState == .ended || a.activityState == .dismissed { actividad = nil }
        guard let a = actividad else {
            // (Con la app fuera, iOS no suele dejar empezarla: lo intento como mucho cada minuto.)
            let delante = UIApplication.shared.applicationState == .active
            if ocupada, delante || Date().timeIntervalSince(intentoFuera) > 60 {
                if !delante { intentoFuera = Date() }
                empezar(s)
            }
            return
        }
        // (30/12/2026) Tras 10 minutos sin trabajar ni preguntas (antes, 5): así también se me ve dormir un rato.
        if !ocupada, Date().timeIntervalSince(ocupadaCuando) > 600 { await terminar(); return }
        let ahora = Date()
        let hace = ahora.timeIntervalSince(cuandoUltimo)
        // Lo que corre prisa (lo que hago, mi pregunta, un aviso) va ya; lo demás (la figurita, por dónde voy, mis
        // subtítulos…), al ritmo de ahora y solo con la app fuera, que es cuando se ve la isla. Y, aunque nada cambie,
        // cada 50 s, para que no caduque.
        if let u = ultimo, ActividadMovil.mismaPrisa(u, s), hace <= 50 {
            if u == s { return }
            if UIApplication.shared.applicationState == .active { return }
            if hace < ritmo * 0.9 { return }
        }
        // (Si iOS no se quedó con el cambio anterior (lo miro ahora, un latido después, que no es al instante) dos veces
        // seguidas, o si tarda en coger este, voy más despacio; tras 20 seguidas bien, vuelvo poco a poco.)
        let anteriorPerdido = enviado.map { a.content.state != $0 } ?? false
        ultimo = s
        cuandoUltimo = ahora
        enviado = s
        await a.update(ActivityContent(state: s, staleDate: ahora.addingTimeInterval(120)))
        let tarda = Date().timeIntervalSince(ahora)
        perdidos = anteriorPerdido ? perdidos + 1 : 0
        if perdidos >= 2 {
            perdidos = 0
            frenar("no se queda con los cambios")
        } else if tarda > 1 {
            frenar(String(format: "tarda %.1f s", tarda))
        } else if !anteriorPerdido {
            seguidas += 1
            if seguidas >= 20, ritmo > ActividadMovil.ritmoBase {
                seguidas = 0
                ritmo = max(ActividadMovil.ritmoBase, ritmo / 1.5)
            }
        }
    }

    /// ¿Lo que corre prisa es igual? (Lo que hago, mi pregunta, cuántas esperan y el aviso.)
    private static func mismaPrisa(_ a: AtributosLilac.ContentState, _ b: AtributosLilac.ContentState) -> Bool {
        a.modo == b.modo && a.pregunta == b.pregunta && a.pendientes == b.pendientes && a.aviso == b.aviso
    }

    private func frenar(_ por: String) {
        seguidas = 0
        let antes = ritmo
        ritmo = min(ActividadMovil.ritmoMaximo, ritmo * 1.5)
        if ritmo != antes { NSLog("LilacFlotante: la isla va más despacio (%@): una figurita cada %.1f s", por, ritmo) }
    }

    private func empezar(_ s: AtributosLilac.ContentState) {
        do {
            let a = try Activity.request(attributes: AtributosLilac(nombre: "Lilac"), content: ActivityContent(state: s, staleDate: Date().addingTimeInterval(120)), pushType: nil)
            actividad = a
            ultimo = s
            enviado = s
            perdidos = 0
            cuandoUltimo = Date()
            viva = true
            aviso = ""
            NSLog("LilacFlotante: Live Activity empezada (%@)", s.modo)
        } catch {
            // (Con la app fuera, iOS no deja empezarla: a la próxima que estés en la app.)
            aviso = "La isla no ha podido empezar: \(error.localizedDescription)"
            NSLog("LilacFlotante: Live Activity sin empezar: %@", error.localizedDescription)
        }
    }

    func terminar() async {
        for a in Activity<AtributosLilac>.activities {
            await a.end(nil, dismissalPolicy: .immediate)
        }
        if actividad != nil { NSLog("LilacFlotante: Live Activity acabada") }
        actividad = nil
        ultimo = nil
        enviado = nil
        perdidos = 0
        viva = false
    }

    /// Lo que enseña la isla con este estado.
    private func contenido(_ e: EstadoLilac?) -> AtributosLilac.ContentState {
        let modo = e == nil ? "sin" : (e?.estado?.mode ?? "idle")
        let ahora = Date()
        if modo != modoAnterior { modoAnterior = modo; modoDesde = ahora }
        contestadas = contestadas.filter { ahora.timeIntervalSince($0.value) < 180 }
        if let a = avisoIsla, ahora > a.hasta { avisoIsla = nil }
        let ps = (e?.reloj?.preguntas ?? []).filter { contestadas[ActividadMovil.id($0.sid, $0.at)] == nil }
        let p = ps.max { $0.at < $1.at }
        let pregunta = p.map { p -> AtributosLilac.PreguntaIsla in
            let t = (p.texto ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let texto = t.isEmpty ? (p.tipo == "permiso" ? "Necesito tu permiso." : "Tengo una pregunta.") : String(t.prefix(240))
            return AtributosLilac.PreguntaIsla(sid: p.sid, at: p.at, chat: String(p.chat.prefix(60)), texto: texto, puedeResponder: p.responder == true)
        }
        let r = e?.reloj?.resumen
        let titulo = String((e?.estado?.titulo ?? "").prefix(80))
        var s = AtributosLilac.ContentState(modo: modo, titulo: titulo, herramienta: e?.estado?.tool,
                                            desde: modoDesde, pregunta: pregunta, pendientes: ps.count, tareas: r?.tareas, minutos: r?.minutos, aviso: avisoIsla?.texto,
                                            cara: UserDefaults.standard.string(forKey: CaraIsla.claveCara),
                                            caraMini: UserDefaults.standard.data(forKey: CaraIsla.claveMini))
        // (30/12/2026) Lo de la isla animada: mis subtítulos, el hilo para «Abrir hilo» y, si hay figuritas, la de ahora.
        let dice = subtitulo(e)
        s.dice = dice
        if !titulo.isEmpty, titulo == hiloTitulo { s.hilo = hiloSid }
        let activa = ["thinking", "tool", "typing", "writing"].contains(modo)
        if activa != trabajaba { trabajaba = activa; if activa { trabajoDesde = ahora } }
        if activa || !ps.isEmpty { despiertaCuando = ahora }
        let figs = FigurasIsla.shared
        if figs.hay {
            let nueva = elegirPostura(modo: modo, hablo: dice != nil, preguntas: ps.count, ahora: ahora)
            if nueva != postura {
                NSLog("LilacFlotante: isla: %@ → %@", postura.isEmpty ? "-" : postura, nueva)
                postura = nueva
                cuadro = 0
            }
            if !figs.cuerpo { x = 0.5 }
            let c = figs.de(postura)
            if !c.isEmpty {
                s.sprite = c[cuadro % c.count]
                s.caraMini = nil
            }
            s.x = (x * 100).rounded() / 100
            s.mira = postura == "anda" ? sentido : 1
            s.postura = postura
        }
        ActividadMovil.caber(&s)
        return s
    }

    /// Mi postura por lo que hago (en este orden): hablo, trabajo (andar y pensar por turnos), acabo de terminar, te
    /// pregunto algo o ha fallado algo, llevo más de 5 minutos en reposo, en reposo.
    private func elegirPostura(modo: String, hablo: Bool, preguntas: Int, ahora: Date) -> String {
        if hablo { return "habla" }
        if ["thinking", "tool", "typing", "writing"].contains(modo) {
            // (Si te he preguntado algo, entre paseo y paseo pongo cara de duda en vez de pensar.)
            let pensar = preguntas > 0 ? "duda" : "piensa"
            guard FigurasIsla.shared.anda else { return pensar }
            // (Pensando, ando menos: 6 s de cada 15; con una herramienta o escribiendo, 12 de cada 18.)
            let (andar, vuelta): (Double, Double) = modo == "thinking" ? (6, 15) : (12, 18)
            let t = ahora.timeIntervalSince(trabajoDesde).truncatingRemainder(dividingBy: vuelta)
            return t < andar ? "anda" : pensar
        }
        if modo == "done", ahora.timeIntervalSince(modoDesde) < 30 { return "celebra" }
        if preguntas > 0 || modo == "error" { return "duda" }
        if ahora.timeIntervalSince(despiertaCuando) > 300 { return "duerme" }
        return "reposo"
    }

    /// Lo que digo ahora, para la isla (o nada si no hablo o me has mandado callar). Las frases largas, por trozos: el
    /// que voy diciendo.
    private func subtitulo(_ e: EstadoLilac?) -> String? {
        guard let d = e?.reloj?.dice else { return nil }
        let t = d.texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t != callado else { return nil }
        let hablado = (d.hace ?? 0) + Date().timeIntervalSince(recibidoEn)
        // (El PC lo quita al acabar: 2,5 s más 75 ms por letra. Por si deja de contestar, aquí también, con algo más.)
        guard hablado < 4.5 + Double(t.count) * 0.075 else { return nil }
        return ActividadMovil.trozo(t, en: hablado)
    }

    /// Una frase de más de 100 letras, en trozos de unas 90 (sin partir palabras); el que toca a los «s» segundos de
    /// empezar a decirla, a 13 letras por segundo (como cuenta el PC), con «…» si sigue o viene de antes.
    static func trozo(_ t: String, en s: Double) -> String {
        guard t.count > 100 else { return t }
        var trozos: [String] = []
        var actual = ""
        for p in t.split(separator: " ") {
            if !actual.isEmpty, actual.count + 1 + p.count > 90 { trozos.append(actual); actual = "" }
            actual += (actual.isEmpty ? "" : " ") + p
        }
        if !actual.isEmpty { trozos.append(actual) }
        let letras = Int(max(0, s - 0.5) * 13.3)
        var suma = 0
        var i = trozos.count - 1
        for (k, tr) in trozos.enumerated() {
            suma += tr.count + 1
            if letras < suma { i = k; break }
        }
        let tr = String(trozos[max(0, i)].prefix(96))
        return (i > 0 ? "…" : "") + tr + (i < trozos.count - 1 ? "…" : "")
    }

    /// Que el estado quepa en los 4 KB de iOS: con figurita, sin la cara en miniatura; y si aún no cabe, más cortos mis
    /// subtítulos, la pregunta y el título y, como último recurso, sin figurita.
    static func caber(_ s: inout AtributosLilac.ContentState) {
        if s.sprite != nil { s.caraMini = nil }
        func cabe() -> Bool { ((try? JSONEncoder().encode(s))?.count ?? Int.max) <= topeEstado }
        if cabe() { return }
        if let d = s.dice, d.count > 60 { s.dice = String(d.prefix(59)) + "…" }
        if !cabe(), var p = s.pregunta, p.texto.count > 120 { p.texto = String(p.texto.prefix(119)) + "…"; s.pregunta = p }
        if !cabe(), s.titulo.count > 40 { s.titulo = String(s.titulo.prefix(39)) + "…" }
        if !cabe() { s.sprite = nil }
        if !cabe() { s.caraMini = nil }
        if !cabe() { NSLog("LilacFlotante: el estado de la isla no cabe en 4 KB ni recortado") }
    }

    // MARK: El latido (30/12/2026)

    /// Una vez: el bucle que anima la isla mientras la app está viva.
    private func arrancarBucle() {
        guard bucle == nil else { return }
        bucle = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let espera = await self.latido()
                try? await Task.sleep(nanoseconds: UInt64(espera * 1_000_000_000))
            }
        }
    }

    /// La figurita siguiente y, si ando, un paso. Devuelve cuánto esperar al siguiente latido.
    private func latido() async -> Double {
        let viva = UIApplication.shared.applicationState != .background || Flotante.shared.activa
        guard viva, FigurasIsla.shared.hay, actividad != nil || IslaViva.shared.mirando else { return 2 }
        cuadro += 1
        if postura == "anda" {
            x += 0.15 * Double(sentido)
            if x > 1 { x = 2 - x; sentido = -1 } else if x < 0 { x = -x; sentido = 1 }
        }
        await poner(ultimoEstado)
        // (Dormida, respiro más despacio.)
        return postura == "duerme" ? max(3, ritmo) : ritmo
    }

    /// El hilo del chat en el que trabajo (el PC solo me dice su título): lo busco en mis hilos cuando cambia de chat
    /// (como mucho cada 20 s; si no lo encuentro, otra vez al minuto).
    private func buscarHilo(_ e: EstadoLilac?) {
        let t = String((e?.estado?.titulo ?? "").prefix(80))
        let base = dir
        guard !t.isEmpty, !base.isEmpty else { return }
        let desde = Date().timeIntervalSince(hiloBuscado)
        guard (t != hiloTitulo && desde > 20) || (hiloSid == nil && desde > 60) else { return }
        hiloBuscado = Date()
        Task { [weak self] in
            guard let hs = await Lilac.hilos(base) else { return }
            let h = hs.first { String($0.titulo.prefix(80)) == t && $0.abierto != false } ?? hs.first { String($0.titulo.prefix(80)) == t }
            self?.hiloTitulo = t
            self?.hiloSid = h?.id
        }
    }

    static func id(_ sid: String, _ at: Double) -> String { "\(sid)|\(Int(at))" }

    /// «Sí» o «No» desde la isla: fuera la pregunta, la respuesta a su chat (como el reloj) y si llegó.
    func contestar(sid: String, at: Double, respuesta: String) async {
        let k = ActividadMovil.id(sid, at)
        // (Un toque doble no manda dos respuestas.)
        guard contestadas[k] == nil else { return }
        contestadas[k] = Date()
        avisoIsla = ("Enviando «\(respuesta)»…", Date().addingTimeInterval(20))
        await retocar()
        let base = dir
        var r: Dictado?
        if !base.isEmpty { r = await Lilac.dictar(base, respuesta, chat: sid, id: UUID().uuidString) }
        if let a = r?.a {
            avisoIsla = ("«\(respuesta)» enviado a \(a)", Date().addingTimeInterval(8))
        } else {
            // (No llegó: la pregunta vuelve, para contestarla otra vez.)
            contestadas[k] = nil
            avisoIsla = (r?.error == "chat" ? "No encuentro ese chat en el PC." : "No he podido enviarlo.", Date().addingTimeInterval(8))
        }
        NSLog("LilacFlotante: respuesta «%@» desde la isla: %@", respuesta, r?.a ?? "sin enviar")
        // (Y lo de ahora en el PC, si contesta.)
        if !base.isEmpty, let e = try? await Lilac.pedir(base) { ultimoEstado = e; recibidoEn = Date() }
        await retocar()
    }

    /// (30/12/2026) «Callar» desde la isla: fuera mis subtítulos al momento y, en el PC, me callo.
    func callar() async {
        // (Si la app se ha despertado solo para esto, aún no sé qué digo: «callado» vacío ya quita los subtítulos de lo
        // que enseña la isla, y en cuanto el PC conteste sé qué frase era.)
        callado = (ultimoEstado?.reloj?.dice?.texto ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        avisoIsla = ("Ya me callo.", Date().addingTimeInterval(6))
        await retocar()
        let base = dir
        var ok = false
        if !base.isEmpty { ok = await Lilac.callar(base) }
        if ok, (callado ?? "").isEmpty, let e = try? await Lilac.pedir(base) {
            ultimoEstado = e
            recibidoEn = Date()
            callado = e.reloj?.dice?.texto.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !ok {
            // (El PC no se ha enterado: sigo hablando, y se ve.)
            callado = nil
            avisoIsla = ("No he podido callarme: el PC no contesta.", Date().addingTimeInterval(8))
        }
        NSLog("LilacFlotante: callar desde la isla: %@", ok ? "hecho" : "sin respuesta del PC")
        await retocar()
    }

    /// Contestada desde la app (los hilos): que la isla no la siga enseñando.
    func yaContestada(sid: String, at: Double) async {
        contestadas[ActividadMovil.id(sid, at)] = Date()
        await poner(ultimoEstado)
    }

    /// La isla al día tras contestar o callarme. Si la app se ha despertado solo para eso (aún sin estado del PC),
    /// retoco lo que ya enseña: sin la pregunta contestada, sin mis subtítulos si me has callado, y con el aviso.
    private func retocar() async {
        if ultimoEstado != nil { await poner(ultimoEstado); return }
        if actividad == nil { actividad = Activity<AtributosLilac>.activities.first }
        guard let a = actividad else { return }
        var s = a.content.state
        if let p = s.pregunta, contestadas[ActividadMovil.id(p.sid, p.at)] != nil {
            s.pregunta = nil
            s.pendientes = max(0, s.pendientes - 1)
        }
        if callado != nil { s.dice = nil }
        s.aviso = avisoIsla.flatMap { Date() < $0.hasta ? $0.texto : nil }
        ActividadMovil.caber(&s)
        ultimo = s
        enviado = s
        cuandoUltimo = Date()
        ocupadaCuando = Date()
        await a.update(ActivityContent(state: s, staleDate: Date().addingTimeInterval(120)))
    }
}

extension Lilac {
    /// (30/12/2026) Que me calle si estoy hablando (POST /m/reloj/callar, con la marca del reloj). ¿Lo ha oído el PC?
    static func callar(_ base: String) async -> Bool {
        guard let u = url(base, "/m/reloj/callar") else { return false }
        var r = URLRequest(url: u, timeoutInterval: 8)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("1", forHTTPHeaderField: "x-lilac-reloj")
        r.httpBody = Data("{}".utf8)
        guard let res = try? await URLSession.shared.data(for: r) else { return false }
        return (res.1 as? HTTPURLResponse)?.statusCode == 200
    }
}
