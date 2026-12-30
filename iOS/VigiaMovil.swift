// Lo que vigila el iPhone por su cuenta (28/12/2026), para la ventana flotante y la Live Activity: mi estado ligero
// (GET /m/estado?reloj=1) cada 2 s mientras la app esté viva (delante o, fuera, con la ventana flotante abierta, que
// la mantiene viva); con él, mi movimiento y mi cara a la ventana, la isla al día y, si cambio de avatar en el PC, su
// paquete al almacén del iPhone. Sin la dirección, nada. (El relevo con el reloj va aparte, en EnlaceTelefono.)
// (29/12/2026) Y mis widgets al día (EscritorWidget, en WidgetsMovil.swift: él decide cuándo recargarlos).
// (30/12/2026) Y las figuritas de la isla (FigurasIsla) del avatar que está en el iPhone; las que no llegaron, se vuelven
// a pedir como mucho cada minuto.
import Foundation
import UIKit

@MainActor
final class VigiaMovil: ObservableObject {
    static let shared = VigiaMovil()

    @Published private(set) var estado: EstadoLilac?
    @Published private(set) var ultima: Date?
    /// Cómo va el paquete de mi avatar en el iPhone (para la app).
    @Published private(set) var paquete = ""
    /// (29/12/2026) Desde cuándo hago lo que hago (el reloj de la píldora de la app: «Trabajando · <chat> · 3:35»).
    /// Mientras trabajo en el mismo chat no se reinicia, aunque pase de pensar a usar una herramienta.
    @Published private(set) var modoDesde = Date()
    private var modoVisto = ""

    private var tarea: Task<Void, Never>?
    private var trayendo: String?
    /// (30/12/2026) La última vez que se pidieron las figuritas de la isla que faltaban.
    private var islaPedida = Date.distantPast
    private var trayendoIsla = false

    private var dir: String { UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? "" }

    /// Una vez: el último avatar que hay aquí (sin esperar al PC) y el bucle.
    func arrancar() {
        guard tarea == nil else { return }
        if let a = UserDefaults.standard.string(forKey: AlmacenMovil.claveAvatar), let ind = AlmacenMovil.shared.indice(a), AlmacenMovil.shared.tiene3D(a, ind) {
            Flotante.shared.cargar(a, ind)
            FigurasIsla.shared.preparar(a, ind)
            paquete = "Avatar \(a) en el iPhone."
        }
        tarea = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let viva = UIApplication.shared.applicationState != .background || Flotante.shared.activa
                if viva { await self.paso() }
                try? await Task.sleep(nanoseconds: viva ? 2_000_000_000 : 5_000_000_000)
            }
        }
    }

    /// (29/12/2026) Ya, sin esperar a la próxima vuelta (al deslizar para recargar los hilos).
    func pedirYa() async { await paso() }

    private func paso() async {
        let d = dir
        guard !d.isEmpty else { return }
        let e = try? await Lilac.pedir(d)
        let ahora = Date()
        if let e {
            if estado != e { estado = e }
            ultima = ahora
            let m = Lilac.activa(e) ? "activa|" + (e.estado?.titulo ?? "") : (e.estado?.mode ?? "idle")
            if m != modoVisto { modoVisto = m; modoDesde = ahora }
            Flotante.shared.recibir(e, recibido: ahora)
            comprobarPaquete(e, d)
            await ActividadMovil.shared.recibir(e)
            EsferaReloj.avisar(e)
            EscritorWidget.recibir(e)
        } else if let u = ultima, ahora.timeIntervalSince(u) < 30 {
            // (Un fallo suelto: me quedo con lo último un rato.)
        } else {
            estado = nil
            await ActividadMovil.shared.recibir(nil)
        }
    }

    /// Si el PC tiene listo un paquete que aquí no está entero, se trae; si ya está, a la ventana.
    private func comprobarPaquete(_ e: EstadoLilac, _ d: String) {
        guard let p = e.reloj?.paquete, p.listo, let clave = p.clave else {
            if let p = e.reloj?.paquete, !p.listo { paquete = "Avatar \(p.avatar): preparándolo en el PC…" }
            return
        }
        let al = AlmacenMovil.shared
        if let ind = al.indice(p.avatar), ind.clave == clave, al.faltan(p.avatar, ind).isEmpty {
            ponerAvatar(p.avatar, ind)
            return
        }
        let k = "\(p.avatar)/\(clave)"
        guard trayendo != k else { return }
        trayendo = k
        let avatar = p.avatar
        Task { [weak self] in
            let ind = await al.traer(d, avatar, clave: clave) { hechos, total in
                Task { @MainActor in self?.paquete = "Trayendo tu avatar al iPhone… \(hechos)/\(total)" }
            }
            guard let self else { return }
            self.trayendo = nil
            if let ind { self.ponerAvatar(avatar, ind) } else { self.paquete = "No he podido traer tu avatar al iPhone: lo intento otra vez." }
        }
    }

    private func ponerAvatar(_ a: String, _ ind: IndicePaquete) {
        if UserDefaults.standard.string(forKey: AlmacenMovil.claveAvatar) != a {
            UserDefaults.standard.set(a, forKey: AlmacenMovil.claveAvatar)
            AlmacenMovil.shared.limpiar(guardando: a)
        }
        let t = "Avatar \(a) en el iPhone."
        if paquete != t { paquete = t }
        Flotante.shared.cargar(a, ind)
        // (30/12/2026) Mis figuritas para la isla (una vez por avatar y paquete) y, si faltan algunas, otra vez a por ellas.
        FigurasIsla.shared.preparar(a, ind)
        let d = dir
        if !trayendoIsla, !d.isEmpty, Date().timeIntervalSince(islaPedida) > 60 {
            islaPedida = Date()
            if !AlmacenMovil.shared.faltanIsla(a, ind).isEmpty {
                trayendoIsla = true
                Task { [weak self] in
                    let n = await AlmacenMovil.shared.traerIsla(d, a, ind)
                    self?.trayendoIsla = false
                    if n > 0 { FigurasIsla.shared.preparar(a, ind, forzar: true) }
                }
            }
        }
        // (La cara del avatar para la isla: una vez por avatar y paquete.)
        let k = "\(a)|\(ind.clave ?? "")"
        if UserDefaults.standard.string(forKey: CaraIsla.claveCara) != k || UserDefaults.standard.data(forKey: CaraIsla.claveMini) == nil, let c = ind.caras.first {
            let u = AlmacenMovil.shared.url(a, c)
            // (En el grupo para los widgets, si la firma lo da; y en miniatura para la isla, que va en su estado.)
            CaraIsla.poner(desde: u)
            if let m = CaraIsla.mini(desde: u) { UserDefaults.standard.set(m, forKey: CaraIsla.claveMini) }
            UserDefaults.standard.set(k, forKey: CaraIsla.claveCara)
        }
    }
}
