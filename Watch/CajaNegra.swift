// La caja negra (28/12/2026, Marcos: «se ha cerrado de nuevo»): lo último que hace la app, en un archivo (las 80
// últimas líneas: qué fase, por dónde llega el PC, qué avatar y paquete, qué figura, la voz, la memoria libre…). Si
// la vez anterior no acabó en segundo plano, se cerró de golpe (o watchOS la cerró viéndola o con la muñeca bajada):
// su registro se aparta y va a Lilac (en el informe, tipo «cierre») hasta que llega, para ver qué pasó sin buscar
// informes en el iPhone. (29/12, del repaso: escrito dentro del candado; un arranque en segundo plano no cuenta;
// una reinstalación, con otra versión, tampoco; y se conserva hasta que Lilac o el iPhone lo reciben.)
import Foundation
import os
import WatchKit

final class CajaNegra {
    static let shared = CajaNegra()
    private let candado = NSLock()
    private var lineas: [String] = []
    private let archivo: URL
    private let archivoAnterior: URL
    private let hora: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
    private static let estados = ["activa", "inactiva", "fondo", "muñeca bajada", "muñeca arriba"]
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        archivo = base.appendingPathComponent("caja-negra.txt")
        archivoAnterior = base.appendingPathComponent("caja-negra-anterior.txt")
        if let t = try? String(contentsOf: archivo, encoding: .utf8) {
            let l = t.split(separator: "\n").map(String.init)
            // (Lo que cuenta es el último cambio de estado: si no acabó en segundo plano, fue de golpe.)
            let estados = l.filter { e in e.contains(" arranque ") || CajaNegra.estados.contains { e.hasSuffix(" " + $0) } }
            let ultimo = estados.last ?? ""
            // (Con otra versión, la vez anterior acabó por la reinstalación: no es un cierre.)
            let vAnterior = l.last { $0.contains(" arranque ") }.flatMap { linea -> String? in
                guard let r = linea.range(of: " arranque ") else { return nil }
                return linea[r.upperBound...].split(separator: ",").first.map(String.init)
            }
            if !ultimo.isEmpty, !ultimo.hasSuffix(" fondo"), vAnterior == CajaNegra.version {
                try? t.write(to: archivoAnterior, atomically: true, encoding: .utf8)
            }
        }
        apunta("arranque \(CajaNegra.version), memoria libre \(os_proc_available_memory() / 1_048_576) MB")
        // (Abierta en segundo plano, para darme un archivo o un refresco: no me estás viendo.)
        DispatchQueue.main.async {
            if WKApplication.shared().applicationState == .background { self.apunta("fondo") }
        }
    }

    /// Una línea más (con su hora). Se guarda ya: si la app se cierra de golpe, queda escrita.
    func apunta(_ s: String) {
        candado.lock()
        defer { candado.unlock() }
        lineas.append("\(hora.string(from: Date())) \(s)")
        if lineas.count > 80 { lineas.removeFirst(lineas.count - 80) }
        try? lineas.joined(separator: "\n").write(to: archivo, atomically: true, encoding: .utf8)
    }

    /// El registro de la vez anterior, si se cerró de golpe y aún no ha llegado a Lilac.
    func cierrePendiente() -> [String]? {
        guard let t = try? String(contentsOf: archivoAnterior, encoding: .utf8) else { return nil }
        let l = t.split(separator: "\n").map(String.init)
        return l.isEmpty ? nil : l
    }

    /// Ya llegó: fuera.
    func cierreEnviado() {
        try? FileManager.default.removeItem(at: archivoAnterior)
    }
}
