// Mis figuritas para la isla dinámica (30/12/2026, Marcos: «que en la Dynamic Island te muevas o la uses de forma más
// animada; ahora solo sales pero no haces más»). El PC las pone en el paquete del avatar (el campo «isla» del índice:
// JPEG de 64×64 sobre negro, por postura: reposo, anda, habla, piensa, celebra, duda, duerme) y AlmacenMovil las baja.
// Aquí se leen una vez por avatar y paquete y se dejan listas para ir dentro del estado de la Live Activity, que no
// admite más de 4 KB: cada una, de 1,8 KB como mucho (si pesa más, se vuelve a comprimir, más pequeña si hace falta).
// Si falta una postura, se usa la más parecida que haya; sin ninguna, la isla sigue como antes (la cara o el orbe).
import Foundation
import UIKit

@MainActor
final class FigurasIsla {
    static let shared = FigurasIsla()
    /// Lo que puede pesar una figurita dentro del estado de la isla.
    nonisolated static let tope = 1800
    /// Las posturas que conozco, en el orden en que se enseñan en la vista previa.
    static let posturas = ["reposo", "anda", "habla", "piensa", "celebra", "duda", "duerme"]
    /// Si falta una postura, la que se pone en su lugar.
    static let respaldo: [String: [String]] = [
        "anda": ["reposo"], "habla": ["reposo"], "piensa": ["reposo"], "celebra": ["habla", "reposo"],
        "duda": ["piensa", "reposo"], "duerme": ["reposo"], "reposo": [],
    ]

    /// Las figuritas listas, por postura.
    private(set) var cuadros: [String: [Data]] = [:]
    /// ¿De cuerpo entero? (Un busto no anda.)
    private(set) var cuerpo = true
    /// De qué avatar, paquete y figuritas son.
    private var clave = ""
    private var preparando = ""

    /// ¿Hay alguna?
    var hay: Bool { cuadros.values.contains { !$0.isEmpty } }
    /// ¿Puedo andar por la isla? (De cuerpo entero y con figuritas de andar.)
    var anda: Bool { cuerpo && !(cuadros["anda"] ?? []).isEmpty }

    /// Las de esa postura o, si faltan, las de la más parecida (y si no, las primeras que haya).
    func de(_ postura: String) -> [Data] {
        if let c = cuadros[postura], !c.isEmpty { return c }
        for p in FigurasIsla.respaldo[postura] ?? [] {
            if let c = cuadros[p], !c.isEmpty { return c }
        }
        for p in FigurasIsla.posturas where p != "anda" {
            if let c = cuadros[p], !c.isEmpty { return c }
        }
        return cuadros.values.first { !$0.isEmpty } ?? []
    }

    /// Una postura en la vista previa de las pruebas: cuántas figuritas tiene, lo que pesa la mayor y la primera.
    struct Resumen: Identifiable {
        let postura: String
        let n: Int
        let bytes: Int
        let primera: Data?
        var id: String { postura }
    }

    /// Para la vista previa de las pruebas, todas las posturas (también las que faltan).
    var resumen: [Resumen] {
        let otras = cuadros.keys.filter { !FigurasIsla.posturas.contains($0) }.sorted()
        return (FigurasIsla.posturas + otras).map { p in
            let c = cuadros[p] ?? []
            return Resumen(postura: p, n: c.count, bytes: c.map { $0.count }.max() ?? 0, primera: c.first)
        }
    }

    /// Las de este avatar y paquete (una vez; forzar: otra vez, porque han llegado figuritas que faltaban).
    func preparar(_ avatar: String, _ ind: IndicePaquete, forzar: Bool = false) {
        let isla = ind.isla ?? [:]
        let k = "\(avatar)|\(ind.clave ?? "")|" + isla.keys.sorted().map { "\($0)=\(isla[$0]?.joined(separator: ",") ?? "")" }.joined(separator: ";")
        guard forzar || (k != clave && k != preparando) else { return }
        preparando = k
        let al = AlmacenMovil.shared
        // (Las rutas de lo que ya está en el iPhone, por postura y en su orden.)
        var rutas: [String: [URL]] = [:]
        for (p, nombres) in isla {
            rutas[p] = nombres.filter { AlmacenMovil.nombreValido($0) && al.tiene(avatar, $0) }.map { al.url(avatar, $0) }
        }
        let cuerpo = ind.cuerpo
        Task.detached(priority: .utility) {
            var listos: [String: [Data]] = [:]
            for (p, us) in rutas {
                let c = us.compactMap { u in (try? Data(contentsOf: u)).flatMap { FigurasIsla.ajustar($0) } }
                if !c.isEmpty { listos[p] = c }
            }
            let hechas = listos
            await MainActor.run {
                let f = FigurasIsla.shared
                guard f.preparando == k else { return }
                f.cuadros = hechas
                f.cuerpo = cuerpo
                f.clave = k
                f.preparando = ""
                NSLog("LilacFlotante: figuritas de la isla: %@", hechas.keys.sorted().map { p in "\(p) \(hechas[p]?.count ?? 0) (\(hechas[p]?.map { $0.count }.max() ?? 0) B)" }.joined(separator: ", "))
            }
        }
    }

    /// Sin figuritas (otro avatar sin ellas).
    func vaciar() {
        cuadros = [:]
        clave = ""
        preparando = ""
    }

    /// Una figurita lista para el estado de la isla: tal cual si pesa 1,8 KB o menos; si no, otra vez en JPEG, cada vez
    /// con menos calidad y, si no basta, más pequeña (sobre negro y entera, sin recortar). nil si no es una imagen.
    nonisolated static func ajustar(_ d: Data, tope: Int = FigurasIsla.tope) -> Data? {
        guard let img = UIImage(data: d), img.size.width > 0, img.size.height > 0 else { return nil }
        if d.count <= tope { return d }
        for lado in [64.0, 56.0, 48.0, 40.0] as [CGFloat] {
            let f = UIGraphicsImageRendererFormat.default()
            f.scale = 1
            f.opaque = true
            let r = UIGraphicsImageRenderer(size: CGSize(width: lado, height: lado), format: f)
            let k = min(lado / img.size.width, lado / img.size.height)
            let s = CGSize(width: img.size.width * k, height: img.size.height * k)
            for q in [0.7, 0.55, 0.4, 0.3] as [CGFloat] {
                let j = r.jpegData(withCompressionQuality: q) { c in
                    UIColor.black.setFill()
                    c.fill(CGRect(x: 0, y: 0, width: lado, height: lado))
                    img.draw(in: CGRect(x: (lado - s.width) / 2, y: (lado - s.height) / 2, width: s.width, height: s.height))
                }
                if j.count <= tope { return j }
            }
        }
        return nil
    }
}
