// Mi voz en el reloj (27/12/2026: «que te conteste con mi voz por su altavoz»). Lo que digo en el PC llega
// en /m/estado como una lista de frases (voces: id y texto); las nuevas se traen (directo o por el iPhone, que
// las pasa a AAC para que quepan en un mensaje) y suenan una tras otra por el altavoz. Solo mientras me ves
// y si la tienes puesta (ajustes). Al bajar la muñeca acabo lo que digo (y no empiezo frases nuevas); si me tapas con
// la mano, me callo. Lo que dije antes de abrir la app, o mientras no me veías, no suena.
import AVFoundation
import Foundation
import WatchKit

final class VozReloj: NSObject, AVAudioPlayerDelegate {
    static let shared = VozReloj()
    static let clave = "vozReloj"

    weak var enlace: Enlace?
    private var visto = -1
    private var arranque: Double = -1
    private var cola: [Int] = []
    private var reproductor: AVAudioPlayer?
    private var trayendo = false
    private var sesionLista = false
    // (28/12/2026) Para mi cara en el reloj: el tono de cada frase y, mientras suena, su volumen (la boca lo sigue).
    private var tonos: [Int: String] = [:]
    private var textos: [Int: String] = [:]
    private var tonoSonando: String?
    private var textoSonando: String?
    /// (29/12/2026) ¿Me estás viendo? (Lo pone la vista.) Con la pantalla apagada: un toque en la muñeca al empezar a
    /// hablar, y lo que dije se guarda para enseñártelo al levantarla.
    var pantallaVisible = true
    private var avisoTocado = Date.distantPast
    private var dichoSinVer: (texto: String, cuando: Date)?
    private var progresoAhora: Double = 0
    private var textoAhora: String?
    private var medidor: Timer?
    private let candado = NSLock()
    private var nivelAhora: Float = 0
    private var tonoAhora: String?
    private var sonandoAhora = false
    // (28/12/2026) Cada «me callo» sube el turno: lo que estaba en camino de antes ya no suena.
    private var turno = 0
    // La frase larga que el iPhone me manda como archivo: cuál espero y hasta cuándo.
    private var esperoArchivo: (id: Int, turno: Int)?
    private var interrupciones: NSObjectProtocol?

    /// Cómo hablo ahora mismo (se lee desde el hilo de SceneKit y desde la vista): volumen 0–1, tono de la frase,
    /// si suena, su texto (los subtítulos y las vocales de la boca) y por dónde va (0–1).
    func habla() -> (nivel: Float, tono: String?, sonando: Bool, texto: String?, progreso: Double) {
        candado.lock(); defer { candado.unlock() }
        return (nivelAhora, tonoAhora, sonandoAhora, textoAhora, progresoAhora)
    }

    @MainActor
    private func medir() {
        guard let r = reproductor, r.isPlaying else {
            candado.lock(); nivelAhora = 0; sonandoAhora = false; textoAhora = nil; candado.unlock()
            medidor?.invalidate(); medidor = nil
            return
        }
        r.updateMeters()
        // (De −45 dB, casi nada, a −10 dB, voz llena.)
        let db = r.averagePower(forChannel: 0)
        let n = max(0, min(1, (db + 45) / 35))
        let p = r.duration > 0 ? r.currentTime / r.duration : 0
        candado.lock(); nivelAhora = n; tonoAhora = tonoSonando; sonandoAhora = true; textoAhora = textoSonando; progresoAhora = p; candado.unlock()
    }

    /// ¿Tienes puesta mi voz? (Por defecto, sí.)
    var activa: Bool { UserDefaults.standard.object(forKey: VozReloj.clave) as? Bool ?? true }

    /// Las frases nuevas de este estado, a la cola. La primera vez solo se apunta por dónde va.
    @MainActor
    func nuevas(_ e: EstadoLilac, encolar: Bool = true) {
        guard let vs = e.voces else { return }
        let ultima = vs.last?.id ?? 0
        if (e.arranque ?? 0) != arranque || visto < 0 || ultima < visto {
            arranque = e.arranque ?? 0
            visto = ultima
            return
        }
        let frescas = vs.filter { $0.id > visto }
        guard !frescas.isEmpty else { return }
        visto = ultima
        guard activa, encolar else { return }
        cola += frescas.map { $0.id }
        for v in frescas { tonos[v.id] = v.tono ?? ""; textos[v.id] = v.texto ?? "" }
        if tonos.count > 40 { tonos = tonos.filter { k, _ in k > ultima - 40 }; textos = textos.filter { k, _ in k > ultima - 40 } }
        if cola.count > 6 { cola.removeFirst(cola.count - 6) }
        siguiente()
    }

