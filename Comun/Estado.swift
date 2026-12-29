// Lo que Lilac cuenta de sí misma (GET <dirección>/m/estado, lo mismo que lee la página de Lilac en el
// móvil): lo que hago en el PC, el movimiento que hago ahora (para que el reloj haga lo mismo a la vez),
// lo que digo y cómo va el paquete de mi avatar para el reloj.
import Foundation

struct EstadoLilac: Codable, Equatable {
    struct Sesion: Codable, Equatable {
        let mode: String?
        let tool: String?
        let titulo: String?
    }
    /// El movimiento que hago en el PC: cuál, en qué segundo iba al pedirlo, si es un bucle, si va al
    /// revés (levantarme) y a qué ritmo (andar).
    struct Mov: Codable, Equatable {
        let id: String
        let s: Double
        let bucle: Bool?
        let rev: Bool?
        let ritmo: Double?
    }
    /// Lo que estoy diciendo (los subtítulos), y hace cuánto empecé.
    struct Dice: Codable, Equatable {
        let texto: String
        let hace: Double?
    }
    /// El paquete del reloj del avatar que tengo puesto: si está, su clave (cambia si hay que rehacerlo) y
    /// si se está haciendo.
    struct Paquete: Codable, Equatable {
        let avatar: String
        let listo: Bool
        let clave: String?
        let haciendo: Bool?
        let progreso: Double?
    }
    /// La cara que pongo ahora por lo que pasa en el PC (termino, pregunto, falla algo, me dictas): una vez por id.
    struct Cara: Codable, Equatable {
        let nombre: String
        let id: Double
    }
    /// Mi día: tareas terminadas, minutos, errores, en qué trabajo y cuántas preguntas mías esperan.
    struct Resumen: Codable, Equatable {
        let tareas: Int
        let minutos: Int?
        let errores: Int?
        let haciendo: [String]?
        let sinContestar: Int?
    }
    /// Una pregunta mía sin contestar: de qué chat, lo que pregunté y si se le puede contestar desde aquí.
    struct Pregunta: Codable, Equatable, Identifiable {
        let sid: String
        let chat: String
        let tipo: String?
        let texto: String?
        let at: Double
        let responder: Bool?
        // (Int64: en el Ultra 1, Int es de 32 bits y un tiempo en milisegundos no cabe: la app se cerraba.)
        var id: String { "\(sid)|\(Int64(at))" }
    }
    struct Reloj: Codable, Equatable {
        let mov: Mov?
        let dice: Dice?
        let paquete: Paquete?
        let cara: Cara?
        let pensando: Bool?
        let resumen: Resumen?
        let preguntas: [Pregunta]?
    }
    /// Una frase que he dicho (su audio, en /m/voz/<id>.wav): la lista de las últimas, solo para ti.
    struct Voz: Codable, Equatable {
        let id: Int
        let tono: String?
        let seguido: Bool?
        let texto: String?
    }
    let estado: Sesion?
    let avatar: String?
    let reloj: Reloj?
    let voces: [Voz]?
    /// Cuándo arrancó Lilac (si cambia, los números de las voces empiezan de nuevo).
    let arranque: Double?
}

/// (28/12/2026) Los hilos: los chats de ahora, con su estado, mi pregunta si la hay y lo último que dije
/// (GET /m/reloj/hilos); y de uno, sus últimas frases, tuyas y mías (GET /m/reloj/hilo?id=).
struct Hilo: Codable, Equatable, Identifiable {
    let id: String
    let titulo: String
    let proyecto: String?
    let mode: String?
    let abierto: Bool?
    let pregunta: String?
    let tipo: String?
    let ultima: String?
    let t: Double?
}
struct ListaHilos: Codable { let hilos: [Hilo] }
/// (29/12/2026) Mis avatares (GET /m/reloj/avatares); su miniatura, en /avatares/miniaturas/<id>.png.
struct AvatarLilac: Codable, Equatable, Identifiable {
    let id: String
    let nombre: String
    let actual: Bool?
    let cuerpo: Bool?
}
struct ListaAvatares: Codable { let avatares: [AvatarLilac] }
struct FraseHilo: Codable, Equatable, Identifiable {
    let quien: String
    let texto: String
    let t: Double
    var id: String { "\(Int64(t))|\(quien)|\(texto.prefix(16))" }
}
struct FrasesHilo: Codable { let id: String; let frases: [FraseHilo] }

