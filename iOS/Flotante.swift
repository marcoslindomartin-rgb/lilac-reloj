// La ventana flotante (28/12/2026: «¿puedo tenerte pululando en el iPhone detrás de los iconos?»): yo en 3D en
// una ventana de imagen en imagen (Picture in Picture), por encima de la pantalla de inicio y de las demás apps,
// moviéndome como en el PC. (Detrás de los iconos, como fondo animado, iOS no lo deja a ninguna app.)
//   · SceneKit dibuja fuera de pantalla (SCNRenderer con Metal) en un CVPixelBuffer, unos 24 fotogramas por segundo;
//     va en un CMSampleBuffer a una AVSampleBufferDisplayLayer (la que se ve arriba en la app) y AVPictureInPicture-
//     Controller la saca a la ventana flotante. Con la app en segundo plano, la sesión de audio en «playback» (sin
//     sonar nada y sin cortar tu música) y UIBackgroundModes: audio la mantienen viva mientras la ventana está abierta.
//   · Me muevo con el reposo en bucle y, si el PC lo dice (reloj.mov), con el mismo movimiento que hago allí; parpadeo
//     (la textura «cerrados») y pongo las caras del PC (las formas de la malla), como en el reloj.
//   · iOS no deja usar la GPU a las apps en segundo plano (y hay quien lo ha visto también con la ventana flotante
//     abierta). Si un fotograma falla por eso, sigo con lo grabado: con la app abierta grabo poco a poco mis
//     movimientos a 15 fotogramas por segundo (JPEG, en Caches) y, fuera, los pongo en la ventana con la CPU, con el
//     mismo animador (el parpadeo, con fotogramas grabados aparte; los gestos de la cara, solo en vivo).
//   · Sin paquete aún, un orbe lila (así la ventana ya se puede abrir).
import AVFoundation
import AVKit
import CoreMedia
import CoreVideo
import ImageIO
import Metal
import SceneKit
import UIKit
import UniformTypeIdentifiers

final class Flotante: NSObject, ObservableObject, @unchecked Sendable {
    static let shared = Flotante()
    /// Que la ventana salga sola al salir de la app (por defecto, sí).
    static let claveAuto = "flotanteAuto"
    /// (Pruebas) Usar siempre lo grabado, también con la app abierta.
    static let claveGrabado = "flotanteGrabado"
    /// Cuándo vi por última vez que iOS no deja la GPU con la app fuera (así, la próxima vez, lo grabado directamente).
    static let claveGPUFondo = "flotanteGPUFondoBloqueada"

    // Para la app (hilo principal).
    @Published private(set) var activa = false
    @Published private(set) var posible = false
    @Published private(set) var avatar: String?
    @Published private(set) var modo = ""
    @Published private(set) var grabado = ""
    @Published var aviso = ""

    /// La capa que se ve en la app y que sale a la ventana flotante.
    let capa = AVSampleBufferDisplayLayer()
    /// (29/12/2026, Marcos: «el flotante de la app se ve peor que el de la web».) La web flota con el vídeo que hace el
    /// propio PC (flotante.js en Lilac: yo entera, con el modelo completo, 24 fotos/s y mi voz); aquí, fuera de la app,
    /// solo había fotogramas grabados del modelo ligero. Con el PC a mano, la ventana flotante pone ese mismo vídeo (un
    /// AVPlayer y su capa, como Safari); sin PC, lo de siempre. La capa del vídeo va debajo de la de siempre (tiene que
    /// estar en la app para poder flotar; en la app sigo viéndome en vivo encima).
    let capaPC = AVPlayerLayer()
    @Published private(set) var conPC = false
    private var jugador: AVPlayer?
    private var fuenteLocal: AVPictureInPictureController.ContentSource?
    private var buscandoPC = false
    private var paradoDesde: Date?
    private var pip: AVPictureInPictureController?
    private var observaPosible: NSKeyValueObservation?
    private var reintentar = false
    private var preparado = false

    // Lo que leen los dos hilos.
    private let candado = NSLock()
    private var _appActiva = true
    private var _pipActiva = false
    private var _pausada = false
    private var _pc = false

    // El hilo de dibujo: todo lo de aquí abajo se usa solo en él.
    private let cola = DispatchQueue(label: "lilac.flotante", qos: .userInitiated)
    private let colaJPEG = DispatchQueue(label: "lilac.flotante.jpeg", qos: .utility)
    private var reloj: DispatchSourceTimer?
    private var dispositivo: MTLDevice?
    private var colaMetal: MTLCommandQueue?
    private var renderer: SCNRenderer?
    private var texturas: CVMetalTextureCache?
    private var poolVivo: CVPixelBufferPool?
    private var poolGrabar: CVPixelBufferPool?
    private var poolCPU: CVPixelBufferPool?
    private var profVivo: MTLTexture?
    private var profGrabar: MTLTexture?
    private var formato: CMVideoFormatDescription?
    private var figura: FiguraMovil?
    private var animador = AnimadorMovil()
    private var grabacion: GrabacionMovil?
    private var enVuelo = 0
    private var grabandoEnVuelo = 0
    private var gpuBloqueada = false
    private var gpuFondoRecordada = false
    private var ultimaPC = Date.distantPast
    private var ultimaCara: Double = 0
    private var ultimoCuadro: GrabacionMovil.Cuadro?
    private var ultimoOrbe = Date.distantPast
    private var orbe: CVPixelBuffer?
    private var parpadeoG: (proximo: Date, hasta: Date?) = (Date().addingTimeInterval(3), nil)
    private var modoPublicado = ""
    private var grabadoPublicado = ""

