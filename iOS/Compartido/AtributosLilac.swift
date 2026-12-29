// Mi Live Activity (28/12/2026): lo que hago en el PC en la isla dinámica, en la pantalla bloqueada y en StandBy y,
// si te he dejado una pregunta, su texto con «Sí» y «No». La comparten la app del iPhone (que la empieza, la pone al
// día cada pocos segundos mientras está viva y la acaba tras un rato en reposo) y su extensión de widgets (Actividad/,
// que la dibuja). Sin push de Apple: solo se pone al día desde la app.
// (Este archivo y los demás de iOS/Compartido van en los dos targets.)
import ActivityKit
import Foundation

struct AtributosLilac: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// thinking, tool, typing, writing, done, error, idle; «sin»: sin conexión con el PC.
        var modo: String
        /// El título del chat en el que trabajo.
        var titulo: String
        var herramienta: String?
        /// Desde cuándo estoy en este modo (el contador de la isla va solo, sin ponerla al día).
        var desde: Date
        /// Mi pregunta más reciente sin contestar (si hay).
        var pregunta: PreguntaIsla?
        /// Cuántas preguntas mías esperan (contando la que se ve).
        var pendientes: Int
        /// Mi día: tareas terminadas y minutos.
        var tareas: Int?
        var minutos: Int?
        /// Unos segundos: lo que acabas de contestar desde aquí («Sí» enviado…) o si no ha llegado.
        var aviso: String?
        /// (29/12/2026) Qué cara del avatar hay en el grupo (avatar|clave): si cambia, la isla se vuelve a dibujar.
        var cara: String? = nil
        /// (29/12/2026, Marcos: «en la isla sigue apareciendo una esfera morada».) La cara en miniatura, dentro del propio
        /// estado (un JPEG de ~1,5 KB; el estado admite 4 KB): así llega a la isla aunque la firma no dé grupo de apps.
        var caraMini: Data? = nil
    }

    struct PreguntaIsla: Codable, Hashable {
        /// La sesión (el chat) a la que va la respuesta.
        var sid: String
        /// Cuándo pregunté (con sid, la identifica).
        var at: Double
        var chat: String
        var texto: String
        /// Si se me puede contestar desde aquí (el chat está abierto en el PC).
        var puedeResponder: Bool
    }

    /// (Lo fijo mientras dura: solo el nombre.)
    var nombre: String
}

extension AtributosLilac.ContentState {
    /// ¿Estoy haciendo algo ahora?
    var activa: Bool { ["thinking", "tool", "typing", "writing"].contains(modo) }

    var etiqueta: String {
        switch modo {
        case "thinking": return "Pensando"
        case "tool": return "Trabajando"
        case "typing", "writing": return "Escribiendo"
        case "done": return "Terminado"
        case "error": return "Algo ha fallado"
        case "sin": return "Sin conexión con el PC"
        default: return "En reposo"
        }
    }

    var simbolo: String {
        switch modo {
        case "thinking": return "sparkles"
        case "tool": return "hammer.fill"
        case "typing", "writing": return "pencil"
        case "done": return "checkmark"
        case "error": return "exclamationmark.triangle.fill"
        case "sin": return "wifi.slash"
        default: return "moon.zzz.fill"
        }
    }

    /// Mi día en una línea («3 tareas · 1 h 35 min»), o nada.
    var dia: String? {
        guard let t = tareas else { return nil }
        let m = minutos ?? 0
        let d = m <= 0 ? "" : m >= 60 ? " · \(m / 60) h \(m % 60) min" : " · \(m) min"
        return t == 0 ? "Hoy aún ninguna tarea terminada" + d : "Hoy: \(t) \(t == 1 ? "tarea" : "tareas")" + d
    }
}
