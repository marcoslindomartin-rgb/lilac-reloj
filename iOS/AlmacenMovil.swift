// Los paquetes de mi avatar en el propio iPhone (28/12/2026), para la ventana flotante: Application Support/paquetes/
// <avatar>/, como en el reloj (Watch/Almacen.swift, que no se toca: cada target compila por separado). Se bajan de
// Lilac (GET /m/reloj/<avatar>/…): primero el índice, luego lo que falte, en el orden en que conviene tenerlo. Se
// guardan los de los dos últimos avatares más el que se ve, y fuera de la copia de iCloud (llegan siempre del PC).
// (Lo que se pasa al reloj sigue yendo aparte, por EnlaceTelefono.)
// (30/12/2026) Y las figuritas de la isla dinámica (el campo «isla» del índice), si las hay: pesan poco y van justo
// después de la foto quieta y las caras. Solo aquí: al reloj no se le pasan.
import Foundation

final class AlmacenMovil {
    static let shared = AlmacenMovil()
    /// El último avatar que se vio aquí (para tenerlo en cuanto se abre la app, sin esperar al PC).
    static let claveAvatar = "avatarMovil"
    let raiz: URL
    private let fm = FileManager.default

    init() {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var r = base.appendingPathComponent("paquetes", isDirectory: true)
        try? fm.createDirectory(at: r, withIntermediateDirectories: true)
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? r.setResourceValues(v)
        raiz = r
    }

    static func nombreValido(_ s: String, avatar: Bool = false) -> Bool {
        s.range(of: avatar ? "^[A-Za-z0-9_-]+$" : "^[A-Za-z0-9_.-]+$", options: .regularExpression) != nil && !s.hasPrefix(".")
    }

    func carpeta(_ avatar: String) -> URL { raiz.appendingPathComponent(avatar, isDirectory: true) }
    func url(_ avatar: String, _ archivo: String) -> URL { carpeta(avatar).appendingPathComponent(archivo) }

    func indice(_ avatar: String) -> IndicePaquete? {
        guard AlmacenMovil.nombreValido(avatar, avatar: true), let d = try? Data(contentsOf: url(avatar, "indice.json")) else { return nil }
        return try? JSONDecoder().decode(IndicePaquete.self, from: d)
    }

    /// Un índice nuevo. Si es de otra clave (Lilac rehízo el paquete), lo de antes ya no vale.
    func guardarIndice(_ avatar: String, _ datos: Data) -> IndicePaquete? {
        guard AlmacenMovil.nombreValido(avatar, avatar: true), let nuevo = try? JSONDecoder().decode(IndicePaquete.self, from: datos) else { return nil }
        if let viejo = indice(avatar), viejo.clave != nuevo.clave { try? fm.removeItem(at: carpeta(avatar)) }
        try? fm.createDirectory(at: carpeta(avatar), withIntermediateDirectories: true)
        try? datos.write(to: url(avatar, "indice.json"), options: .atomic)
        return nuevo
    }

    /// ¿Está entero? Por el tamaño que dice el índice (las fotos sueltas, con que estén).
    func tiene(_ avatar: String, _ archivo: String, bytes: Int = 0) -> Bool {
        guard let a = try? fm.attributesOfItem(atPath: url(avatar, archivo).path), let s = (a[.size] as? NSNumber)?.intValue else { return false }
        return bytes > 0 ? s == bytes : s > 0
    }

    /// Lo que falta para tener el paquete entero (sin las figuritas de la isla: si alguna no llega, el avatar sale igual).
    func faltan(_ avatar: String, _ ind: IndicePaquete) -> [IndicePaquete.Archivo] {
        ind.archivosEnOrden.filter { !tiene(avatar, $0.nombre, bytes: $0.bytes) }
    }

    /// (30/12/2026) Las figuritas de la isla que trae el índice (sin repetir, solo con nombres que valgan y que no sean
    /// ya archivos del paquete).
    func archivosIsla(_ ind: IndicePaquete) -> [IndicePaquete.Archivo] {
        let base = Set(ind.archivosEnOrden.map { $0.nombre })
        var vistos = Set<String>()
        var l: [IndicePaquete.Archivo] = []
        for postura in (ind.isla ?? [:]).keys.sorted() {
            for n in ind.isla?[postura] ?? [] where AlmacenMovil.nombreValido(n) && !base.contains(n) && vistos.insert(n).inserted {
                l.append(IndicePaquete.Archivo(nombre: n, bytes: 0))
            }
        }
        return l
    }

    func faltanIsla(_ avatar: String, _ ind: IndicePaquete) -> [IndicePaquete.Archivo] {
        archivosIsla(ind).filter { !tiene(avatar, $0.nombre) }
    }