    static let vivo = (w: 540, h: 720)
    static let chico = (w: 360, h: 480)
    static let fps = 24

    // MARK: Para la app

    /// Una vez, al abrir la app: la capa, la sesión de audio, el controlador de la ventana y el reloj de dibujo.
    @MainActor
    func preparar() {
        guard !preparado else { return }
        preparado = true
        capa.videoGravity = .resizeAspect
        capa.backgroundColor = UIColor.black.cgColor
        capaPC.videoGravity = .resizeAspect
        capaPC.backgroundColor = UIColor.black.cgColor
        var tb: CMTimebase?
        CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &tb)
        if let tb {
            CMTimebaseSetTime(tb, time: CMClockGetTime(CMClockGetHostTimeClock()))
            CMTimebaseSetRate(tb, rate: 1)
            capa.controlTimebase = tb
        }
        activarAudio()
        if AVPictureInPictureController.isPictureInPictureSupported() {
            let fuente = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: capa, playbackDelegate: self)
            fuenteLocal = fuente
            let p = AVPictureInPictureController(contentSource: fuente)
            p.delegate = self
            p.requiresLinearPlayback = true
            p.canStartPictureInPictureAutomaticallyFromInline = UserDefaults.standard.object(forKey: Flotante.claveAuto) as? Bool ?? true
            observaPosible = p.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] c, _ in
                let v = c.isPictureInPicturePossible
                DispatchQueue.main.async { self?.posible = v }
            }
            pip = p
        } else {
            aviso = "Este iPhone no tiene imagen en imagen."
        }
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.ponerApp(true) }
        nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.ponerApp(false) }
        ponerApp(UIApplication.shared.applicationState == .active)
        cola.async { self.arrancarReloj() }
        NSLog("LilacFlotante: preparada (imagen en imagen %@)", pip == nil ? "no" : "sí")
        if pip != nil {
            Task { @MainActor [weak self] in
                while true {
                    await self?.pasoPC()
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                }
            }
        }
    }

    // MARK: El vídeo del PC

    private var dirPC: String { UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? "" }

    /// Cada 4 s, con la app delante y la ventana cerrada: si no tengo el vídeo del PC, lo busco; si lo tengo y se ha
    /// parado (el PC se apaga, o lo deja tras un rato con la app fuera), vuelvo a lo de aquí y lo busco otra vez.
    @MainActor
    private func pasoPC() async {
        guard let p = pip, !p.isPictureInPictureActive, estado.app else { return }
        guard let j = jugador else { await buscarPC(); return }
        if j.currentItem?.status == .failed { dejarPC("el vídeo falla"); return }
        if j.timeControlStatus == .playing { paradoDesde = nil; return }
        if j.timeControlStatus == .paused { j.play() }
        if let t = paradoDesde {
            if Date().timeIntervalSince(t) > 8 { paradoDesde = nil; dejarPC("el vídeo no avanza") }
        } else {
            paradoDesde = Date()
        }
    }

    @MainActor
    private func buscarPC() async {
        let d = dirPC
        guard !d.isEmpty, jugador == nil, !buscandoPC else { return }
        buscandoPC = true
        defer { buscandoPC = false }
        var lista = false
        for _ in 0..<25 {
            guard estado.app, !(pip?.isPictureInPictureActive ?? true) else { return }
            if let r = try? await Lilac.datos(d, "/m/flotante/empieza", espera: 5) {
                if r.1 == 403 || r.1 == 404 { return }
                if r.1 == 200, let o = try? JSONSerialization.jsonObject(with: r.0) as? [String: Any], o["lista"] as? Bool == true { lista = true; break }
            } else {
                return
            }
            try? await Task.sleep(nanoseconds: 800_000_000)
        }
        guard lista, let u = Lilac.url(d, "/m/flotante/directo.m3u8") else { return }
        let j = AVPlayer(url: u)
        j.isMuted = true
        j.allowsExternalPlayback = false
        jugador = j
        capaPC.player = j
        j.play()
        for _ in 0..<24 {
            if j.timeControlStatus == .playing && capaPC.isReadyForDisplay { break }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        guard jugador === j else { return }
        guard j.timeControlStatus == .playing, let p = pip, !p.isPictureInPictureActive else { dejarPC("no arranca"); return }
        p.contentSource = AVPictureInPictureController.ContentSource(playerLayer: capaPC)
        p.requiresLinearPlayback = true
        p.canStartPictureInPictureAutomaticallyFromInline = UserDefaults.standard.object(forKey: Flotante.claveAuto) as? Bool ?? true
        conPC = true
        candado.lock(); _pc = true; candado.unlock()
        cola.async { self.publicar() }
        suceso("app: la ventana flotante pone el vídeo del PC")
    }

    @MainActor
    private func dejarPC(_ por: String) {
        guard let p = pip, !p.isPictureInPictureActive else { return }
        if conPC, let f = fuenteLocal {
            p.contentSource = f
            p.canStartPictureInPictureAutomaticallyFromInline = UserDefaults.standard.object(forKey: Flotante.claveAuto) as? Bool ?? true
        }
        jugador?.pause()
        capaPC.player = nil
        jugador = nil
        if conPC { suceso("app: vuelvo a lo dibujado en el iPhone (\(por))") }
        conPC = false
        candado.lock(); _pc = false; candado.unlock()
        cola.async { self.publicar() }
    }

    /// Lo que pasa en el iPhone, al registro del flotante en el PC (flotante.log de Lilac).
    private func suceso(_ t: String) {
        NSLog("LilacFlotante: %@", t)
        let d = dirPC
        guard !d.isEmpty else { return }
        let limpio = t.replacingOccurrences(of: "&", with: " ").replacingOccurrences(of: "=", with: " ")
        Task.detached { _ = try? await Lilac.datos(d, "/m/flotante/suceso", consulta: "e=" + limpio, espera: 6) }
    }

    /// Mi voz en la ventana: con el vídeo del PC, suena en él (y el PC no la dice dos veces); en la app, callada.
    @MainActor
    private func vozPC(_ on: Bool) {
        guard conPC, let j = jugador else { return }
        j.isMuted = !on
        let d = dirPC
        Task.detached { _ = try? await Lilac.datos(d, "/m/flotante/sonido", consulta: on ? "on=1" : "on=0", espera: 6) }
    }

    /// El botón «Flotante»: abre o cierra la ventana.
    @MainActor
    func alternar() {
        guard let p = pip else { aviso = "Este iPhone no tiene imagen en imagen."; return }
        if p.isPictureInPictureActive {
            p.stopPictureInPicture()
        } else if p.isPictureInPicturePossible {
            reintentar = true
            activarAudio()
            p.startPictureInPicture()
        } else {
            aviso = "Aún no puedo flotar: espera a verme aquí arriba."
        }
    }

    @MainActor
    func ponerAuto(_ v: Bool) {
        pip?.canStartPictureInPictureAutomaticallyFromInline = v
        if v { activarAudio() }
    }

    /// Mi avatar (ya entero en el iPhone): se carga en el hilo de dibujo (si es el mismo, nada).
    func cargar(_ avatar: String, _ ind: IndicePaquete) {
        cola.async {
            if let f = self.figura, f.avatar == avatar, f.indice == ind { return }
            guard let f = FiguraMovil(avatar: avatar, indice: ind) else {
                NSLog("LilacFlotante: no he podido leer la figura de %@", avatar)
                return
            }
            self.montarGPU()
            self.figura = f
            self.animador = AnimadorMovil()
            f.animador = self.animador
            self.renderer?.scene = f.escena
            self.renderer?.pointOfView = f.camara
            self.renderer?.delegate = f
            self.grabacion = GrabacionMovil(avatar: avatar, indice: ind, conCerrados: f.parpadea, tieneHuesos: f.tieneHuesos)
            self.ultimoCuadro = nil
            self.ultimaCara = 0
            DispatchQueue.main.async { self.avatar = avatar }
            self.publicar()
        }
    }

    /// Lo que cuenta el PC: el movimiento que hago allí, la cara que pongo y si pienso.
    func recibir(_ e: EstadoLilac, recibido: Date) {
        cola.async {
            self.ultimaPC = recibido
            guard let fig = self.figura else { return }
            var rep: RepertorioMovil = fig
            if self.conGrabado(), let g = self.grabacion { rep = g }
            self.animador.seguir(e.reloj?.mov, recibido: recibido, rep: rep)
            if let c = e.reloj?.cara, c.id != self.ultimaCara { self.ultimaCara = c.id; fig.caraDelPC(c.nombre) }
            fig.pensando = e.reloj?.pensando ?? false
        }
    }

    // MARK: Estado de la app y de la ventana

    private func ponerApp(_ activa: Bool) {
        candado.lock(); _appActiva = activa; candado.unlock()
        if activa { activarAudio() }
        // (Al volver a la app: si el vídeo del PC se paró mientras estaba fuera, a lo de aquí ya, y se busca de nuevo;
        // así la ventana nunca sale con un vídeo congelado.)
        if activa { Task { @MainActor in if self.conPC, let j = self.jugador, j.timeControlStatus != .playing { self.dejarPC("vuelvo a la app") } } }
        cola.async {
            if activa {
                // (Con la app delante, la GPU vuelve a valer.)
                self.gpuBloqueada = false
            } else {
                let f = UserDefaults.standard.object(forKey: Flotante.claveGPUFondo) as? Date
                self.gpuFondoRecordada = f.map { Date().timeIntervalSince($0) < 7 * 86400 } ?? false
            }
            self.publicar()
        }
    }

    private func ponerPiP(_ v: Bool) {
        candado.lock(); _pipActiva = v; candado.unlock()
        DispatchQueue.main.async { self.activa = v }
        NSLog("LilacFlotante: ventana flotante %@", v ? "abierta" : "cerrada")
    }

    private var estado: (app: Bool, pip: Bool, pausada: Bool, pc: Bool) {
        candado.lock(); defer { candado.unlock() }
        return (_appActiva, _pipActiva, _pausada, _pc)
    }

    private func activarAudio() {
        // (Sin sonar nada y mezclada con lo que suene: tu música no se para.)
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
            try s.setActive(true)
        } catch {
            NSLog("LilacFlotante: sesión de audio: %@", error.localizedDescription)
        }
    }

    // MARK: El hilo de dibujo

    private func arrancarReloj() {
        guard reloj == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: cola)
        t.schedule(deadline: .now(), repeating: 1.0 / Double(Flotante.fps), leeway: .milliseconds(4))
        t.setEventHandler { [weak self] in self?.tic() }
        t.resume()
        reloj = t
    }

    /// ¿Lo grabado? Si lo pides (pruebas), si la GPU acaba de fallar o, siempre, con la app fuera. (29/12/2026, Marcos:
    /// «sale, pero en negro»: en su iPhone, fuera de la app, la GPU no da error, dibuja en negro sin avisar; así que fuera
    /// de la app no se le pide nada a la GPU.)
    private func conGrabado() -> Bool {
        if gpuBloqueada || UserDefaults.standard.bool(forKey: Flotante.claveGrabado) { return true }
        return !estado.app
    }

    private func tic() {
        let e = estado
        // (Ni la app delante ni la ventana abierta: nada que dibujar. Con la ventana en el vídeo del PC, tampoco fuera.)
        guard e.app || (e.pip && !e.pc), !e.pausada else { return }
        let ahora = Date()
        guard let fig = figura else { cuadroOrbe(ahora); return }
        fig.sigoAlPC = ahora.timeIntervalSince(ultimaPC) < 6
        if conGrabado() {
            cuadroGrabado(fig, ahora)
        } else {
            cuadroVivo()
            if e.app { grabarAlgo(fig) }
        }
        publicar()
    }

    private func montarGPU() {
        guard renderer == nil else { return }
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else {
            NSLog("LilacFlotante: sin Metal")
            return
        }
        dispositivo = d
        colaMetal = q
        renderer = SCNRenderer(device: d, options: nil)
        var c: CVMetalTextureCache?
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, d, nil, &c)
        texturas = c
        poolVivo = Flotante.pool(Flotante.vivo.w, Flotante.vivo.h)
        poolGrabar = Flotante.pool(Flotante.chico.w, Flotante.chico.h)
        profVivo = Flotante.profundidad(d, Flotante.vivo.w, Flotante.vivo.h)
        profGrabar = Flotante.profundidad(d, Flotante.chico.w, Flotante.chico.h)
    }

    /// Dibuja un fotograma con SceneKit en un buffer nuevo; al acabar la GPU, hecho(buffer) (o nil si falló).
    private func dibujar(_ w: Int, _ h: Int, pool: CVPixelBufferPool?, profundidad: MTLTexture?, antes: () -> Void = {}, despues: () -> Void = {}, hecho: @escaping (CVPixelBuffer?, Error?) -> Void) -> Bool {
        guard let r = renderer, let q = colaMetal, let pool, let cache = texturas, let profundidad else { return false }
        var pbo: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pbo)
        guard let pb = pbo else { return false }
        var cvo: CVMetalTexture?
        let uso = [kCVMetalTextureUsage as String: NSNumber(value: MTLTextureUsage([.renderTarget, .shaderRead]).rawValue)] as CFDictionary
        guard CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, pb, uso, .bgra8Unorm_srgb, w, h, 0, &cvo) == kCVReturnSuccess,
              let cvt = cvo, let tex = CVMetalTextureGetTexture(cvt), let cb = q.makeCommandBuffer() else { return false }
        let pase = MTLRenderPassDescriptor()
        pase.colorAttachments[0].texture = tex
        pase.colorAttachments[0].loadAction = .clear
        pase.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        pase.colorAttachments[0].storeAction = .store
        pase.depthAttachment.texture = profundidad
        pase.depthAttachment.loadAction = .clear
        pase.depthAttachment.clearDepth = 1
        pase.depthAttachment.storeAction = .dontCare
        antes()
        r.render(atTime: CACurrentMediaTime(), viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: cb, passDescriptor: pase)
        despues()
        cb.addCompletedHandler { b in
            withExtendedLifetime(cvt) {}
            hecho(b.status == .error ? nil : pb, b.error)
        }
        cb.commit()
        return true
    }

    /// En vivo: un fotograma a la ventana.
    private func cuadroVivo() {
        guard enVuelo < 2 else { return }
        let ok = dibujar(Flotante.vivo.w, Flotante.vivo.h, pool: poolVivo, profundidad: profVivo) { [weak self] pb, error in
            self?.cola.async {
                guard let self else { return }
                self.enVuelo -= 1
                if let pb { self.mostrar(pb) } else { self.falloGPU(error) }
            }
        }
        if ok { enVuelo += 1 }
    }

    private func falloGPU(_ error: Error?) {
        guard !gpuBloqueada else { return }
        gpuBloqueada = true
        let fuera = !estado.app
        let ns = error as NSError?
        NSLog("LilacFlotante: la GPU no dibuja (%@, código %ld, %@): sigo con lo grabado", fuera ? "fuera de la app" : "con la app delante", ns?.code ?? -1, ns?.localizedDescription ?? "")
        if fuera { UserDefaults.standard.set(Date(), forKey: Flotante.claveGPUFondo) }
        publicar()
    }

    /// Con la app delante (y la GPU a mano): grabo un par de fotogramas más de lo que me falte.
    private func grabarAlgo(_ fig: FiguraMovil) {
        guard let g = grabacion else { return }
        var n = 0
        while n < 2, grabandoEnVuelo < 3, let t = g.siguiente() {
            n += 1
            let ok = dibujar(Flotante.chico.w, Flotante.chico.h, pool: poolGrabar, profundidad: profGrabar,
                             antes: { fig.poseFija = (t.clip, t.x, t.cerrado) }, despues: { fig.poseFija = nil }) { [weak self] pb, error in
                guard let self else { return }
                self.colaJPEG.async {
                    let datos = pb.flatMap(Flotante.jpeg)
                    self.cola.async {
                        self.grabandoEnVuelo -= 1
                        if pb == nil { self.falloGPU(error) }
                        g.entregar(t, datos)
                    }
                }
            }
            if ok { grabandoEnVuelo += 1 } else { g.entregar(t, nil); break }
        }
    }

    /// Lo grabado: el fotograma que toca (si cambia), con la CPU.
    private func cuadroGrabado(_ fig: FiguraMovil, _ ahora: Date) {
        guard let g = grabacion, g.tiene(fig.indice.reposo) else {
            // (Aún no hay nada grabado: mi foto quieta del paquete, no el negro.)
            cuadroQuieta(fig, ahora)
            return
        }
        guard let p = animador.posicion(ahora, rep: g, sigoAlPC: fig.sigoAlPC) else { return }
        var cerrados = false
        if g.conCerrados {
            if let h = parpadeoG.hasta {
                if ahora >= h { parpadeoG = (ahora.addingTimeInterval(Double.random(in: 0...1) < 0.15 ? 0.25 : Double.random(in: 2.5...6)), nil) } else { cerrados = true }
            } else if ahora >= parpadeoG.proximo {
                parpadeoG.hasta = ahora.addingTimeInterval(0.14)
                cerrados = true
            }
        }
        guard let c = g.cuadro(p.clip, x: p.x, fpsPaquete: fig.indice.fps, cerrados: cerrados), c != ultimoCuadro,
              let img = g.imagen(c), let pb = bufferCPU(img) else { return }
        ultimoCuadro = c
        mostrar(pb)
    }

    /// Sin nada grabado aún: la foto quieta de mi avatar (la del paquete), encajada en la ventana; cada medio segundo.
    private var quieta: (avatar: String, buffer: CVPixelBuffer)?
    private func cuadroQuieta(_ fig: FiguraMovil, _ ahora: Date) {
        guard ahora.timeIntervalSince(ultimoOrbe) > 0.5 else { return }
        ultimoOrbe = ahora
        if quieta?.avatar != fig.avatar {
            let nombre = fig.indice.quieta ?? "quieta.jpg"
            if let img = UIImage(contentsOfFile: AlmacenMovil.shared.url(fig.avatar, nombre).path), let cg = Flotante.encajar(img, Flotante.chico.w, Flotante.chico.h), let pb = bufferCPU(cg) {
                quieta = (fig.avatar, pb)
            }
        }
        if let q = quieta, q.avatar == fig.avatar { mostrar(q.buffer) } else { cuadroOrbe(ahora) }
    }

    /// Una imagen encajada (entera, sobre negro) en w×h.
    static func encajar(_ img: UIImage, _ w: Int, _ h: Int) -> CGImage? {
        let f = UIGraphicsImageRendererFormat.default()
        f.scale = 1
        let r = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: f)
        let k = min(CGFloat(w) / max(img.size.width, 1), CGFloat(h) / max(img.size.height, 1))
        let s = CGSize(width: img.size.width * k, height: img.size.height * k)
        return r.image { c in
            UIColor.black.setFill(); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            img.draw(in: CGRect(x: (CGFloat(w) - s.width) / 2, y: (CGFloat(h) - s.height) / 2, width: s.width, height: s.height))
        }.cgImage
    }

    /// Sin avatar aún: el orbe lila (dibujado una vez), cada medio segundo.
    private func cuadroOrbe(_ ahora: Date) {
        guard ahora.timeIntervalSince(ultimoOrbe) > 0.5 else { return }
        ultimoOrbe = ahora
        if orbe == nil, let img = Flotante.dibujarOrbe(Flotante.chico.w, Flotante.chico.h) { orbe = bufferCPU(img) }
        if let o = orbe { mostrar(o) }
    }

    private func bufferCPU(_ img: CGImage) -> CVPixelBuffer? {
        if poolCPU == nil { poolCPU = Flotante.pool(Flotante.chico.w, Flotante.chico.h) }
        guard let pool = poolCPU else { return nil }
        var pbo: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pbo)
        guard let pb = pbo else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb), bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: Flotante.srgb,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb)))
        return pb
    }

    /// Un fotograma a la capa (y a la ventana flotante), para ahora mismo.
    private func mostrar(_ pb: CVPixelBuffer) {
        if formato == nil || !CMVideoFormatDescriptionMatchesImageBuffer(formato!, imageBuffer: pb) {
            var f: CMVideoFormatDescription?
            CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pb, formatDescriptionOut: &f)
            formato = f
        }
        guard let fd = formato else { return }
        var t = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(Flotante.fps)), presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var sbo: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pb, formatDescription: fd, sampleTiming: &t, sampleBufferOut: &sbo)
        guard let sb = sbo else { return }
        if let adj = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true), CFArrayGetCount(adj) > 0 {
            let d = unsafeBitCast(CFArrayGetValueAtIndex(adj, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(d, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        let r = capa.sampleBufferRenderer
        if r.status == .failed { r.flush() }
        if r.isReadyForMoreMediaData { r.enqueue(sb) }
    }

    /// Lo que se ve en la app: si voy en vivo o con lo grabado, y cómo va la grabación. (Solo si cambia.)
    private func publicar() {
        let m: String
        if estado.pc { m = "En la ventana flotante, el vídeo del PC (como en la web)" }
        else if figura == nil { m = "Esperando a tu avatar (mientras, mi orbe)" }
        else if conGrabado() { m = (grabacion?.tiene(figura!.indice.reposo) ?? false) ? "Con lo grabado (la GPU no me deja fuera de la app)" : "Sin nada grabado aún: abre la app un rato" }
        else { m = "En 3D, en vivo" }
        let gr = grabacion?.progreso ?? ""
        guard m != modoPublicado || gr != grabadoPublicado else { return }
        modoPublicado = m; grabadoPublicado = gr
        DispatchQueue.main.async { self.modo = m; self.grabado = gr }
    }

    // MARK: Utilidades

    static let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func pool(_ w: Int, _ h: Int) -> CVPixelBufferPool? {
        let a: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w,
            kCVPixelBufferHeightKey as String: h,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
        ]
        var p: CVPixelBufferPool?
        CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, a as CFDictionary, &p)
        return p
    }

    static func profundidad(_ d: MTLDevice, _ w: Int, _ h: Int) -> MTLTexture? {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
        t.usage = .renderTarget
        t.storageMode = .private
        return d.makeTexture(descriptor: t)
    }

    /// Un fotograma dibujado, a JPEG (para grabarlo).
    static func jpeg(_ pb: CVPixelBuffer) -> Data? {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb), bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: srgb,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let img = ctx.makeImage() else { return nil }
        let datos = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(datos as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? datos as Data : nil
    }

    /// Mi orbe lila con su anillo, para la ventana mientras no tengo avatar.
    static func dibujarOrbe(_ w: Int, _ h: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let c = CGPoint(x: CGFloat(w) / 2, y: CGFloat(h) * 0.52)
        let r = CGFloat(min(w, h)) * 0.3
        if let g = CGGradient(colorsSpace: srgb, colors: [CGColor(red: 0.88, green: 0.8, blue: 1, alpha: 1), CGColor(red: 0.5, green: 0.32, blue: 0.9, alpha: 1), CGColor(red: 0.12, green: 0.06, blue: 0.28, alpha: 1)] as CFArray, locations: [0, 0.55, 1]) {
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: c.x - r * 0.3, y: c.y + r * 0.3), startRadius: 0, endCenter: c, endRadius: r, options: [])
        }
        ctx.setStrokeColor(CGColor(red: 0.6, green: 0.85, blue: 1, alpha: 0.8))
        ctx.setLineWidth(3)
        ctx.strokeEllipse(in: CGRect(x: c.x - r * 1.35, y: CGFloat(h) * 0.14 - 10, width: r * 2.7, height: 20))
        return ctx.makeImage()
    }
}

