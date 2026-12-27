// Los paquetes en el reloj (Application Support/paquetes/<avatar>/): copias de lo que hace Lilac en el PC.
// Se guardan los de los últimos tres avatares. Las caras van también al grupo de apps, donde las lee la
// complicación (si la firma lo permite; si no, la complicación pone su orbe).
import Foundation
import WidgetKit

final class Almacen {
    static let shared = Almacen()
    static let grupo = "group.com.lilac.reloj"
    let raiz: URL
    private let fm = FileManager.default

    init() {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        raiz = base.appendingPathComponent("paquetes", isDirectory: true)
        try? fm.createDirectory(at: raiz, withIntermediateDirectories: true)
    }

    func carpeta(_ avatar: String) -> URL { raiz.appendingPathComponent(avatar, isDirectory: true) }
    func url(_ avatar: String, _ archivo: String) -> URL { carpeta(avatar).appendingPathComponent(archivo) }

    func indice(_ avatar: String) -> IndicePaquete? {
        guard let d = try? Data(contentsOf: url(avatar, "indice.json")) else { return nil }
        return try? JSONDecoder().decode(IndicePaquete.self, from: d)
    }

    /// Un índice nuevo. Si es de otra clave (Lilac rehízo el paquete), lo de antes ya no vale.
    func guardarIndice(_ avatar: String, _ datos: Data) -> IndicePaquete? {
        guard let nuevo = try? JSONDecoder().decode(IndicePaquete.self, from: datos) else { return nil }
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

    /// Deja un archivo recibido en su sitio (se mueve: el original desaparece al volver).
    func poner(_ avatar: String, _ archivo: String, desde origen: URL) {
        guard avatar.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil,
              archivo.range(of: "^[A-Za-z0-9_.-]+$", options: .regularExpression) != nil else { return }
        try? fm.createDirectory(at: carpeta(avatar), withIntermediateDirectories: true)
        let destino = url(avatar, archivo)
        try? fm.removeItem(at: destino)
        do { try fm.moveItem(at: origen, to: destino) } catch { try? fm.copyItem(at: origen, to: destino) }
    }

    /// Solo los paquetes de los últimos tres avatares (más el que se ve).
    func limpiar(guardando actual: String) {
        guard let l = try? fm.contentsOfDirectory(at: raiz, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let fecha: (URL) -> Date = { (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        let orden = l.filter { $0.lastPathComponent != actual }.sorted { fecha($0) > fecha($1) }
        for u in orden.dropFirst(2) { try? fm.removeItem(at: u) }
    }

    func marcarUsado(_ avatar: String) {
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: carpeta(avatar).path)
    }

    /// Las caras del avatar que se ve, donde las lee la complicación; y que se redibuje.
    func compartirCaras(_ avatar: String, _ ind: IndicePaquete) {
        guard let g = fm.containerURL(forSecurityApplicationGroupIdentifier: Almacen.grupo) else { return }
        var n = 0
        for (i, c) in ind.caras.enumerated() where tiene(avatar, c) {
            let d = g.appendingPathComponent("cara_\(i).png")
            try? fm.removeItem(at: d)
            if (try? fm.copyItem(at: url(avatar, c), to: d)) != nil { n += 1 }
        }
        if n > 0 {
            try? avatar.data(using: .utf8)?.write(to: g.appendingPathComponent("avatar.txt"), options: .atomic)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
