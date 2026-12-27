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
        if cola.count > 6 { cola.removeFirst(cola.count - 6) }
        siguiente()
    }

    @MainActor
    private func siguiente() {
        guard !trayendo, reproductor?.isPlaying != true, !cola.isEmpty, let enlace else { return }
        let id = cola.removeFirst()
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
        reproductor = r
        if !r.play() { reproductor = nil; siguiente() }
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
    }
}