// MARK: La ventana flotante (AVKit; se llama en el hilo principal)

extension Flotante: AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        reintentar = false
        ponerPiP(true)
        MainActor.assumeIsolated { vozPC(true) }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        ponerPiP(false)
        MainActor.assumeIsolated { vozPC(false) }
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        NSLog("LilacFlotante: no se abre la ventana: %@", (error as NSError).description)
        // (La primera vez a veces falla y la segunda va: un reintento.)
        if reintentar {
            reintentar = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if pictureInPictureController.isPictureInPicturePossible { pictureInPictureController.startPictureInPicture() }
            }
        } else {
            aviso = "No he podido abrir la ventana flotante: \(error.localizedDescription)"
        }
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        completionHandler(true)
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {
        candado.lock(); _pausada = !playing; candado.unlock()
        DispatchQueue.main.async { pictureInPictureController.invalidatePlaybackState() }
    }

    func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        // (En directo: sin barra de tiempo ni saltos.)
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        estado.pausada
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}

// MARK: Lo grabado

/// Mis movimientos grabados para cuando la GPU no me deja (Caches/flotante/<avatar>/<clave>/<movimiento>.ljp): a 15
/// fotogramas por segundo y 360×480, en JPEG; uno de cada tres, también con los ojos cerrados (el parpadeo). Se graban
/// en orden: el reposo primero y luego lo que el PC hace más a menudo, hasta unos 1.500 fotogramas.
///   .ljp: «LJP1», el tamaño del JSON (u32), el JSON ({fps, w, h, abiertos: [[desde, bytes]], cerrados: {k: [desde,
///   bytes]}}) y los JPEG seguidos.
/// Solo se usa en el hilo de dibujo de Flotante.
final class GrabacionMovil: RepertorioMovil {
    struct Tarea {
        let clip: String
        let k: Int
        let x: Double
        let cerrado: Bool
    }
    struct Cuadro: Equatable {
        let clip: String
        let k: Int
        let cerrado: Bool
    }
    private struct Cabecera: Codable {
        let fps: Int
        let w: Int
        let h: Int
        let abiertos: [[Int]]
        let cerrados: [String: [Int]]
    }
    private struct Clip {
        let fps: Int
        let datos: Data
        let cuerpo: Int
        let abiertos: [[Int]]
        let cerrados: [Int: [Int]]
    }
    private struct EnCurso {
        let clip: String
        let fps: Int
        let n: Int
        var tareas: [Tarea]
        var pendientes: Int
        var abiertos: [Int: Data]
        var cerrados: [Int: Data]
        var fallo: Bool
    }

