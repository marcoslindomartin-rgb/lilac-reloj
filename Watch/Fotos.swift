// Las fotos de los movimientos, listas para dibujar: cada .lrj se abre mapeado y sus fotos se descomprimen
// por adelantado en segundo plano (las siguientes a la que se ve), con unas pocas guardadas.
import Foundation
import ImageIO
import UIKit

final class Fotos {
    let avatar: String
    let indice: IndicePaquete
    private var abiertos: [String: LRJ] = [:]
    private let cache = NSCache<NSString, UIImage>()
    private let cola = DispatchQueue(label: "lilac.fotos", qos: .userInitiated)
    private let candado = NSLock()
    private var enCurso = Set<String>()

    init(avatar: String, indice: IndicePaquete) {
        self.avatar = avatar
        self.indice = indice
        cache.countLimit = 40
    }

    /// ¿Está ya en el reloj ese movimiento?
    func tiene(_ clip: String) -> Bool {
        guard let c = indice.clip(clip) else { return false }
        return Almacen.shared.tiene(avatar, c.archivo, bytes: c.bytes)
    }

    private func lrj(_ clip: String) -> LRJ? {
        if let l = abiertos[clip] { return l }
        guard let c = indice.clip(clip), tiene(clip), let l = LRJ(url: Almacen.shared.url(avatar, c.archivo)) else { return nil }
        abiertos[clip] = l
        return l
    }

    private static func descomprimir(_ d: Data) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(d as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
        return UIImage(cgImage: img)
    }

    /// La foto i del movimiento (desde el hilo principal). Si aún no está descomprimida, se hace ya; y se
    /// preparan las siguientes.
    func imagen(_ clip: String, _ i: Int, adelante: Int = 1) -> UIImage? {
        guard let l = lrj(clip) else { return nil }
        let n = l.cuantas
        let k = ((i % n) + n) % n
        let clave = "\(clip)/\(k)" as NSString
        let img = self.cache.object(forKey: clave) ?? {
            let im = Fotos.descomprimir(l.foto(k))
            if let im { self.cache.setObject(im, forKey: clave) }
            return im
        }()
        for p in 1...4 { preparar(clip, l, ((k + p * adelante) % n + n) % n) }
        return img
    }

    private func preparar(_ clip: String, _ l: LRJ, _ k: Int) {
        let clave = "\(clip)/\(k)"
        if cache.object(forKey: clave as NSString) != nil { return }
        candado.lock()
        let nueva = enCurso.insert(clave).inserted
        candado.unlock()
        guard nueva else { return }
        cola.async { [weak self] in
            if let im = Fotos.descomprimir(l.foto(k)) { self?.cache.setObject(im, forKey: clave as NSString) }
            self?.candado.lock()
            self?.enCurso.remove(clave)
            self?.candado.unlock()
        }
    }

    /// La foto para la muñeca bajada.
    lazy var quieta: UIImage? = self.indice.quieta.flatMap { UIImage(contentsOfFile: Almacen.shared.url(self.avatar, $0).path) }
}
