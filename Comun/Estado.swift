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
    struct Reloj: Codable, Equatable {
        let mov: Mov?
        let dice: Dice?
        let paquete: Paquete?
    }
    let estado: Sesion?
    let avatar: String?
    let reloj: Reloj?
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

    static func url(_ base: String, _ ruta: String = "/m/estado") -> URL? {
        let t = base.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, var c = URLComponents(string: t.hasPrefix("http") ? t : "https://" + t) else { return nil }
        c.path = ruta
        c.query = nil
        return c.url
    }

    /// Lo que hay en esa ruta de Lilac, con su código (200; 202 si el paquete se está haciendo).
    static func datos(_ base: String, _ ruta: String, espera: TimeInterval = 8) async throws -> (Data, Int) {
        guard let u = url(base, ruta) else { throw URLError(.badURL) }
        let r = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: espera)
        let (d, resp) = try await URLSession.shared.data(for: r)
        return (d, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }

    static func pedir(_ base: String) async throws -> EstadoLilac {
        let (d, codigo) = try await datos(base, "/m/estado", espera: 6)
        guard codigo == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(EstadoLilac.self, from: d)
    }

    static func rutaPaquete(_ avatar: String, _ archivo: String) -> String { "/m/reloj/\(avatar)/\(archivo)" }

    /// Lo que el reloj mide de sí mismo (fluidez, batería…), para que lo vea en el PC.
    static func informar(_ base: String, _ datos: Data) async {
        guard let u = url(base, "/m/reloj/informe") else { return }
        var r = URLRequest(url: u, timeoutInterval: 8)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = datos
        _ = try? await URLSession.shared.data(for: r)
    }
}