    let indice: IndicePaquete
    let conCerrados: Bool
    private let carpeta: URL
    private var listos: [String: Clip] = [:]
    private var porGrabar: [String] = []
    private var actual: EnCurso?
    private var cuadros = 0
    private var total = 0
    static let tope = 1500

    init(avatar: String, indice: IndicePaquete, conCerrados: Bool, tieneHuesos: Bool) {
        self.indice = indice
        self.conCerrados = conCerrados
        let fm = FileManager.default
        let raiz = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("flotante", isDirectory: true)
        let delAvatar = raiz.appendingPathComponent(avatar, isDirectory: true)
        let nombre = "\(indice.clave ?? "sin-clave")-v1".replacingOccurrences(of: "/", with: "_")
        carpeta = delAvatar.appendingPathComponent(nombre, isDirectory: true)
        // (Solo lo de este avatar y este paquete: lo demás, fuera.)
        for u in (try? fm.contentsOfDirectory(at: raiz, includingPropertiesForKeys: nil)) ?? [] where u.lastPathComponent != avatar { try? fm.removeItem(at: u) }
        for u in (try? fm.contentsOfDirectory(at: delAvatar, includingPropertiesForKeys: nil)) ?? [] where u.lastPathComponent != nombre { try? fm.removeItem(at: u) }
        try? fm.createDirectory(at: carpeta, withIntermediateDirectories: true)
        guard tieneHuesos else { return }
        // El orden: el reposo y luego como los quiere tener el reloj.
        var orden = [indice.reposo]
        for a in indice.archivosEnOrden {
            if let c = indice.clips.first(where: { $0.huesos == a.nombre }), !orden.contains(c.id) { orden.append(c.id) }
        }
        orden = orden.filter { indice.clip($0)?.huesos != nil }
        for id in orden {
            if let c = leer(id) { listos[id] = c; cuadros += c.abiertos.count } else { porGrabar.append(id) }
        }
        // (Lo que cabe en el tope.)
        var suma = 0
        total = 0
        for id in orden {
            guard let c = indice.clip(id) else { continue }
            let n = listos[id]?.abiertos.count ?? GrabacionMovil.cuantos(c, fpsPaquete: indice.fps).n
            if suma + n > GrabacionMovil.tope, id != indice.reposo { porGrabar.removeAll { $0 == id }; continue }
            suma += n
            total += 1
        }
        NSLog("LilacFlotante: grabado %ld de %ld movimientos (%ld fotogramas)", listos.count, total, cuadros)
    }

