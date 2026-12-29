// Lo que enseñan mis widgets del iPhone (29/12/2026): la pantalla de inicio (pequeño y mediano), la pantalla bloqueada
// (circular, rectangular y en línea) y StandBy. La app lo deja en el grupo de apps cada vez que le llega mi estado
// (iOS/WidgetsMovil.swift) y avisa a WidgetKit solo cuando cambia algo que se ve; la extensión (Actividad/) lo lee.
// Un solo JSON en una clave: así la extensión nunca lee la mitad de una cosa y la mitad de otra.
// (Este archivo va en los dos targets.)
import Foundation

enum TiposWidget {
    /// La pantalla de inicio y StandBy.
    static let inicio = "LilacInicio"
    /// La pantalla bloqueada.
    static let bloqueo = "LilacBloqueo"
    /// El botón del centro de control (iOS 18).
    static let control = "LilacControl"
    static let todos = [inicio, bloqueo]
}

struct DatosWidget: Codable, Equatable {
    /// Lo que hago («Trabajando · Repaso del plan»: Lilac.frase).
    var frase: String
    /// thinking, tool, typing, writing, done, error, idle (el color de mi orbe si aún no hay cara).
    var modo: String
    /// Cuántas preguntas mías esperan.
    var preguntas: Int
    /// La más reciente: su texto, su chat y su sesión (al tocar el widget se abre ese hilo).
    var pregunta: String?
    var chat: String?
    var sid: String?
    /// Mi día: tareas terminadas y minutos.
    var tareas: Int?
    var minutos: Int?
    /// Cuándo supe esto del PC.
    var hora: Date
    /// Qué cara del avatar hay en el grupo (avatar|clave): si cambia, se vuelven a dibujar.
    var cara: String?

    static let clave = "widgetDatos"
    /// Pasado este rato sin saber del PC, los widgets lo dicen.
    static let caduca: TimeInterval = 2 * 3600

    static let almacen = UserDefaults(suiteName: CaraIsla.grupo)

    static func leer() -> DatosWidget? {
        guard let d = almacen?.data(forKey: clave) else { return nil }
        return try? JSONDecoder().decode(DatosWidget.self, from: d)
    }

    func escribir() {
        guard let d = try? JSONEncoder().encode(self) else { return }
        DatosWidget.almacen?.set(d, forKey: DatosWidget.clave)
    }

    /// Lo mismo salvo la hora.
    func mismoQue(_ o: DatosWidget) -> Bool {
        var a = self
        a.hora = o.hora
        return a == o
    }

    /// Mi día en una línea («Hoy: 3 tareas · 1 h 35 min»), o nada.
    var dia: String? {
        guard let t = tareas else { return nil }
        let m = minutos ?? 0
        let d = m <= 0 ? "" : m >= 60 ? " · \(m / 60) h \(m % 60) min" : " · \(m) min"
        return t == 0 ? "Hoy aún ninguna tarea" + d : "Hoy: \(t) \(t == 1 ? "tarea" : "tareas")" + d
    }

    /// Al tocar: el hilo de mi pregunta o, si no hay, la lista de hilos.
    var enlace: URL { DatosWidget.enlace(sid: preguntas > 0 ? sid : nil) }

    static func enlace(sid: String?) -> URL {
        if let s = sid, !s.isEmpty, let c = s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))),
           let u = URL(string: "lilacreloj://hilo/\(c)") {
            return u
        }
        return URL(string: "lilacreloj://hilos")!
    }

    /// Para la galería de widgets y las pruebas.
    static let ejemplo = DatosWidget(frase: "Trabajando · Repaso del plan", modo: "tool", preguntas: 1,
                                     pregunta: "¿Sigo con el siguiente paso del plan?", chat: "Repaso del plan", sid: "prueba-1",
                                     tareas: 3, minutos: 95, hora: Date(), cara: nil)
}
