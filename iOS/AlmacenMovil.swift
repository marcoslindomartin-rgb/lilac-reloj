// Los paquetes de mi avatar en el propio iPhone (28/12/2026), para la ventana flotante: Application Support/paquetes/
// <avatar>/, como en el reloj (Watch/Almacen.swift, que no se toca: cada target compila por separado). Se bajan de
// Lilac (GET /m/reloj/<avatar>/…): primero el índice, luego lo que falte, en el orden en que conviene tenerlo. Se
// guardan los de los dos últimos avatares más el que se ve, y fuera de la copia de iCloud (llegan siempre del PC).
// (Lo que se pasa al reloj sigue yendo aparte, por EnlaceTelefono.)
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

    func faltan(_ avatar: String, _ ind: IndicePaquete) -> [IndicePaquete.Archivo] {
        ind.archivosEnOrden.filter { !tiene(avatar, $0.nombre, bytes: $0.bytes) }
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
        while let a = pendientes.first {
            if Task.isCancelled { return nil }
            // (Sin la caché: Lilac rehace sus paquetes con los mismos nombres.)
            guard let u = Lilac.url(base, Lilac.rutaPaquete(avatar, a.nombre)),
                  let r = try? await URLSession.shared.download(for: URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)) else { return nil }
            guard (r.1 as? HTTPURLResponse)?.statusCode == 200 else { try? fm.removeItem(at: r.0); return nil }
            poner(avatar, a.nombre, desde: r.0)
            pendientes.removeFirst()
            progreso(total - pendientes.count, total)
        }
        return pendientes.isEmpty ? ind : nil
    }
}