    var progreso: String {
        if total == 0 { return "" }
        if porGrabar.isEmpty && actual == nil { return "Movimientos grabados para fuera de la app: \(listos.count)" }
        return "Grabando mis movimientos para fuera de la app: \(listos.count) de \(total)"
    }

    func tiene(_ clip: String) -> Bool { listos[clip] != nil }

    /// Cuántos fotogramas grabo de un movimiento y cada cuántos del paquete.
    private static func cuantos(_ c: IndicePaquete.Clip, fpsPaquete: Int) -> (n: Int, fps: Int, paso: Double) {
        let fp = max(1, fpsPaquete)
        let fps = min(15, fp)
        let paso = Double(fp) / Double(fps)
        return (max(1, Int((Double(max(1, c.n)) / paso).rounded(.up))), fps, paso)
    }

    /// El siguiente fotograma por grabar (o nil si no queda nada o hay que esperar a los que van).
    func siguiente() -> Tarea? {
        if actual == nil {
            guard let id = porGrabar.first, let c = indice.clip(id) else { return nil }
            porGrabar.removeFirst()
            let q = GrabacionMovil.cuantos(c, fpsPaquete: indice.fps)
            var ts: [Tarea] = []
            for k in 0..<q.n {
                let x = min(Double(max(0, c.n - 1)), Double(k) * q.paso)
                ts.append(Tarea(clip: id, k: k, x: x, cerrado: false))
                if conCerrados, k % 3 == 0 { ts.append(Tarea(clip: id, k: k, x: x, cerrado: true)) }
            }
            actual = EnCurso(clip: id, fps: q.fps, n: q.n, tareas: ts, pendientes: 0, abiertos: [:], cerrados: [:], fallo: false)
        }
        guard var a = actual, !a.tareas.isEmpty, !a.fallo else { return nil }
        let t = a.tareas.removeFirst()
        a.pendientes += 1
        actual = a
        return t
    }