/// Lo que dictaste en el reloj, ya en el PC: lo que entendió y adónde fue (un chat, una orden…).
struct Dictado: Codable, Equatable {
    let texto: String
    /// Adónde fue (nada si era para un chat que el PC no encuentra: entonces error = "chat").
    let a: String?
    let error: String?
}

enum Lilac {
    static let claveDireccion = "direccionLilac"

    /// Una frase corta para debajo de mí.
    static func frase(_ e: EstadoLilac?) -> String {
        guard let s = e?.estado else { return "Sin conexión con el PC" }
        let chat = (s.titulo ?? "").isEmpty ? "" : " · " + (s.titulo ?? "")
        switch s.mode ?? "idle" {
        case "thinking": return "Pensando" + chat
        case "tool": return "Trabajando" + chat
        case "typing", "writing": return "Escribiendo" + chat
        case "done": return "Terminado" + chat
        case "error": return "Algo ha fallado" + chat
        default: return "En reposo"
        }
    }

    /// ¿Estoy haciendo algo ahora?
    static func activa(_ e: EstadoLilac?) -> Bool {
        guard let m = e?.estado?.mode else { return false }
        return ["thinking", "tool", "typing", "writing"].contains(m)
    }

    static func url(_ base: String, _ ruta: String = "/m/estado", consulta: String? = nil) -> URL? {
        let t = base.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, var c = URLComponents(string: t.hasPrefix("http") ? t : "https://" + t) else { return nil }
        c.path = ruta
        c.query = consulta
        return c.url
    }

