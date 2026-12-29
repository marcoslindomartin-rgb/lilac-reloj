// La cara de mi avatar para la isla dinámica (29/12/2026, Marcos: «en la Dynamic Island se ve la esfera morada, lo
// ideal es que se vea el avatar»). La extensión de la isla no ve el almacén de la app: la app deja la cara (la
// cara_0 del paquete, pequeña y redonda) en el grupo de apps, y la isla la lee de ahí. Sin ella (sin grupo, o sin
// paquete aún), la isla sigue con el orbe lila.
import UIKit

enum CaraIsla {
    static let grupo = "group.com.lilac.reloj"
    static let claveCara = "islaCara"
    static let claveMini = "islaCaraMini"

    static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: grupo)?.appendingPathComponent("isla-cara.png")
    }

    /// La cara, si está.
    static func imagen() -> UIImage? {
        url.flatMap { UIImage(contentsOfFile: $0.path) }
    }

    #if !ISLA_EXTENSION
    /// La cara en miniatura para meterla en el estado de la isla: JPEG cuadrado de 40 px (o 32), de menos de 1,4 KB.
    static func mini(desde archivo: URL) -> Data? {
        guard let img = UIImage(contentsOfFile: archivo.path), img.size.width > 0, img.size.height > 0 else { return nil }
        for lado in [40.0, 32.0] as [CGFloat] {
            let f = UIGraphicsImageRendererFormat.default()
            f.scale = 1
            f.opaque = true
            let r = UIGraphicsImageRenderer(size: CGSize(width: lado, height: lado), format: f)
            let k = max(lado / img.size.width, lado / img.size.height)
            let s = CGSize(width: img.size.width * k, height: img.size.height * k)
            for q in [0.7, 0.5, 0.35] as [CGFloat] {
                let d = r.jpegData(withCompressionQuality: q) { c in
                    UIColor.black.setFill(); c.fill(CGRect(x: 0, y: 0, width: lado, height: lado))
                    img.draw(in: CGRect(x: (lado - s.width) / 2, y: (lado - s.height) / 2, width: s.width, height: s.height))
                }
                if d.count <= 1400 { return d }
            }
        }
        return nil
    }

    /// La app: la cara de esa imagen, recortada en redondo a 96 px (pesa poco: la isla tiene poca memoria).
    @discardableResult
    static func poner(desde archivo: URL) -> Bool {
        guard let u = url, let img = UIImage(contentsOfFile: archivo.path), img.size.width > 0, img.size.height > 0 else { return false }
        let lado: CGFloat = 96
        let f = UIGraphicsImageRendererFormat.default()
        f.scale = 1
        let png = UIGraphicsImageRenderer(size: CGSize(width: lado, height: lado), format: f).pngData { _ in
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: lado, height: lado)).addClip()
            let k = max(lado / img.size.width, lado / img.size.height)
            let s = CGSize(width: img.size.width * k, height: img.size.height * k)
            img.draw(in: CGRect(x: (lado - s.width) / 2, y: (lado - s.height) / 2, width: s.width, height: s.height))
        }
        do { try png.write(to: u, options: .atomic); return true } catch { return false }
    }
    #endif
}
