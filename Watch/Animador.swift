// Qué foto toca en cada instante. Si el PC me cuenta lo que hago (estado.reloj.mov), hago lo mismo a la vez:
// el mismo movimiento, en el mismo segundo (con el retraso de la conexión descontado). Si no, vivo por mi
// cuenta como en el PC: el reposo y, de vez en cuando, un gesto. Al tocarme, saludo.
import Foundation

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
    private(set) var toma: Toma?
    private var proximoGesto = Date().addingTimeInterval(20)
    /// Los movimientos que no se eligen por mi cuenta (dormir, levantarse, andar, correr, los reposos).
    private static let noSolos: Set<String> = ["kneeling-down", "fall-flat", "situp-to-idle", "walking", "walking-1", "running", "running-1", "idle", "ninja-idle", "reposo"]

    func segundo(_ t: Toma, _ fecha: Date) -> Double {
        let dt = fecha.timeIntervalSince(t.desde)
        return t.rev ? t.s0 - dt : t.s0 + dt * t.ritmo
    }

    private func empezar(_ clip: String, s: Double = 0, rev: Bool = false, ritmo: Double = 1, bucle: Bool, delPC: Bool, ahora: Date) {
        toma = Toma(clip: clip, desde: ahora, s0: s, rev: rev, ritmo: ritmo, bucle: bucle, delPC: delPC)
    }

    /// Lo que me cuenta el PC (recibido: cuándo llegó la respuesta; el segundo se cuenta desde ahí).
    func seguir(_ mov: EstadoLilac.Mov?, recibido: Date, fotos: Fotos, ahora: Date = Date()) {
        let ind = fotos.indice
        guard let m = mov else {
            // El PC no hace ningún movimiento (un busto, o está en otra cosa): sigo con el mío.
            if toma?.delPC == true, toma?.bucle == true { empezar(ind.reposo, bucle: true, delPC: false, ahora: ahora) }
            return
        }
        guard let c = ind.clip(m.id), fotos.tiene(m.id) else {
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

    /// Me tocas: saludo (si lo tengo).
    func tocar(_ fotos: Fotos, ahora: Date = Date()) {
        let g = ["standing-greeting", "happy-hand-gesture", "cheering"].first { fotos.tiene($0) }
        if let g { empezar(g, bucle: false, delPC: false, ahora: ahora) }
        proximoGesto = ahora.addingTimeInterval(Double.random(in: 25...45))
    }

    /// El movimiento y la foto para esa fecha. sigoAlPC: si el PC me ha contado hace poco lo que hago.
    func cuadro(_ fecha: Date, fotos: Fotos, sigoAlPC: Bool) -> (clip: String, i: Int)? {
        let ind = fotos.indice
        let reposo = ind.reposo
        if toma == nil || !fotos.tiene(toma!.clip) {
            guard fotos.tiene(reposo) else { return nil }
            empezar(reposo, bucle: true, delPC: false, ahora: fecha)
        }
        guard var t = toma, let c = ind.clip(t.clip) else { return nil }
        var s = segundo(t, fecha)
        // Un gesto que ha terminado: al reposo (los que no salen, como dormirse, se quedan en su final).
        if !t.bucle && !c.bucle && (s > c.dur || s < 0) {
            if (c.sale || t.rev || s < 0) && fotos.tiene(reposo) {
                empezar(reposo, bucle: true, delPC: false, ahora: fecha)
                t = toma!
                s = 0
            }
        }
        // Por mi cuenta, en reposo: de vez en cuando un gesto de los que tengo.
        if !sigoAlPC, t.clip == reposo, fecha > proximoGesto {
            proximoGesto = fecha.addingTimeInterval(Double.random(in: 25...45))
            let l = ind.clips.filter { !$0.bucle && !Animador.noSolos.contains($0.id) && fotos.tiene($0.id) }
            if let g = l.randomElement() {
                empezar(g.id, bucle: false, delPC: false, ahora: fecha)
                t = toma!
                s = 0
            }
        }
        guard let cc = ind.clip(t.clip) else { return nil }
        let f = Int((s * Double(ind.fps)).rounded(.down))
        let n = max(1, cc.n)
        if cc.idaVuelta, n > 1 {
            let p = 2 * n - 2
            let k = ((f % p) + p) % p
            return (t.clip, k < n ? k : p - k)
        }
        if t.bucle || cc.bucle { return (t.clip, ((f % n) + n) % n) }
        return (t.clip, max(0, min(n - 1, f)))
    }
}