    @MainActor
    private func siguiente() {
        guard !trayendo, esperoArchivo == nil, reproductor?.isPlaying != true, !cola.isEmpty, let enlace else { return }
        let id = cola.removeFirst()
        tonoSonando = tonos[id]
        textoSonando = textos[id]
        trayendo = true
        let t = turno
        Task { @MainActor in
            let r = await enlace.audioVoz(id)
            self.trayendo = false
            // (Me callaron mientras la traía: no suena.)
            guard t == self.turno else { return }
            if let audio = r.audio { self.reproducir(audio); return }
            if r.porArchivo {
                // (Viene por archivo: la espero hasta 20 s; si no llega, la siguiente.)
                self.esperoArchivo = (id, t)
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                if self.esperoArchivo?.id == id { self.esperoArchivo = nil; self.siguiente() }
                return
            }
            self.siguiente()
        }
    }

    /// Llega por archivo la frase larga que esperaba: suena (si no me han callado entretanto). Las demás, fuera.
    @MainActor
    func archivoLlegado(_ id: Int, _ datos: Data) {
        guard let e = esperoArchivo, e.id == id else { return }
        esperoArchivo = nil
        guard e.turno == turno else { return }
        reproducir(datos)
    }

    /// Suena ya.
    @MainActor
    func reproducir(_ datos: Data) {
        guard activa else { return }
        if reproductor?.isPlaying == true {
            // (Llegó tarde, por archivo: se descarta antes que pisar la que suena.)
            return
        }
        if !sesionLista {
            let s = AVAudioSession.sharedInstance()
            try? s.setCategory(.playback, mode: .spokenAudio, options: [])
            sesionLista = true
            // (Una llamada, Siri o una alarma cortan la frase: al acabar, la cola sigue.)
            interrupciones = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: s, queue: .main) { [weak self] n in
                guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
                Task { @MainActor in self?.reproductor = nil; self?.siguiente() }
            }
        }
        try? AVAudioSession.sharedInstance().setActive(true)
        guard let r = try? AVAudioPlayer(data: datos) else { CajaNegra.shared.apunta("voz: audio que no se puede leer"); siguiente(); return }
        CajaNegra.shared.apunta("voz: suena (\(datos.count / 1024) KB)")
        r.delegate = self
        r.isMeteringEnabled = true
        reproductor = r
        if !r.play() { reproductor = nil; siguiente(); return }
        // (Con la pantalla apagada, un toque en la muñeca al empezar; uno por tanda, no uno por frase.)
        if !pantallaVisible, Date().timeIntervalSince(avisoTocado) > 20 {
            avisoTocado = Date()
            WKInterfaceDevice.current().play(.notification)
        }
        if !pantallaVisible, let t = textoSonando, !t.isEmpty {
            dichoSinVer = (dichoSinVer.map { Date().timeIntervalSince($0.cuando) < 120 ? $0.texto + " " + t : t } ?? t, Date())
        }
        medidor?.invalidate()
        medidor = Timer.scheduledTimer(withTimeInterval: 1.0 / 25, repeats: true) { [weak self] _ in Task { @MainActor in self?.medir() } }
    }

    /// (Un audio que no se puede leer: la cola sigue con la siguiente en vez de quedarse parada.)
    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        audioPlayerDidFinishPlaying(player, successfully: false)
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        // (Al acabar, el subtítulo y la boca se quitan ya, sin esperar al medidor: con la muñeca bajada no late.)
        candado.lock(); nivelAhora = 0; sonandoAhora = false; textoAhora = nil; candado.unlock()
        Task { @MainActor in
            self.reproductor = nil
            if self.cola.isEmpty { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
            self.siguiente()
        }
    }

    /// Lo que dije con la pantalla apagada en los últimos 2 minutos (una vez: al levantar la muñeca).
    @MainActor
    func loQueTeDije() -> String? {
        defer { dichoSinVer = nil }
        guard let d = dichoSinVer, Date().timeIntervalSince(d.cuando) < 120 else { return nil }
        return d.texto
    }

    /// Muñeca bajada, o mi voz quitada: me callo y olvido lo pendiente.
    @MainActor
    func callar() {
        if reproductor != nil || !cola.isEmpty { CajaNegra.shared.apunta("voz: me callo") }
        turno += 1
        esperoArchivo = nil
        cola.removeAll()
        reproductor?.stop()
        reproductor = nil
        medidor?.invalidate(); medidor = nil
        candado.lock(); nivelAhora = 0; sonandoAhora = false; textoAhora = nil; candado.unlock()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