    /// Un fotograma grabado (o nil si falló: ese movimiento se deja para otra vez).
    func entregar(_ t: Tarea, _ datos: Data?) {
        guard var a = actual, a.clip == t.clip else { return }
        a.pendientes -= 1
        if let datos {
            if t.cerrado { a.cerrados[t.k] = datos } else { a.abiertos[t.k] = datos }
        } else if !a.fallo {
            a.fallo = true
            porGrabar.append(a.clip)
        }
        actual = a
        guard a.pendientes == 0, a.tareas.isEmpty || a.fallo else { return }
        actual = nil
        guard !a.fallo, a.abiertos.count == a.n else { return }
        guardar(a)
    }

    private func guardar(_ a: EnCurso) {
        var cuerpo = Data()
        var ab: [[Int]] = []
        for k in 0..<a.n {
            guard let d = a.abiertos[k] else { return }
            ab.append([cuerpo.count, d.count]); cuerpo.append(d)
        }
        var ce: [String: [Int]] = [:]
        for (k, d) in a.cerrados.sorted(by: { $0.key < $1.key }) { ce[String(k)] = [cuerpo.count, d.count]; cuerpo.append(d) }
        guard let js = try? JSONEncoder().encode(Cabecera(fps: a.fps, w: Flotante.chico.w, h: Flotante.chico.h, abiertos: ab, cerrados: ce)) else { return }
        var archivo = Data("LJP1".utf8)
        var n = UInt32(js.count).littleEndian
        withUnsafeBytes(of: &n) { archivo.append(contentsOf: $0) }
        archivo.append(js)
        archivo.append(cuerpo)
        let u = carpeta.appendingPathComponent("\(a.clip).ljp")
        guard (try? archivo.write(to: u, options: .atomic)) != nil, let c = leer(a.clip) else { return }
        listos[a.clip] = c
        cuadros += c.abiertos.count
        NSLog("LilacFlotante: grabado %@ (%ld fotogramas, %ld KB)", a.clip, a.n, archivo.count / 1024)
    }

