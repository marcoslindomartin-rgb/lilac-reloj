// Mi voz en el reloj (27/12/2026: «que te conteste con mi voz por su altavoz»). Lo que digo en el PC llega
// en /m/estado como una lista de frases (voces: id y texto); las nuevas se traen (directo o por el iPhone, que
// las pasa a AAC para que quepan en un mensaje) y suenan una tras otra por el altavoz. Solo mientras me ves
// y si la tienes puesta (ajustes); con la muñeca bajada me callo. Lo que dije antes de abrir la app no suena.
import AVFoundation
import Foundation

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
    private var progresoAhora: Double = 0
    private var textoAhora: String?
    private var medidor: Timer?
    private let candado = NSLock()
    private var nivelAhora: Float = 0
    private var tonoAhora: String?
    private var sonandoAhora = false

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
    func nuevas(_ e: EstadoLilac) {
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
        guard activa else { return }
        cola += frescas.map { $0.id }
        for v in frescas { tonos[v.id] = v.tono ?? ""; textos[v.id] = v.texto ?? "" }
        if tonos.count > 40 { tonos = tonos.filter { k, _ in k > ultima - 40 }; textos = textos.filter { k, _ in k > ultima - 40 } }
        if cola.count > 6 { cola.removeFirst(cola.count - 6) }
        siguiente()
    }

    @MainActor
    private func siguiente() {
        guard !trayendo, reproductor?.isPlaying != true, !cola.isEmpty, let enlace else { return }
        let id = cola.removeFirst()
        tonoSonando = tonos[id]
        textoSonando = textos[id]
        trayendo = true
        Task { @MainActor in
            let audio = await enlace.audioVoz(id)
            self.trayendo = false
            if let audio { self.reproducir(audio) } else { self.siguiente() }
        }
    }

    /// Suena ya (o tras la que suena, si llega por otro camino: un archivo del iPhone).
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
        }
        try? AVAudioSession.sharedInstance().setActive(true)
        guard let r = try? AVAudioPlayer(data: datos) else { siguiente(); return }
        r.delegate = self
        r.isMeteringEnabled = true
        reproductor = r
        if !r.play() { reproductor = nil; siguiente(); return }
        medidor?.invalidate()
        medidor = Timer.scheduledTimer(withTimeInterval: 1.0 / 25, repeats: true) { [weak self] _ in Task { @MainActor in self?.medir() } }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.reproductor = nil
            if self.cola.isEmpty { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
            self.siguiente()
        }
    }

    /// Muñeca bajada, o mi voz quitada: me callo y olvido lo pendiente.
    @MainActor
    func callar() {
        cola.removeAll()
        reproductor?.stop()
        reproductor = nil
        medidor?.invalidate(); medidor = nil
        candado.lock(); nivelAhora = 0; sonandoAhora = false; textoAhora = nil; candado.unlock()
    }
}