    /// Las figuritas de la isla que falten, una a una; la que no llegue (el PC no la tiene, o falla la red) se salta.
    /// Devuelve cuántas se han bajado.
    @discardableResult
    func traerIsla(_ base: String, _ avatar: String, _ ind: IndicePaquete) async -> Int {
        guard AlmacenMovil.nombreValido(avatar, avatar: true) else { return 0 }
        var n = 0
        for a in faltanIsla(avatar, ind) {
            if Task.isCancelled { break }
            if await bajar(base, avatar, a.nombre) { n += 1 }
        }
        return n
    }

    /// Un archivo del paquete, de Lilac a su sitio. ¿Ha llegado?
    private func bajar(_ base: String, _ avatar: String, _ nombre: String) async -> Bool {
        // (Sin la caché: Lilac rehace sus paquetes con los mismos nombres.)
        guard let u = Lilac.url(base, Lilac.rutaPaquete(avatar, nombre)),
              let r = try? await URLSession.shared.download(for: URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)) else { return false }
        guard (r.1 as? HTTPURLResponse)?.statusCode == 200 else { try? fm.removeItem(at: r.0); return false }
        poner(avatar, nombre, desde: r.0)
        return true
    }

    /// ¿Están ya mi malla y mi reposo? (Entonces puedo salir en 3D.)
    func tiene3D(_ avatar: String, _ ind: IndicePaquete) -> Bool {
        guard let f = ind.figura, tiene(avatar, f.archivo, bytes: f.bytes),
              let r = ind.clip(ind.reposo), let h = r.huesos else { return false }
        return tiene(avatar, h, bytes: r.huesosBytes ?? 0)
    }

    /// Deja un archivo bajado en su sitio (se mueve).
    private func poner(_ avatar: String, _ archivo: String, desde origen: URL) {
        guard AlmacenMovil.nombreValido(avatar, avatar: true), AlmacenMovil.nombreValido(archivo) else { try? fm.removeItem(at: origen); return }
        try? fm.createDirectory(at: carpeta(avatar), withIntermediateDirectories: true)
        let destino = url(avatar, archivo)
        try? fm.removeItem(at: destino)
        do { try fm.moveItem(at: origen, to: destino) } catch { try? fm.copyItem(at: origen, to: destino); try? fm.removeItem(at: origen) }
    }

    /// Solo los paquetes de los dos últimos avatares (más el que se ve).
    func limpiar(guardando actual: String) {
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: carpeta(actual).path)
        guard let l = try? fm.contentsOfDirectory(at: raiz, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let fecha: (URL) -> Date = { (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        let orden = l.filter { $0.lastPathComponent != actual }.sorted { fecha($0) > fecha($1) }
        for u in orden.dropFirst(2) { try? fm.removeItem(at: u) }
    }

    /// Trae de Lilac el paquete de ese avatar (y clave): el índice si no lo tengo y luego lo que falte, en orden.
    /// Devuelve el índice si queda entero. progreso: (hechos, total), desde el hilo que sea.
    func traer(_ base: String, _ avatar: String, clave: String, progreso: @escaping (Int, Int) -> Void) async -> IndicePaquete? {
        guard AlmacenMovil.nombreValido(avatar, avatar: true) else { return nil }
        var ind = indice(avatar)
        if ind?.clave != clave {
            guard let r = try? await Lilac.datos(base, Lilac.rutaPaquete(avatar, "indice.json"), espera: 15), r.1 == 200,
                  let nuevo = guardarIndice(avatar, r.0) else { return nil }
            ind = nuevo
        }
        guard let ind else { return nil }
        let total = ind.archivosEnOrden.count
        var pendientes = self.faltan(avatar, ind)
        progreso(total - pendientes.count, total)
        // (30/12/2026) Las figuritas de la isla, tras la foto quieta y las caras (pesan poco; las que no lleguen no
        // cuentan: VigiaMovil las vuelve a pedir más tarde).
        var isla = faltanIsla(avatar, ind)
        let antesDeIsla = (ind.quieta == nil ? 0 : 1) + ind.caras.count
        while let a = pendientes.first {
            if Task.isCancelled { return nil }
            if !isla.isEmpty, total - pendientes.count >= antesDeIsla {
                for f in isla { _ = await bajar(base, avatar, f.nombre) }
                isla = []
            }
            guard await bajar(base, avatar, a.nombre) else { return nil }
            pendientes.removeFirst()
            progreso(total - pendientes.count, total)
        }
        for f in isla { _ = await bajar(base, avatar, f.nombre) }
        return pendientes.isEmpty ? ind : nil
    }
}
