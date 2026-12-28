// La caja negra (28/12/2026, Marcos: «se ha cerrado de nuevo»): lo último que hace la app, en un archivo (las 80
// últimas líneas: qué fase, por dónde llega el PC, qué avatar y paquete, qué figura, la voz, la memoria libre…). Si
// la vez anterior no acabó en segundo plano ni con la muñeca bajada, se cerró de golpe: al arrancar, su registro va a
// Lilac (en el informe, tipo «cierre») para ver qué pasó, sin buscar informes en el iPhone.
import Foundation
import os

final class CajaNegra {
    static let shared = CajaNegra()
    private let candado = NSLock()
    private var lineas: [String] = []
    private let archivo: URL
    private var anterior: [String] = []
    private var enviado = false
    private let hora: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        archivo = base.appendingPathComponent("caja-negra.txt")
        if let t = try? String(contentsOf: archivo, encoding: .utf8) {
            let l = t.split(separator: "\n").map(String.init)
            if let u = l.last, !(u.hasSuffix(" fondo") || u.hasSuffix(" muñeca bajada")) { anterior = l }
        }
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        apunta("arranque \(v), memoria libre \(os_proc_available_memory() / 1_048_576) MB")
    }

    /// Una línea más (con su hora). Se guarda ya: si la app se cierra de golpe, queda escrita.
    func apunta(_ s: String) {
        candado.lock()
        lineas.append("\(hora.string(from: Date())) \(s)")
        if lineas.count > 80 { lineas.removeFirst(lineas.count - 80) }
        let copia = lineas.joined(separator: "\n")
        candado.unlock()
        try? copia.write(to: archivo, atomically: true, encoding: .utf8)
    }

    /// El registro de la vez anterior, si se cerró de golpe (una sola vez).
    func cierrePendiente() -> [String]? {
        candado.lock(); defer { candado.unlock() }
        guard !enviado, !anterior.isEmpty else { return nil }
        enviado = true
        return anterior
    }
}
