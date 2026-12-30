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

        // (30/12/2026, Marcos: «que en la Dynamic Island te muevas o la uses de forma más animada; ahora solo sales pero
        // no haces más».) iOS no deja animar una Live Activity por su cuenta, pero sí anima cada cambio: mientras la app
        // está viva, la pone al día cada ~1,5 s con la figurita siguiente y, al andar, un poco más allá. Todo opcional,
        // para que una actividad de la versión anterior se siga leyendo.
        /// La figurita de ahora (JPEG de 64×64 sobre negro, 1,8 KB como mucho). Si está, no va caraMini (por los 4 KB).
        var sprite: Data? = nil
        /// Por dónde voy en la franja de la isla: de 0 (a la izquierda) a 1 (a la derecha).
        var x: Double? = nil
        /// Hacia dónde miro: 1, como está dibujada (a la derecha); −1, volteada (a la izquierda).
        var mira: Int? = nil
        /// Lo que digo ahora (mis subtítulos), unos 100 caracteres como mucho.
        var dice: String? = nil
        /// Qué postura es la figurita (reposo, anda, habla, piensa, celebra, duda, duerme).
        var postura: String? = nil
        /// El hilo (la sesión) del chat en el que trabajo, para el botón «Abrir hilo».
        var hilo: String? = nil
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

    // (30/12/2026) Lo de la isla animada.

    /// Por dónde voy en la franja, entre 0 y 1 (en el centro si no se sabe).
    var posX: Double { min(1, max(0, x ?? 0.5)) }

    /// ¿Miro a la izquierda (la figurita, volteada)?
    var volteada: Bool { (mira ?? 1) < 0 }

    /// En la isla compacta, ¿voy por la derecha? Al andar cruzo por detrás de la cámara: de 0 a 0,6, a la izquierda;
    /// de 0,6 a 1, a la derecha. (Sin figurita, siempre a la izquierda, como antes.)
    var porLaDerecha: Bool { sprite != nil && posX > 0.6 }

    /// Dónde voy dentro de mi lado de la isla compacta (de 0 a 1).
    var posLado: Double { porLaDerecha ? (posX - 0.6) / 0.4 : min(1, posX / 0.6) }

    /// El hilo que abre «Abrir hilo»: el de mi pregunta o, si no hay, el del chat en el que trabajo.
    var hiloParaAbrir: String? { pregunta?.sid ?? hilo }

    /// El tramo de trabajo en curso (desde «desde», de dos en dos minutos): lo que va llenando el indicador de trabajo
    /// él solo (ProgressView(timerInterval:)), aunque la app no lo ponga al día. (Dos minutos: lo que tarda la isla en
    /// decir «Sin noticias del PC» si la app deja de ponerla al día; así no se queda llena mucho rato.)
    var tramoDeTrabajo: ClosedRange<Date> {
        let ahora = Date()
        let t = max(0, ahora.timeIntervalSince(desde))
        let inicio = desde.addingTimeInterval(floor(t / 120) * 120)
        return inicio...inicio.addingTimeInterval(120)
    }
}
