// Qué toca en cada instante: qué movimiento y en qué punto de él. Si el PC me cuenta lo que hago
// (estado.reloj.mov), hago lo mismo a la vez: el mismo movimiento, en el mismo segundo (con el retraso de la
// conexión descontado). Si no, vivo por mi cuenta como en el PC: el reposo y, de vez en cuando, un gesto.
// Al tocarme, saludo; al girar la muñeca para verme, de vez en cuando también.
//
// Sirve igual para las fotos que para el gemelo 3D (los dos se graban en las mismas fotos del PC): el
// repertorio dice qué movimientos hay ya en el reloj. Se usa desde el hilo principal y desde el de SceneKit,
// así que todo va con candado.
import Foundation

/// Lo que puedo hacer: el índice del paquete y qué movimientos están ya en el reloj.
protocol Repertorio: AnyObject {
    var indice: IndicePaquete { get }
    func tiene(_ clip: String) -> Bool
}

final class Animador {
    struct Toma {
        let clip: String
        let desde: Date
        let s0: Double
        let rev: Bool
        let ritmo: Double
        let bucle: Bool
        let delPC: Bool
    }
    /// Un punto de un movimiento: x en fotos (con decimales: el 3D va entre una y otra).
    struct Punto {
        let clip: String
        let x: Double
        let rev: Bool
    }
    private var toma: Toma?
    private var proximoGesto = Date().addingTimeInterval(20)
    private var ultimoSaludo = Date.distantPast
    private let candado = NSLock()
    /// Los movimientos que no se eligen por mi cuenta (dormir, levantarse, andar, correr, los reposos).
    private static let noSolos: Set<String> = ["kneeling-down", "fall-flat", "situp-to-idle", "walking", "walking-1", "running", "running-1", "idle", "ninja-idle", "reposo"]

    private func segundo(_ t: Toma, _ fecha: Date) -> Double {
        let dt = fecha.timeIntervalSince(t.desde)
        return t.rev ? t.s0 - dt : t.s0 + dt * t.ritmo
    }

    private func empezar(_ clip: String, s: Double = 0, rev: Bool = false, ritmo: Double = 1, bucle: Bool, delPC: Bool, ahora: Date) {
        toma = Toma(clip: clip, desde: ahora, s0: s, rev: rev, ritmo: ritmo, bucle: bucle, delPC: delPC)
    }

    /// Lo que me cuenta el PC (recibido: cuándo llegó la respuesta; el segundo se cuenta desde ahí).
    func seguir(_ mov: EstadoLilac.Mov?, recibido: Date, rep: Repertorio, ahora: Date = Date()) {
        candado.lock(); defer { candado.unlock() }
        let ind = rep.indice
        guard let m = mov else {
            // El PC no hace ningún movimiento (un busto, o está en otra cosa): sigo con el mío.
            if toma?.delPC == true, toma?.bucle == true { empezar(ind.reposo, bucle: true, delPC: false, ahora: ahora) }
            return
        }
        guard let c = ind.clip(m.id), rep.tiene(m.id) else {
            // Algo que en el reloj no está (coger un archivo, señalar…, o aún no ha llegado): reposo.
            if toma == nil || toma?.delPC == true && toma?.clip != ind.reposo { empezar(ind.reposo, bucle: true, delPC: true, ahora: ahora) }
            return
        }
        let rev = m.rev ?? false, ritmo = m.ritmo ?? 1
        let s = rev ? m.s - ahora.timeIntervalSince(recibido) : m.s + ahora.timeIntervalSince(recibido) * ritmo
        if let t = toma, t.clip == m.id, t.rev == rev {
            // El mismo: solo si me he desviado más de medio segundo (en los bucles, dentro de la vuelta).
            var d = abs(segundo(t, ahora) - s)
            if c.bucle, c.dur > 0 { d = d.truncatingRemainder(dividingBy: c.dur); d = min(d, c.dur - d) }
            if d < 0.5 { return }
        }
        empezar(m.id, s: s, rev: rev, ritmo: ritmo, bucle: m.bucle ?? c.bucle, delPC: true, ahora: ahora)
    }

    private func saludar(_ rep: Repertorio, _ ahora: Date) -> Bool {
        let g = ["standing-greeting", "happy-hand-gesture", "cheering"].first { rep.tiene($0) }
        guard let g else { return false }
        empezar(g, bucle: false, delPC: false, ahora: ahora)
        ultimoSaludo = ahora
        proximoGesto = ahora.addingTimeInterval(Double.random(in: 25...45))
        return true
    }

    /// Me tocas: saludo (si lo tengo).
    func tocar(_ rep: Repertorio, ahora: Date = Date()) {
        candado.lock(); defer { candado.unlock() }
        _ = saludar(rep, ahora)
    }

    /// Giras la muñeca para verme: si estaba en reposo y hace rato que no te saludo, te saludo.
    func alVolver(_ rep: Repertorio, ahora: Date = Date()) {
        candado.lock(); defer { candado.unlock() }
        guard ahora.timeIntervalSince(ultimoSaludo) > 15 * 60 else { return }
        if let t = toma, !t.bucle, t.delPC { return }
        _ = saludar(rep, ahora)
    }

    /// El movimiento y su punto para esa fecha. sigoAlPC: si el PC me ha contado hace poco lo que hago.
    func posicion(_ fecha: Date, rep: Repertorio, sigoAlPC: Bool) -> Punto? {
        candado.lock(); defer { candado.unlock() }
        let ind = rep.indice
        let reposo = ind.reposo
        if toma == nil || !rep.tiene(toma!.clip) {
            guard rep.tiene(reposo) else { return nil }
            empezar(reposo, bucle: true, delPC: false, ahora: fecha)
        }
        guard var t = toma, let c = ind.clip(t.clip) else { return nil }
        var s = segundo(t, fecha)
        // Un gesto que ha terminado: al reposo (los que no salen, como dormirse, se quedan en su final).
        if !t.bucle && !c.bucle && (s > c.dur || s < 0) {
            if (c.sale || t.rev || s < 0) && rep.tiene(reposo) {
                empezar(reposo, bucle: true, delPC: false, ahora: fecha)
                t = toma!
                s = 0
            }
        }
        // Por mi cuenta, en reposo: de vez en cuando un gesto de los que tengo.
        if !sigoAlPC, t.clip == reposo, fecha > proximoGesto {
            proximoGesto = fecha.addingTimeInterval(Double.random(in: 25...45))
            let l = ind.clips.filter { !$0.bucle && !Animador.noSolos.contains($0.id) && rep.tiene($0.id) }
            if let g = l.randomElement() {
                empezar(g.id, bucle: false, delPC: false, ahora: fecha)
                t = toma!
                s = 0
            }
        }
        guard let cc = ind.clip(t.clip) else { return nil }
        let n = max(1, cc.n)
        let f = s * Double(ind.fps)
        if cc.idaVuelta, n > 1 {
            let p = Double(2 * n - 2)
            let k = f - (f / p).rounded(.down) * p
            return Punto(clip: t.clip, x: k < Double(n - 1) ? k : p - k, rev: t.rev)
        }
        if t.bucle || cc.bucle {
            let k = f - (f / Double(n)).rounded(.down) * Double(n)
            return Punto(clip: t.clip, x: k, rev: t.rev)
        }
        return Punto(clip: t.clip, x: max(0, min(Double(n - 1), f)), rev: t.rev)
    }
}