    /// Lo que hay en esa ruta de Lilac, con su código (200; 202 si el paquete se está haciendo).
    static func datos(_ base: String, _ ruta: String, consulta: String? = nil, espera: TimeInterval = 8) async throws -> (Data, Int) {
        guard let u = url(base, ruta, consulta: consulta) else { throw URLError(.badURL) }
        let r = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: espera)
        let (d, resp) = try await URLSession.shared.data(for: r)
        return (d, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// oye: me estás viendo con mi voz puesta (así el PC calla si no lo usas, y no hablo dos veces).
    static func pedir(_ base: String, oye: Bool = false) async throws -> EstadoLilac {
        // (reloj=1: solo lo del reloj; el estado entero pasa de 20 KB y va por Bluetooth cada segundo.)
        // (29/12/2026: de=reloj, para que Lilac sepa que soy el reloj: con mi voz activa cuento como oyente aunque la
        // pantalla esté apagada.)
        #if os(watchOS)
        let de = "&de=reloj"
        #else
        let de = ""
        #endif
        let (d, codigo) = try await datos(base, "/m/estado", consulta: "reloj=1" + (oye ? "&oye=1" : "") + de, espera: 6)
        guard codigo == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(EstadoLilac.self, from: d)
    }

    static func rutaPaquete(_ avatar: String, _ archivo: String) -> String { "/m/reloj/\(avatar)/\(archivo)" }

    static func hilos(_ base: String) async -> [Hilo]? {
        guard let r = try? await datos(base, "/m/reloj/hilos", espera: 6), r.1 == 200 else { return nil }
        return (try? JSONDecoder().decode(ListaHilos.self, from: r.0))?.hilos
    }

    static func hilo(_ base: String, _ id: String) async -> [FraseHilo]? {
        guard let r = try? await datos(base, "/m/reloj/hilo", consulta: "id=\(id)", espera: 6), r.1 == 200 else { return nil }
        return (try? JSONDecoder().decode(FrasesHilo.self, from: r.0))?.frases
    }

    static func rutaVoz(_ id: Int) -> String { "/m/voz/\(id).wav" }

    /// Lo que has dictado, a Lilac (que lo lleva a tu chat como si lo hubieras dicho allí).
    /// chat: la sesión de una de mis preguntas (la respuesta va a ese chat o a ninguno).
    /// id: el mismo para los dos caminos (directo y por el iPhone): Lilac no lo lleva dos veces al chat.
    static func dictar(_ base: String, _ texto: String, chat: String? = nil, id: String? = nil, espera: TimeInterval = 12) async -> Dictado? {
        var j: [String: Any] = ["texto": texto]
        if let chat, !chat.isEmpty { j["chat"] = chat }
        if let id { j["id"] = id }
        guard let u = url(base, "/m/reloj/texto"), let cuerpo = try? JSONSerialization.data(withJSONObject: j) else { return nil }
        var r = URLRequest(url: u, timeoutInterval: espera)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("1", forHTTPHeaderField: "x-lilac-reloj")
        r.httpBody = cuerpo
        guard let res = try? await URLSession.shared.data(for: r), (res.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(Dictado.self, from: res.0)
    }

    /// (29/12/2026) Un hilo con mi pregunta, ya visto: deja de estar pendiente (en el reloj, el iPhone y la isla).
    @discardableResult
    static func visto(_ base: String, chat: String) async -> Bool {
        guard let u = url(base, "/m/reloj/visto"), let cuerpo = try? JSONSerialization.data(withJSONObject: ["chat": chat]) else { return false }
        var r = URLRequest(url: u, timeoutInterval: 8)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("1", forHTTPHeaderField: "x-lilac-reloj")
        r.httpBody = cuerpo
        guard let res = try? await URLSession.shared.data(for: r) else { return false }
        return (res.1 as? HTTPURLResponse)?.statusCode == 200
    }

    static func avatares(_ base: String) async -> [AvatarLilac]? {
        guard let r = try? await datos(base, "/m/reloj/avatares", espera: 6), r.1 == 200 else { return nil }
        return (try? JSONDecoder().decode(ListaAvatares.self, from: r.0))?.avatares
    }

    /// Cambiar de avatar (en el PC, y con él el reloj y el iPhone).
    @discardableResult
    static func ponerAvatar(_ base: String, _ id: String) async -> Bool {
        guard let u = url(base, "/m/reloj/avatar"), let cuerpo = try? JSONSerialization.data(withJSONObject: ["id": id]) else { return false }
        var r = URLRequest(url: u, timeoutInterval: 8)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("1", forHTTPHeaderField: "x-lilac-reloj")
        r.httpBody = cuerpo
        guard let res = try? await URLSession.shared.data(for: r) else { return false }
        return (res.1 as? HTTPURLResponse)?.statusCode == 200
    }

    static func miniatura(_ base: String, _ id: String) -> URL? { url(base, "/avatares/miniaturas/\(id).png") }

    /// El saludo de la mañana: Lilac lo dice (una vez al día) y su voz llega como las demás.
    static func saludo(_ base: String) async -> Bool {
        guard let u = url(base, "/m/reloj/saludo") else { return false }
        var r = URLRequest(url: u, timeoutInterval: 10)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("1", forHTTPHeaderField: "x-lilac-reloj")
        r.httpBody = Data("{}".utf8)
        guard let res = try? await URLSession.shared.data(for: r) else { return false }
        return (res.1 as? HTTPURLResponse)?.statusCode == 200
    }

    /// Lo que el reloj mide de sí mismo (fluidez, batería…), para que lo vea en el PC.
    /// ¿Llegó? (Con la marca del reloj: Lilac no acepta informes sin ella.)
    @discardableResult
    static func informar(_ base: String, _ datos: Data) async -> Bool {
        guard let u = url(base, "/m/reloj/informe") else { return false }
        var r = URLRequest(url: u, timeoutInterval: 8)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("1", forHTTPHeaderField: "x-lilac-reloj")
        r.httpBody = datos
        guard let (_, resp) = try? await URLSession.shared.data(for: r) else { return false }
        return (resp as? HTTPURLResponse)?.statusCode == 200
    }
}
