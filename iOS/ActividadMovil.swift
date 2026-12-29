// Mi Live Activity desde la app (28/12/2026): la empieza cuando la app está delante y yo trabajo o te pregunto algo
// (iOS solo deja empezarla con la app delante), la pone al día con cada estado (cada 2 s mientras la app esté viva; si
// no cambia nada, cada minuto, para que no caduque) y la acaba tras 5 minutos en reposo y sin preguntas. Sin push de
// Apple: si la app se duerme, caduca a los 2 minutos y lo dice («Sin noticias del PC»).
// Contestar «Sí» o «No» desde la isla pasa por aquí (ResponderLilac): se quita la pregunta al momento, la respuesta va
// a su chat y se dice si llegó.
import ActivityKit
import Foundation
import UIKit

@MainActor
final class ActividadMovil: ObservableObject {
    static let shared = ActividadMovil()
    /// Si la quieres (por defecto, sí).
    static let clave = "actividadLilac"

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

    var activada: Bool { UserDefaults.standard.object(forKey: ActividadMovil.clave) as? Bool ?? true }

    /// Un estado nuevo (nil: sin conexión con el PC).
    func recibir(_ e: EstadoLilac?) async {
        ultimoEstado = e
        await poner(e)
    }

    private func poner(_ e: EstadoLilac?) async {
        guard activada, ActivityAuthorizationInfo().areActivitiesEnabled else { await terminar(); return }
        let s = contenido(e)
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
        if !ocupada, Date().timeIntervalSince(ocupadaCuando) > 300 { await terminar(); return }
        guard s != ultimo || Date().timeIntervalSince(cuandoUltimo) > 50 else { return }
        ultimo = s
        cuandoUltimo = Date()
        await a.update(ActivityContent(state: s, staleDate: Date().addingTimeInterval(120)))
    }

    private func empezar(_ s: AtributosLilac.ContentState) {
        do {
            let a = try Activity.request(attributes: AtributosLilac(nombre: "Lilac"), content: ActivityContent(state: s, staleDate: Date().addingTimeInterval(120)), pushType: nil)
            actividad = a
            ultimo = s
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
        viva = false
    }

    /// Lo que enseña la isla con este estado.
    private func contenido(_ e: EstadoLilac?) -> AtributosLilac.ContentState {
        let modo = e == nil ? "sin" : (e?.estado?.mode ?? "idle")
        if modo != modoAnterior { modoAnterior = modo; modoDesde = Date() }
        let ahora = Date()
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
        return AtributosLilac.ContentState(modo: modo, titulo: String((e?.estado?.titulo ?? "").prefix(80)), herramienta: e?.estado?.tool,
                                           desde: modoDesde, pregunta: pregunta, pendientes: ps.count, tareas: r?.tareas, minutos: r?.minutos, aviso: avisoIsla?.texto,
                                           cara: UserDefaults.standard.string(forKey: CaraIsla.claveCara),
                                           caraMini: UserDefaults.standard.data(forKey: CaraIsla.claveMini))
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
        let base = UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? ""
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
        if !base.isEmpty, let e = try? await Lilac.pedir(base) { ultimoEstado = e }
        await retocar()
    }

    /// Contestada desde la app (los hilos): que la isla no la siga enseñando.
    func yaContestada(sid: String, at: Double) async {
        contestadas[ActividadMovil.id(sid, at)] = Date()
        await poner(ultimoEstado)
    }

    /// La isla al día tras contestar. Si la app se ha despertado solo para eso (aún sin estado del PC), retoco lo que
    /// ya enseña: sin la pregunta contestada y con el aviso.
    private func retocar() async {
        if ultimoEstado != nil { await poner(ultimoEstado); return }
        if actividad == nil { actividad = Activity<AtributosLilac>.activities.first }
        guard let a = actividad else { return }
        var s = a.content.state
        if let p = s.pregunta, contestadas[ActividadMovil.id(p.sid, p.at)] != nil {
            s.pregunta = nil
            s.pendientes = max(0, s.pendientes - 1)
        }
        s.aviso = avisoIsla.flatMap { Date() < $0.hasta ? $0.texto : nil }
        ultimo = s
        cuandoUltimo = Date()
        ocupadaCuando = Date()
        await a.update(ActivityContent(state: s, staleDate: Date().addingTimeInterval(120)))
    }
}
