// El avatar que se ve: su paquete (el índice) y su foto quieta, que se enseña mientras llega su 3D.
import UIKit

final class AvatarVisto {
    let avatar: String
    let indice: IndicePaquete

    init(avatar: String, indice: IndicePaquete) {
        self.avatar = avatar
        self.indice = indice
    }

    lazy var quieta: UIImage? = self.indice.quieta.flatMap { UIImage(contentsOfFile: Almacen.shared.url(self.avatar, $0).path) }

    /// ¿Están ya su malla y su reposo? (Entonces se me ve en 3D.)
    var tiene3D: Bool {
        guard let f = indice.figura, Almacen.shared.tiene(avatar, f.archivo, bytes: f.bytes),
              let r = indice.clip(indice.reposo), let h = r.huesos else { return false }
        return Almacen.shared.tiene(avatar, h, bytes: r.huesosBytes ?? 0)
    }

    /// ¿Hay algo que enseñar? Mi 3D, o al menos mi foto quieta.
    var listo: Bool { tiene3D || quieta != nil }
}