    private func leer(_ clip: String) -> Clip? {
        let u = carpeta.appendingPathComponent("\(clip).ljp")
        guard let d = try? Data(contentsOf: u, options: .alwaysMapped), d.count > 8, d.prefix(4) == Data("LJP1".utf8) else { return nil }
        let b = d.startIndex
        let jl = Int(d[b + 4]) | Int(d[b + 5]) << 8 | Int(d[b + 6]) << 16 | Int(d[b + 7]) << 24
        guard d.count >= 8 + jl, let cab = try? JSONDecoder().decode(Cabecera.self, from: d.subdata(in: (b + 8)..<(b + 8 + jl))), !cab.abiertos.isEmpty else { return nil }
        let cuerpo = 8 + jl
        let cabe: ([Int]) -> Bool = { $0.count == 2 && $0[0] >= 0 && $0[1] > 0 && cuerpo + $0[0] + $0[1] <= d.count }
        guard cab.abiertos.allSatisfy(cabe) else { return nil }
        var ce: [Int: [Int]] = [:]
        for (k, v) in cab.cerrados { if let i = Int(k), cabe(v) { ce[i] = v } }
        return Clip(fps: cab.fps, datos: d, cuerpo: cuerpo, abiertos: cab.abiertos, cerrados: ce)
    }

