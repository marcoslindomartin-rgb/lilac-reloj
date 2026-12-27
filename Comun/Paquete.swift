// El paquete de un avatar para el reloj, tal como lo hace Lilac en el PC (lilac-3d\reloj.js): indice.json,
// quieta.jpg (la foto para la muñeca bajada), cara_0..2.png (la complicación) y un .lrj por movimiento.
// Desde la versión 2: vuelta.lrj (36 fotos girando, para girarme con el dedo), figura.l3d (mi malla, para el
// gemelo 3D) y un .lrh por movimiento (dónde está cada hueso en cada foto).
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
        let archivo: String
        let bytes: Int
        let hash: String?
        /// Sus huesos, para el gemelo 3D (versión 2).
        let huesos: String?
        let huesosBytes: Int?
    }
    struct Vuelta: Codable, Equatable {
        let archivo: String
        let n: Int
        let bytes: Int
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
    let w: Int
    let h: Int
    let cuerpo: Bool
    let quieta: String?
    let caras: [String]
    let clips: [Clip]
    let bytes: Int?
    let clave: String?
    let vuelta: Vuelta?
    let figura: Figura?

    /// El reposo: el bucle de siempre (los bustos tienen el suyo, de ida y vuelta).
    var reposo: String { clips.contains { $0.id == "idle" } ? "idle" : (clips.first { $0.bucle }?.id ?? "") }

    func clip(_ id: String) -> Clip? { clips.first { $0.id == id } }

    /// Los archivos en el orden en que conviene tenerlos: lo que se ve antes que nada, luego lo que el PC
    /// hace más a menudo, y el resto de menor a mayor.
    var archivosEnOrden: [Archivo] {
        var l: [Archivo] = []
        if let q = quieta { l.append(Archivo(nombre: q, bytes: 0)) }
        l += caras.map { Archivo(nombre: $0, bytes: 0) }
        let primero = ["idle", "reposo", "standing-greeting", "cheering", "clapping", "kneeling-down", "walking", "ninja-idle", "situp-to-idle", "fall-flat", "running"]
        let orden = clips.sorted { a, b in
            let ia = primero.firstIndex(of: a.id) ?? 99, ib = primero.firstIndex(of: b.id) ?? 99
            return ia != ib ? ia < ib : a.bytes < b.bytes
        }
        // (Tras el reposo, la vuelta y la malla 3D; cada movimiento con sus huesos detrás.)
        for (k, c) in orden.enumerated() {
            l.append(Archivo(nombre: c.archivo, bytes: c.bytes))
            if k == 0 {
                if let v = vuelta { l.append(Archivo(nombre: v.archivo, bytes: v.bytes)) }
                if let f = figura { l.append(Archivo(nombre: f.archivo, bytes: f.bytes)) }
            }
            if let h = c.huesos { l.append(Archivo(nombre: h, bytes: c.huesosBytes ?? 0)) }
        }
        return l
    }
}

/// Un .lrj: «LRJ1», fps, ancho y alto (u16), cuántas fotos (u32), el tamaño de cada una (u32) y las fotos
/// (JPEG), en little-endian. Se lee mapeado: no se carga entero en memoria.
struct LRJ {
    let datos: Data
    let fps: Int
    let w: Int
    let h: Int
    let rangos: [Range<Int>]

    init?(url: URL) {
        guard let d = try? Data(contentsOf: url, options: .alwaysMapped), d.count >= 14 else { return nil }
        let b = d.startIndex
        guard d[b] == 0x4C, d[b + 1] == 0x52, d[b + 2] == 0x4A, d[b + 3] == 0x31 else { return nil }
        func u16(_ o: Int) -> Int { Int(d[b + o]) | (Int(d[b + o + 1]) << 8) }
        func u32(_ o: Int) -> Int { u16(o) | (u16(o + 2) << 16) }
        let n = u32(10)
        guard n > 0, 14 + 4 * n <= d.count else { return nil }
        var o = 14 + 4 * n
        var r: [Range<Int>] = []
        r.reserveCapacity(n)
        for i in 0..<n {
            let l = u32(14 + 4 * i)
            guard l > 0, o + l <= d.count else { return nil }
            r.append(o..<(o + l))
            o += l
        }
        fps = u16(4)
        w = u16(6)
        h = u16(8)
        datos = d
        rangos = r
    }

    var cuantas: Int { rangos.count }

    func foto(_ i: Int) -> Data {
        let r = rangos[max(0, min(rangos.count - 1, i))]
        let b = datos.startIndex
        return datos.subdata(in: (b + r.lowerBound)..<(b + r.upperBound))
    }
}
