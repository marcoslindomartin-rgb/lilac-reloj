// El paquete de un avatar para el reloj, tal como lo hace Lilac en el PC (lilac-3d\reloj.js): indice.json,
// quieta.jpg (la foto mientras llega el 3D), cara_0..2.png (la complicación), figura.l3d (mi malla, para el
// gemelo 3D) y un .lrh por movimiento (dónde está cada hueso en cada fotograma).
// (El modo de fotos, con un .lrj por movimiento y la vuelta, está guardado en la rama «con-fotos».)
// (30/12/2026) Y, si el PC las hace, las figuritas de la isla dinámica del iPhone (isla): JPEG de 64×64 por postura.
// El reloj no las usa ni las baja (no van en archivosEnOrden).
import Foundation

struct IndicePaquete: Codable, Equatable {
    struct Clip: Codable, Equatable {
        let id: String
        let n: Int
        let dur: Double
        let bucle: Bool
        let entra: Bool
        let sale: Bool
        let idaVuelta: Bool
        /// Sus fotos (solo si Lilac las grabó; el reloj ya no las usa).
        let archivo: String?
        let bytes: Int
        let hash: String?
        /// Sus huesos, para el gemelo 3D.
        let huesos: String?
        let huesosBytes: Int?
    }
    struct Figura: Codable, Equatable {
        let archivo: String
        let bytes: Int
        let huesos: Int
        let tris: Int
        let verts: Int
    }
    struct Archivo: Equatable {
        let nombre: String
        /// 0: sin tamaño conocido (las fotos sueltas).
        let bytes: Int
    }
    let version: Int
    let fps: Int
    let cuerpo: Bool
    let quieta: String?
    let caras: [String]
    let clips: [Clip]
    let bytes: Int?
    let clave: String?
    let figura: Figura?
    /// (30/12/2026, Marcos: «que en la Dynamic Island te muevas o la uses más».) Las figuritas de la isla del iPhone,
    /// por postura (reposo, anda, habla, piensa, celebra, duda, duerme): los nombres de sus JPEG de 64×64, en orden.
    /// Opcional y tolerante: si falta, o viene algo raro, no estorba al resto del índice (ver init(from:)).
    let isla: [String: [String]]?

    /// El reposo: el bucle de siempre (los bustos tienen el suyo, de ida y vuelta).
    var reposo: String { clips.contains { $0.id == "idle" } ? "idle" : (clips.first { $0.bucle }?.id ?? "") }

    func clip(_ id: String) -> Clip? { clips.first { $0.id == id } }

    /// Los archivos en el orden en que conviene tenerlos: lo que se ve antes que nada (la foto quieta, la malla y
    /// el reposo), luego lo que el PC hace más a menudo, y el resto de menor a mayor.
    var archivosEnOrden: [Archivo] {
        var l: [Archivo] = []
        if let q = quieta { l.append(Archivo(nombre: q, bytes: 0)) }
        l += caras.map { Archivo(nombre: $0, bytes: 0) }
        if let f = figura { l.append(Archivo(nombre: f.archivo, bytes: f.bytes)) }
        let primero = ["idle", "reposo", "standing-greeting", "cheering", "clapping", "kneeling-down", "walking", "ninja-idle", "situp-to-idle", "fall-flat", "running"]
        let orden = clips.sorted { a, b in
            let ia = primero.firstIndex(of: a.id) ?? 99, ib = primero.firstIndex(of: b.id) ?? 99
            return ia != ib ? ia < ib : (a.huesosBytes ?? 0) < (b.huesosBytes ?? 0)
        }
        l += orden.compactMap { c in c.huesos.map { Archivo(nombre: $0, bytes: c.huesosBytes ?? 0) } }
        return l
    }
}

// (30/12/2026) El índice se lee a mano solo por «isla»: lo demás, igual que antes; «isla», sin fallar nunca. Si no es un
// objeto, no hay figuritas; de cada postura se quedan los nombres que sean texto (lo demás se salta) y las posturas
// vacías se quitan. (En una extensión, para que siga habiendo el inicializador de siempre.)
extension IndicePaquete {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        fps = try c.decode(Int.self, forKey: .fps)
        cuerpo = try c.decode(Bool.self, forKey: .cuerpo)
        quieta = try c.decodeIfPresent(String.self, forKey: .quieta)
        caras = try c.decode([String].self, forKey: .caras)
        clips = try c.decode([Clip].self, forKey: .clips)
        bytes = try c.decodeIfPresent(Int.self, forKey: .bytes)
        clave = try c.decodeIfPresent(String.self, forKey: .clave)
        figura = try c.decodeIfPresent(Figura.self, forKey: .figura)
        let crudo = (try? c.decodeIfPresent([String: NombresTolerantes].self, forKey: .isla)) ?? nil
        let limpio = (crudo ?? [:]).mapValues { $0.nombres }.filter { !$0.value.isEmpty }
        isla = limpio.isEmpty ? nil : limpio
    }
}

/// Una lista de nombres que no falla: lo que no sea texto se salta; si no es una lista, queda vacía.
private struct NombresTolerantes: Decodable {
    let nombres: [String]

    init(from decoder: Decoder) throws {
        var l: [String] = []
        if var a = try? decoder.unkeyedContainer() {
            while !a.isAtEnd {
                if let s = try? a.decode(String.self) {
                    l.append(s)
                } else if (try? a.decode(Descarte.self)) == nil {
                    break
                }
            }
        }
        nombres = l
    }

    /// (Lo que no es texto: se lee y se tira, para pasar al siguiente.)
    private struct Descarte: Decodable { init(from decoder: Decoder) throws {} }
}
