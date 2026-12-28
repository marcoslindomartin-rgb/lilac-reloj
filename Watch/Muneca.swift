// La inclinación de tu muñeca (28/12/2026, «mirarte de verdad»): la gravedad que mide el reloj, comparada con
// cómo lo sueles sostener (una media lenta). Al inclinarlo hacia un lado, giro la cabeza para seguir mirándote.
// Solo mientras me ves (la vista la enciende y la apaga); no pide permisos (no es actividad ni podómetro).
import CoreMotion
import Foundation
import simd

final class Muneca {
    static let shared = Muneca()
    private let movimiento = CMMotionManager()
    private let candado = NSLock()
    private var media = simd_double3(0, -0.5, -0.85)
    private var ahora = simd_double3(0, -0.5, -0.85)

    func encender() {
        guard movimiento.isDeviceMotionAvailable, !movimiento.isDeviceMotionActive else { return }
        movimiento.deviceMotionUpdateInterval = 1.0 / 20
        movimiento.startDeviceMotionUpdates(to: OperationQueue()) { [weak self] d, _ in
            guard let self, let g = d?.gravity else { return }
            let v = simd_double3(g.x, g.y, g.z)
            self.candado.lock()
            self.ahora = v
            // (La media se mueve despacio: unos 3 s para acostumbrarse a una postura nueva.)
            self.media = self.media + (v - self.media) * 0.016
            self.candado.unlock()
        }
    }

    func apagar() { movimiento.stopDeviceMotionUpdates() }

    /// Cuánto he de girar para seguir mirándote: (giro a los lados, cabeceo), en radianes, con tope.
    func mirada() -> (yaw: Float, pitch: Float) {
        candado.lock(); let d = ahora - media; candado.unlock()
        return (Float(max(-0.35, min(0.35, -d.x * 0.9))), Float(max(-0.25, min(0.25, d.y * 0.7))))
    }
}