    /// El fotograma grabado para ese punto del movimiento (x, en fotogramas del paquete).
    func cuadro(_ clip: String, x: Double, fpsPaquete: Int, cerrados: Bool) -> Cuadro? {
        guard let c = listos[clip] else { return nil }
        let n = c.abiertos.count
        let paso = Double(max(1, fpsPaquete)) / Double(max(1, c.fps))
        var k = Int((x / paso).rounded())
        k = (indice.clip(clip)?.bucle ?? false) ? ((k % n) + n) % n : max(0, min(n - 1, k))
        if cerrados {
            // (El cerrado más cerca: los hay uno de cada tres.)
            let kc = Int((Double(k) / 3).rounded()) * 3
            for v in [kc, kc - 3, 0] where c.cerrados[v] != nil { return Cuadro(clip: clip, k: v, cerrado: true) }
        }
        return Cuadro(clip: clip, k: k, cerrado: false)
    }

    func imagen(_ q: Cuadro) -> CGImage? {
        guard let c = listos[q.clip] else { return nil }
        guard let r = q.cerrado ? c.cerrados[q.k] : (q.k < c.abiertos.count ? c.abiertos[q.k] : nil) else { return nil }
        let b = c.datos.startIndex + c.cuerpo + r[0]
        let d = c.datos.subdata(in: b..<(b + r[1]))
        guard let src = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}
