// Lo que el reloj mide de sí mismo mientras me ves: fotos por segundo de verdad, batería que gasta y memoria
// libre. Cada 5 minutos se lo manda a Lilac (que lo apunta en el PC), así puedo ajustar la calidad sin un Mac.
import Foundation
import WatchKit
import os

final class Medidor {
    static let shared = Medidor()
    private var cuadros = 0
    private var desde = Date()
    private var ultimoInforme = Date()
    private var bateriaInicio: Float = -1
    private var inicio = Date()
    private(set) var fps: Double = 0
    private var muestras: [Double] = []
    /// (Las fotos se cuentan en el hilo principal; el 3D, en el de SceneKit.)
    private let candado = NSLock()

    init() {
        WKInterfaceDevice.current().isBatteryMonitoringEnabled = true
    }

    /// Una foto (o un fotograma del 3D) dibujada.
    func cuadro() {
        candado.lock(); defer { candado.unlock() }
        cuadros += 1
        let dt = Date().timeIntervalSince(desde)
        if dt >= 2 {
            fps = Double(cuadros) / dt
            muestras.append(fps)
            if muestras.count > 150 { muestras.removeFirst(muestras.count - 150) }
            cuadros = 0
            desde = Date()
        }
    }

    /// Al volver a verme: se empieza a contar de nuevo (lo de con la muñeca bajada no cuenta).
    func reanudar() {
        candado.lock(); defer { candado.unlock() }
        cuadros = 0
        desde = Date()
    }

    func quizaInformar(_ enlace: Enlace, avatar: String?, fpsPaquete: Int?, modo: String = "fotos", tris: Int? = nil) {
        candado.lock(); defer { candado.unlock() }
        let b = WKInterfaceDevice.current().batteryLevel
        if bateriaInicio < 0, b >= 0 { bateriaInicio = b; inicio = Date() }
        guard Date().timeIntervalSince(ultimoInforme) > 300, !muestras.isEmpty else { return }
        ultimoInforme = Date()
        let medio = muestras.reduce(0, +) / Double(muestras.count)
        let minutos = Date().timeIntervalSince(inicio) / 60
        var d: [String: Any] = [
            "app": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            "watchOS": WKInterfaceDevice.current().systemVersion,
            "pantalla": "\(Int(WKInterfaceDevice.current().screenBounds.width))x\(Int(WKInterfaceDevice.current().screenBounds.height))",
            "avatar": avatar ?? "",
            "fpsPaquete": fpsPaquete ?? 0,
            "fpsMedio": (medio * 10).rounded() / 10,
            "fpsMinimo": ((muestras.min() ?? 0) * 10).rounded() / 10,
            "bateria": b,
            "minutos": (minutos * 10).rounded() / 10,
            "via": enlace.via,
            "modo": modo,
        ]
        if let tris { d["tris"] = tris }
        if bateriaInicio >= 0, b >= 0, minutos > 1 { d["bateriaPorHora"] = Double(bateriaInicio - b) / minutos * 60 }
        d["memoriaLibreMB"] = os_proc_available_memory() / 1_048_576
        muestras.removeAll()
        enlace.informar(d)
    }
}
