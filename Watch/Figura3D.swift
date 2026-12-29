// Mi gemelo 3D en el reloj (27/12/2026: «lo ideal es que pueda moverte en la pantalla con el dedo»).
// Lilac, en el PC, me deja aligerada en figura.l3d (mi malla, con su piel y sus texturas pequeñas) y, por cada
// movimiento, dónde está cada hueso en cada foto (.lrh), tal como me mueve allí: aquí cada hueso es un nodo
// suelto de la figura y se coloca con eso (entre foto y foto, a medio camino), y SceneKit mueve la malla.
// Me giras con el dedo, del todo y en cualquier dirección, como una bola («rotación total»), y me
// acercas con la corona: lo que gira es la cámara, con sus luces (así la luz no cambia al girarme, como si
// me giraras a mí). Al soltarme, me quedo como me dejas; al rato sin tocarme, vuelvo despacio a mirarte.
//
//   figura.l3d: «L3D1», el tamaño del JSON (u32), el JSON (verts, tris, huesos, idx 16|32, bb, partes:
//     {pos, nor, uv, ji, jw, idx, color, relieve} = [desde, bytes] tras el JSON) y los datos.
//   <movimiento>.lrh: «LRH1», fps y huesos (u16), cuántas fotos (u32) y, por foto y hueso, 8 float32
//     (posición, giro x y z w, escala), en el espacio de la figura.
import Foundation
import ImageIO
import SceneKit
import simd
import UIKit

/// Los huesos de un movimiento, leídos sin cargarlos enteros.
struct LRH {
    let datos: Data
    let fps: Int
    let huesos: Int
    let n: Int

    init?(url: URL) {
        guard let d = try? Data(contentsOf: url, options: .alwaysMapped), d.count >= 12 else { return nil }
        guard d.prefix(4) == Data("LRH1".utf8) else { return nil }
        let b0 = d.startIndex
        func u16(_ o: Int) -> Int { Int(d[b0 + o]) | (Int(d[b0 + o + 1]) << 8) }
        let f = u16(4), h = u16(6), c = u16(8) | (u16(10) << 16)
        guard h > 0, c > 0, d.count >= 12 + c * h * 32 else { return nil }
        fps = f
        huesos = h
        n = c
        datos = d
    }

    /// Posición, giro y escala del hueso b en la foto f.
    func hueso(_ f: Int, _ b: Int) -> (p: simd_float3, q: simd_quatf, s: Float) {
        let o = 12 + (max(0, min(n - 1, f)) * huesos + b) * 32
        return datos.withUnsafeBytes { (r: UnsafeRawBufferPointer) -> (p: simd_float3, q: simd_quatf, s: Float) in
            func x(_ k: Int) -> Float { r.loadUnaligned(fromByteOffset: o + 4 * k, as: Float.self) }
            return (p: simd_float3(x(0), x(1), x(2)), q: simd_quatf(ix: x(3), iy: x(4), iz: x(5), r: x(6)), s: x(7))
        }
    }
}

struct InfoL3D: Decodable {
    let v: Int
    let verts: Int
    let tris: Int
    let huesos: Int
    let idx: Int
    let bb: [Float]
    let partes: [String: [Int]?]
    let uvArriba: Bool?
    /// Mis gestos (versión 8): nombre → cuántos puntos mueve (partes g_<nombre>_i y g_<nombre>_d).
    let gestos: [String: Int]?
    /// Los nombres de mis huesos (para encontrar la cabeza).
    let nombres: [String]?
    /// Mi boca (versión 9): centro, ejes (derecha, arriba, delante) y medio ancho, en el espacio de la malla.
    let boca: BocaL3D?
}

struct BocaL3D: Decodable {
    let c: [Float]
    let u: [Float]
    let v: [Float]
    let f: [Float]
    let w: Float
}

final class Figura3D: NSObject, SCNSceneRendererDelegate, Repertorio {
    let avatar: String
    let indice: IndicePaquete
    let escena = SCNScene()
    let camara = SCNNode()
    let tris: Int
    private let orbita = SCNNode()
    private let figura = SCNNode()
    private var huesos: [SCNNode] = []
    private var pistas: [String: LRH] = [:]
    private let candado = NSLock()
    private var centro = simd_float3(0, 0, 0)
    private var alto: Float = 1.8
    private var distancia: Float = 5
    /// Cuánto de mí se ve alrededor (veces mi altura, a medias): un busto, con más aire.
    private var aire: Float = 0.62

    // Lo que pone la vista (desde el hilo principal; se lee en el de SceneKit).
    /// Cómo está girada la cámara alrededor de mí (sin topes: cualquier giro).
    private var giro = simd_quatf(angle: 0, axis: simd_float3(0, 1, 0))
    private var zoom: Float = 1
    private var tocando = false
    private var soltado = Date.distantPast
    // (28/12/2026) Lo que pone la vista cada segundo y lee el hilo de dibujo: con candado (sin él, un weak que se
    // suelta a la vez que se lee podía cerrar la app).
    private weak var _animador: Animador?
    private var _sigoAlPC = false
    private var _pensando = false
    private var _tamVista: CGSize = .zero
    private var _pequena = false
    /// Con los hilos abiertos me hago pequeña y subo a la parte de arriba (sin dejar de moverme): la cámara se aleja
    /// y baja, poco a poco.
    var pequena: Bool {
        get { candado.lock(); defer { candado.unlock() }; return _pequena }
        set { candado.lock(); _pequena = newValue; candado.unlock() }
    }
    private var encoge: Float = 0
    var animador: Animador? {
        get { candado.lock(); defer { candado.unlock() }; return _animador }
        set { candado.lock(); _animador = newValue; candado.unlock() }
    }
    var sigoAlPC: Bool {
        get { candado.lock(); defer { candado.unlock() }; return _sigoAlPC }
        set { candado.lock(); _sigoAlPC = newValue; candado.unlock() }
    }
    /// El tamaño de la vista (puntos), para saber dónde queda mi cara en ella.
    var tamVista: CGSize {
        get { candado.lock(); defer { candado.unlock() }; return _tamVista }
        set { candado.lock(); _tamVista = newValue; candado.unlock() }
    }
    // El parpadeo: su textura con los ojos cerrados (la pinta Lilac con sus párpados), un instante cada pocos segundos.
    private var geometria: SCNGeometry?
    private var materialAbierto: SCNMaterial?
    private var materialCerrado: SCNMaterial?
    private var proximoParpadeo = Date().addingTimeInterval(2.5)
    private var parpadeoHasta: Date?
    // Mis gestos (28/12/2026): formas de mi malla que pinta Lilac (boca abierta, sonrisa, sorpresa, triste, enfado,
    // duda). La boca sigue el volumen de mi voz; la cara, el tono de lo que digo; al tocarme o volver, sonrío.
    private var morfador: SCNMorpher?
    private var morfos: [String: Int] = [:]
    private var pesos: [String: Float] = [:]
    private var gestoPedido: (nombre: String, hasta: Date)?
    private var tonoUltimo: String?
    private var tonoHasta = Date.distantPast
    /// El gesto que viene después del pedido (al tocarme la cara: sorpresa y luego sonrisa).
    private var gestoTras: (nombre: String, durante: Double)?
    /// Si estoy pensando en el PC (una duda leve en la cara mientras no hablo). Lo pone la vista.
    var pensando: Bool {
        get { candado.lock(); defer { candado.unlock() }; return _pensando }
        set { candado.lock(); _pensando = newValue; candado.unlock() }
    }
    // Mirarte (28/12/2026): sigo la inclinación de tu muñeca y miro adonde tocas. La cabeza: el nodo del busto o
    // el hueso de la cabeza; su punto de giro, la boca (o el centro de la cara).
    private var nodoCara: SCNNode?
    private var pivoteCara = simd_float3(0, 0, 0)
    private var miradaAhora = simd_float2(0, 0)
    private var miradaDedo: (objetivo: simd_float2, hasta: Date)?
    private var caraEnPantalla: CGPoint?
    private var baseCara: simd_float4x4?
    /// Cuándo asentí (al tocarme la cara): un sí con la cabeza de 0,7 s.
    private var asentirDesde: Date?
    private var vocalesDe = ""
    private var vocales: [Character] = []

    init?(avatar: String, indice: IndicePaquete) {
        guard let f = indice.figura else { return nil }
        let url = Almacen.shared.url(avatar, f.archivo)
        guard Almacen.shared.tiene(avatar, f.archivo, bytes: f.bytes),
              let d = try? Data(contentsOf: url, options: .alwaysMapped), d.count > 8,
              d.prefix(4) == Data("L3D1".utf8) else { return nil }
        let jl = Int(d[d.startIndex + 4]) | Int(d[d.startIndex + 5]) << 8 | Int(d[d.startIndex + 6]) << 16 | Int(d[d.startIndex + 7]) << 24
        guard d.count >= 8 + jl, let info = try? JSONDecoder().decode(InfoL3D.self, from: d.subdata(in: (d.startIndex + 8)..<(d.startIndex + 8 + jl))) else { return nil }
        let base = d.startIndex + 8 + jl
        func trozo(_ k: String) -> Data? {
            guard let p = info.partes[k] ?? nil, p.count == 2, p[0] >= 0, p[1] >= 0, base + p[0] + p[1] <= d.endIndex else { return nil }
            return d.subdata(in: (base + p[0])..<(base + p[0] + p[1]))
        }
        guard let pos = trozo("pos"), let idx = trozo("idx") else { return nil }
        // (Que el archivo cuadre antes de dárselo a SceneKit: uno de otra versión o roto la cerraba al leer fuera.)
        let nV = info.verts, ancho = info.idx == 16 ? 2 : 4
        guard info.v <= 1, nV > 0, info.tris > 0, pos.count >= nV * 12, idx.count >= info.tris * 3 * ancho else { return nil }
        let normalesLeidas = trozo("nor").flatMap { $0.count >= nV * 12 ? $0 : nil }
        if let uv = trozo("uv"), uv.count < nV * 8 { return nil }
        if info.huesos > 0, let ji = trozo("ji"), let jw = trozo("jw"), ji.count < nV * 8 || jw.count < nV * 16 { return nil }
        self.avatar = avatar
        self.indice = indice
        self.tris = info.tris
        super.init()

        // La malla.
        let V = info.verts
        var fuentes = [SCNGeometrySource(data: pos, semantic: .vertex, vectorCount: V, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)]
        if let n = normalesLeidas {
            fuentes.append(SCNGeometrySource(data: n, semantic: .normal, vectorCount: V, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12))
        }
        if var uv = trozo("uv") {
            // (Por si SceneKit leyera la v al revés que glTF: ajuste de prueba, «voltearUV» en los ajustes.)
            if UserDefaults.standard.bool(forKey: "voltearUV") { uv = Figura3D.voltear(uv) }
            fuentes.append(SCNGeometrySource(data: uv, semantic: .texcoord, vectorCount: V, usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: 8))
        }
        let elemento = SCNGeometryElement(data: idx, primitiveType: .triangles, primitiveCount: info.tris, bytesPerIndex: info.idx == 16 ? 2 : 4)
        let geo = SCNGeometry(sources: fuentes, elements: [elemento])
        // (La luz de Lilac en el PC, «Luz real»: difusa con un brillo suave, no metálica. La textura ya trae los
        // colores de la ficha.)
        let m = SCNMaterial()
        m.lightingModel = .blinn
        if let c = trozo("color").flatMap(Figura3D.imagen) { m.diffuse.contents = c } else { m.diffuse.contents = UIColor(red: 0.7, green: 0.6, blue: 0.95, alpha: 1) }
        if let r = trozo("relieve").flatMap(Figura3D.imagen) { m.normal.contents = r }
        m.diffuse.mipFilter = .linear
        m.specular.contents = UIColor(white: 0.25, alpha: 1)
        m.shininess = 40
        m.isDoubleSided = true
        geo.materials = [m]
        geometria = geo
        materialAbierto = m
        if let c = trozo("cerrados").flatMap(Figura3D.imagen), let mc = m.copy() as? SCNMaterial {
            mc.diffuse.contents = c
            materialCerrado = mc
        }
        let malla = SCNNode(geometry: geo)
        figura.addChildNode(malla)
        // Mis gestos: cada uno, una forma completa (mis puntos en reposo más su movimiento) con mis normales, al modo
        // normal de SCNMorpher: el aditivo con solo desplazamientos no se veía en el simulador (28/12/2026).
        if let gs = info.gestos, !gs.isEmpty {
            var objetivos: [SCNGeometry] = []
            var reposo = [Float](repeating: 0, count: V * 3)
            _ = reposo.withUnsafeMutableBytes { pos.copyBytes(to: $0, count: min(pos.count, V * 12)) }
            let normales = normalesLeidas
            for (nombre, n) in gs.sorted(by: { $0.key < $1.key }) {
                guard let ii = trozo("g_\(nombre)_i"), let dd = trozo("g_\(nombre)_d"), dd.count >= n * 12 else { continue }
                var delta = reposo
                let ancho = info.idx == 16 ? 2 : 4
                guard ii.count >= n * ancho else { continue }
                ii.withUnsafeBytes { ib in
                    dd.withUnsafeBytes { db in
                        for k in 0..<n {
                            let i = ancho == 2 ? Int(ib.loadUnaligned(fromByteOffset: k * 2, as: UInt16.self)) : Int(ib.loadUnaligned(fromByteOffset: k * 4, as: UInt32.self))
                            guard i < V else { continue }
                            for c in 0..<3 { delta[i * 3 + c] += db.loadUnaligned(fromByteOffset: (k * 3 + c) * 4, as: Float.self) }
                        }
                    }
                }
                let datos = delta.withUnsafeBufferPointer { Data(buffer: $0) }
                let fuente = SCNGeometrySource(data: datos, semantic: .vertex, vectorCount: V, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
                var fuentesForma = [fuente]
                if let nn = normales { fuentesForma.append(SCNGeometrySource(data: nn, semantic: .normal, vectorCount: V, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)) }
                morfos[nombre] = objetivos.count
                objetivos.append(SCNGeometry(sources: fuentesForma, elements: [elemento]))
            }
            if !objetivos.isEmpty {
                let mo = SCNMorpher()
                mo.targets = objetivos
                mo.calculationMode = .normalized
                mo.weights = objetivos.map { _ in NSNumber(value: 0) }
                morfador = mo
            }
        }

        // Su piel: un nodo suelto por hueso, colgado de la figura (su colocación ya trae la inversa de reposo).
        let B = info.huesos
        if B == 1 { aire = 0.8 }
        if B > 0, let ji = trozo("ji"), let jw = trozo("jw") {
            huesos = (0..<B).map { _ in SCNNode() }
            huesos.forEach { figura.addChildNode($0) }
            let indices = SCNGeometrySource(data: ji, semantic: .boneIndices, vectorCount: V, usesFloatComponents: false, componentsPerVector: 4, bytesPerComponent: 2, dataOffset: 0, dataStride: 8)
            let pesos = SCNGeometrySource(data: jw, semantic: .boneWeights, vectorCount: V, usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
            let ident = [NSValue](repeating: NSValue(scnMatrix4: SCNMatrix4Identity), count: B)
            // (28/12/2026) Un busto (un solo hueso, toda la malla con él): sin piel, la malla colgada de su hueso. La piel
            // hecha en código tapaba las formas de los gestos (en el simulador no se veían). «sinPiel»: lo mismo, para probar.
            if B == 1 || UserDefaults.standard.bool(forKey: "sinPiel") {
                if B == 1 { malla.removeFromParentNode(); huesos[0].addChildNode(malla) }
            } else {
                let piel = SCNSkinner(baseGeometry: geo, bones: huesos, boneInverseBindTransforms: ident, boneWeights: pesos, boneIndices: indices)
                malla.skinner = piel
                piel.skeleton = figura
            }
            encuadrar(pos: pos, ji: ji, jw: jw, V: V)
        } else if info.bb.count == 6 {
            centro = simd_float3((info.bb[0] + info.bb[3]) / 2, (info.bb[1] + info.bb[4]) / 2, (info.bb[2] + info.bb[5]) / 2)
            alto = max(0.1, info.bb[4] - info.bb[1])
        }
        // La cara: en un busto, su único hueso; en un cuerpo, el hueso de la cabeza. Su punto, la boca si la sé.
        if huesos.count == 1 { nodoCara = huesos[0] }
        else if let ns = info.nombres, let k = ns.firstIndex(where: { let n = $0.lowercased(); return n.hasSuffix("head") || n.hasSuffix("cabeza") }), k < huesos.count { nodoCara = huesos[k] }
        if let b = info.boca, b.c.count == 3 {
            pivoteCara = simd_float3(b.c[0], b.c[1], b.c[2])
            // El interior de mi boca: un óvalo oscuro tras los labios (al abrirla no se ve el hueco ni el otro lado).
            if b.u.count == 3, b.v.count == 3, b.f.count == 3, b.w > 0, let padre = nodoCara ?? (huesos.isEmpty ? figura : nil) {
                let u = simd_normalize(simd_float3(b.u[0], b.u[1], b.u[2])), v = simd_normalize(simd_float3(b.v[0], b.v[1], b.v[2])), f = simd_normalize(simd_float3(b.f[0], b.f[1], b.f[2]))
                let esfera = SCNSphere(radius: 1)
                esfera.segmentCount = 16
                let m = SCNMaterial()
                m.lightingModel = .constant
                m.diffuse.contents = UIColor(red: 0.06, green: 0.015, blue: 0.02, alpha: 1)
                esfera.materials = [m]
                let interior = SCNNode(geometry: esfera)
                let c = pivoteCara - f * (0.5 * b.w)
                interior.simdTransform = simd_float4x4(columns: (simd_float4(u * (0.7 * b.w), 0), simd_float4(v * (0.3 * b.w), 0), simd_float4(f * (0.3 * b.w), 0), simd_float4(c, 1)))
                padre.addChildNode(interior)
            }
        } else if info.bb.count == 6 {
            pivoteCara = simd_float3((info.bb[0] + info.bb[3]) / 2, info.bb[1] + (info.bb[4] - info.bb[1]) * 0.78, (info.bb[2] + info.bb[5]) / 2)
        }
        // (Las formas, después de la piel: con ella, SceneKit las pone antes de deformarla con los huesos.)
        if let mo = morfador {
            malla.morpher = mo
            NSLog("LilacReloj: gestos %@ (%@)", morfos.keys.sorted().joined(separator: ","), malla.skinner == nil ? "sin piel" : "con piel")
        }
        escena.rootNode.addChildNode(figura)
        montarLuzYCamara()
        suelo()
        // (Pruebas en el simulador, sin dedo: «giroPrueba» en grados, unos segundos y vuelve.)
        let gp = Float(UserDefaults.standard.double(forKey: "giroPrueba"))
        if gp != 0 {
            giro = simd_quatf(angle: -gp * .pi / 180, axis: simd_float3(0, 1, 0)) * simd_quatf(angle: -0.45, axis: simd_float3(1, 0, 0))
            soltado = Date()
        }
        // (Y «gestoPrueba»: ese gesto un minuto.)
        if let gp = UserDefaults.standard.string(forKey: "gestoPrueba"), !gp.isEmpty { gestoPedido = (gp, Date().addingTimeInterval(60)) }
    }

    // MARK: Lo que pide la vista

    /// El dedo se ha movido (dx, dy) puntos: giro lo mismo hacia donde va, sobre los ejes de la pantalla.
    /// (La cámara da la vuelta al revés que el dedo: así parece que soy yo la que gira.)
    func arrastrar(dx: Float, dy: Float) {
        let k: Float = 0.014
        candado.lock()
        giro = simd_normalize(giro * simd_quatf(angle: -dx * k, axis: simd_float3(0, 1, 0)) * simd_quatf(angle: -dy * k, axis: simd_float3(1, 0, 0)))
        tocando = true
        candado.unlock()
    }

    func soltar() {
        candado.lock(); tocando = false; soltado = Date(); candado.unlock()
    }

    /// Me has tocado en (x, y), en fracciones de la pantalla. Si es en la cara: me sorprendo, sonrío y te miro
    /// ahí; si no, nada (la vista saluda). Devuelve si fue en la cara.
    /// (28/12/2026, Marcos: «si toco la pantalla no reacciona el avatar».) Siempre te miro adonde tocas; en la cara,
    /// además asiento y, si tengo gestos, me sorprendo y sonrío. Devuelve si fue en la cara con gestos (si no, la
    /// vista saluda con el movimiento de saludo).
    func tocado(_ x: CGFloat, _ y: CGFloat) -> Bool {
        candado.lock(); defer { candado.unlock() }
        miradaDedo = (simd_float2(Float(x - 0.5) * 0.9, Float(y - 0.45) * 0.6), Date().addingTimeInterval(2.5))
        guard let c = caraEnPantalla, hypot(c.x - x, (c.y - y) * 1.2) < 0.22 else { return false }
        asentirDesde = Date()
        guard !morfos.isEmpty else { return false }
        gestoPedido = ("sorpresa", Date().addingTimeInterval(0.8))
        gestoTras = ("sonrisa", 1.8)
        return true
    }

    /// La cara que pongo por lo que pasa en el PC (sonrisa al terminar, duda al preguntar, triste si falla…).
    func caraDelPC(_ nombre: String) { gesto(nombre, durante: 3) }

    /// Mirar a ese punto de la pantalla (fracciones) un rato: la tarjeta de la pregunta, el hilo que lees…
    func mirarA(_ x: CGFloat, _ y: CGFloat, durante s: Double) {
        candado.lock()
        miradaDedo = (simd_float2(Float(x - 0.5) * 0.9, Float(y - 0.45) * 0.6), Date().addingTimeInterval(s))
        candado.unlock()
    }

    /// Un gesto un rato (sonrisa al tocarme o al volver): si lo tengo.
    func gesto(_ nombre: String, durante s: Double) {
        candado.lock(); gestoPedido = (nombre, Date().addingTimeInterval(s)); candado.unlock()
    }

    func ponerZoom(_ z: Float) {
        candado.lock(); zoom = max(0.7, min(3, z)); candado.unlock()
    }

    // MARK: Repertorio

    private var presentes = Set<String>()
    private let candadoTiene = NSLock()

    /// (Se pregunta a cada fotograma: lo que ya está no se vuelve a mirar en el disco.)
    func tiene(_ clip: String) -> Bool {
        candadoTiene.lock(); defer { candadoTiene.unlock() }
        if presentes.contains(clip) { return true }
        guard let c = indice.clip(clip), let h = c.huesos, Almacen.shared.tiene(avatar, h, bytes: c.huesosBytes ?? 0) else { return false }
        presentes.insert(clip)
        return true
    }

    private func pista(_ clip: String) -> LRH? {
        if let p = pistas[clip] { return p }
        guard let c = indice.clip(clip), let h = c.huesos, tiene(clip), let p = LRH(url: Almacen.shared.url(avatar, h)), p.huesos == huesos.count else { return nil }
        pistas[clip] = p
        return p
    }

    // MARK: Cada fotograma (hilo de SceneKit)

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let ahora = Date()
        candado.lock()
        // Suelta un rato (10 s): vuelvo despacio a mirarte.
        if !tocando, ahora.timeIntervalSince(soltado) > 10, 1 - abs(giro.real) > 1e-6 {
            giro = simd_slerp(giro, simd_quatf(angle: 0, axis: simd_float3(0, 1, 0)), 0.05)
        }
        let g = giro, z = zoom, peq = _pequena
        let an = _animador, pc = _sigoAlPC
        if let p = gestoPedido, ahora > p.hasta, let s = gestoTras { gestoPedido = (s.nombre, ahora.addingTimeInterval(s.durante)); gestoTras = nil }
        let pedido = gestoPedido
        let dedoMira = miradaDedo.flatMap { ahora < $0.hasta ? $0.objetivo : nil }
        candado.unlock()
        orbita.simdOrientation = g
        // (La cámara, un poco por debajo de mi centro y mirando al frente: en toda la pantalla, con la hora encima,
        // y al girarme sigo en el mismo sitio.)
        encoge += ((peq ? 1 : 0) - encoge) * 0.12
        let dz = distancia / z * (1 + 1.3 * encoge)
        // (Subir: la mitad de lo que se ve a esa distancia, en lo alto: tan(12°) = alto·aire / distancia.)
        let sube = encoge * 0.6 * dz * (alto * aire / max(distancia, 0.001))
        camara.simdPosition = simd_float3(0, -0.03 * alto / z - sube, dz)
        parpadear(ahora)
        gesticular(ahora, pedido: pedido)
        if huesos.isEmpty {
            // Un busto: respira y mira un poco a los lados.
            let t = Float(time)
            figura.simdOrientation = simd_quatf(angle: 0.07 * sin(t * 0.45), axis: simd_float3(0, 1, 0))
            figura.simdScale = simd_float3(repeating: 1 + 0.006 * sin(t * 1.3))
        }
        var colocado = false
        if !huesos.isEmpty, let an, let p = an.posicion(ahora, rep: self, sigoAlPC: pc), let lrh = pista(p.clip) {
            colocar(lrh, p.x, bucle: indice.clip(p.clip)?.bucle ?? false)
            colocado = true
        }
        mirar(dedoMira, renderer, colocado: colocado)
        Medidor.shared.cuadro()
    }

    /// Ojos cerrados unos 120 ms cada 2,5–6 s (y a veces dos seguidos), como en el PC.
    private func parpadear(_ ahora: Date) {
        guard let geo = geometria, let abierto = materialAbierto, let cerrado = materialCerrado else { return }
        if let hasta = parpadeoHasta {
            guard ahora >= hasta else { return }
            geo.materials = [abierto]
            parpadeoHasta = nil
            proximoParpadeo = ahora.addingTimeInterval(Double.random(in: 0...1) < 0.15 ? 0.25 : Double.random(in: 2.5...6))
        } else if ahora >= proximoParpadeo {
            geo.materials = [cerrado]
            parpadeoHasta = ahora.addingTimeInterval(0.12)
        }
    }

    /// Mi boca con mi voz y mi cara con su tono (alegre: sonrisa; triste; duda), hasta un poco después de callar;
    /// encima, el gesto pedido. Todo suave: cada peso va hacia el suyo poco a poco (la boca, más deprisa).
    private func gesticular(_ ahora: Date, pedido: (nombre: String, hasta: Date)?) {
        guard let mo = morfador else { return }
        let h = VozReloj.shared.habla()
        if h.sonando {
            let t: String? = ["alegre": "sonrisa", "triste": "triste", "duda": "duda"][h.tono ?? ""]
            tonoUltimo = t
            tonoHasta = ahora.addingTimeInterval(1.5)
        } else if ahora > tonoHasta { tonoUltimo = nil }
        var meta: [String: Float] = [:]
        if let t = tonoUltimo { meta[t] = 0.7 }
        if let p = pedido, ahora < p.hasta { meta[p.nombre] = max(meta[p.nombre] ?? 0, 0.85) }
        if pensando, !h.sonando { meta["duda"] = max(meta["duda"] ?? 0, 0.3) }
        // La boca con mi voz y, si las tengo, las vocales de la frase por donde va (O y U redondas, E e I estiradas).
        let n = min(1, h.nivel * 1.15)
        var abre: Float = 1
        if h.sonando, let t = h.texto, !t.isEmpty, morfos["o"] != nil || morfos["e"] != nil {
            if t != vocalesDe { vocalesDe = t; vocales = Array(t.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { "aeiou".contains($0) }) }
            if !vocales.isEmpty {
                let pr = h.progreso.isFinite ? min(max(h.progreso, 0), 1) : 0
                let v = vocales[min(vocales.count - 1, max(0, Int(pr * Double(vocales.count))))]
                if v == "o" || v == "u" { meta["o"] = n * 0.9; abre = 0.55 } else if v == "e" || v == "i" { meta["e"] = n * 0.8; abre = 0.55 }
            }
        }
        meta["boca"] = n * abre
        for (nombre, i) in morfos {
            let m = meta[nombre] ?? 0, a = pesos[nombre] ?? 0
            let k: Float = nombre == "boca" ? (m > a ? 0.55 : 0.3) : 0.08
            let n = abs(m - a) < 0.002 ? m : a + (m - a) * k
            if n != a || pesos[nombre] == nil {
                mo.setWeight(CGFloat(n), forTargetAt: i); pesos[nombre] = n
                // (Una vez, al pasar de medio: para ver en el registro de la prueba que el gesto se pone.)
                if a < 0.5, n >= 0.5 { NSLog("LilacReloj: gesto %@ a %.2f", nombre, Double(n)) }
            }
        }
    }

    /// Giro la cara hacia ti: con la inclinación de tu muñeca (o hacia donde tocaste), suave, alrededor de mi boca.
    /// En un cuerpo entero, algo menos. Y apunto dónde queda mi cara en la pantalla (para saber si me tocas ahí).
    private func mirar(_ dedo: simd_float2?, _ r: SCNSceneRenderer, colocado: Bool) {
        guard let nodo = nodoCara else { return }
        // (Sin foto nueva este fotograma, desde la última colocación: el giro no se acumula.)
        if colocado || baseCara == nil { baseCara = nodo.simdTransform } else if let b = baseCara { nodo.simdTransform = b }
        let m = Muneca.shared.mirada()
        let objetivo = dedo ?? simd_float2(m.yaw, m.pitch) * (huesos.count == 1 ? 1 : 0.6)
        candado.lock(); let asiento = asentirDesde; candado.unlock()
        var asienta: Float = 0
        if let a = asiento {
            let t = Date().timeIntervalSince(a) / 0.7
            if t < 1 { asienta = Float(sin(t * .pi * 2)) * 0.14 } else { candado.lock(); asentirDesde = nil; candado.unlock() }
        }
        miradaAhora += (objetivo - miradaAhora) * 0.1
        let pivote = nodo.simdTransform * simd_float4(pivoteCara, 1)
        let p = simd_float3(pivote.x, pivote.y, pivote.z)
        if abs(miradaAhora.x) + abs(miradaAhora.y) + abs(asienta) > 0.002 {
            let q = simd_quatf(angle: miradaAhora.x, axis: simd_float3(0, 1, 0)) * simd_quatf(angle: miradaAhora.y + asienta, axis: simd_float3(1, 0, 0))
            nodo.simdTransform = simd_float4x4(translation: p) * simd_float4x4(q) * simd_float4x4(translation: -p) * nodo.simdTransform
        }
        // (En fracciones de la vista, con la proyección de la cámara para su tamaño: así cuadra con dónde tocas, sin
        // mezclar puntos y píxeles.)
        let w = (nodo.parent ?? figura).simdConvertPosition(p, to: nil)
        let tv = tamVista
        if tv.width > 0, tv.height > 0, let cam = camara.camera {
            // (Con los tipos dichos y simd_mul: el Xcode 26.3 del Mac de macOS 15 no deducía bien el producto.)
            let pr: simd_float4x4 = simd_float4x4(cam.projectionTransform(withViewportSize: tv))
            let inv: simd_float4x4 = camara.simdWorldTransform.inverse
            let punto = simd_float4(w.x, w.y, w.z, 1)
            let c4: simd_float4 = simd_mul(pr, simd_mul(inv, punto))
            if c4.w > 0 {
                let c = CGPoint(x: CGFloat((c4.x / c4.w + 1) / 2), y: CGFloat((1 - c4.y / c4.w) / 2))
                candado.lock(); caraEnPantalla = c; candado.unlock()
            }
        }
    }

    /// Cada hueso, entre la foto de antes y la de después.
    private func colocar(_ l: LRH, _ x: Double, bucle: Bool) {
        let f0 = Int(x.rounded(.down))
        let t = Float(x - Double(f0))
        let f1 = bucle ? (f0 + 1) % l.n : min(f0 + 1, l.n - 1)
        for (b, nodo) in huesos.enumerated() {
            let a = l.hueso(f0, b)
            if t < 0.001 {
                nodo.simdPosition = a.p; nodo.simdOrientation = a.q; nodo.simdScale = simd_float3(repeating: a.s)
                continue
            }
            let z = l.hueso(f1, b)
            nodo.simdPosition = simd_mix(a.p, z.p, simd_float3(repeating: t))
            nodo.simdOrientation = simd_slerp(a.q, z.q, t)
            nodo.simdScale = simd_float3(repeating: a.s + (z.s - a.s) * t)
        }
    }

    // MARK: Montaje

    /// Dónde estoy en reposo (la primera foto del reposo, con unos cuantos vértices movidos a mano).
    private func encuadrar(pos: Data, ji: Data, jw: Data, V: Int) {
        guard let l = pista(indice.reposo) ?? indice.clips.lazy.compactMap({ self.pista($0.id) }).first else { return }
        var mn = simd_float3(repeating: .greatestFiniteMagnitude), mx = -mn
        let mats: [simd_float4x4] = (0..<l.huesos).map { b in
            let h = l.hueso(0, b)
            return simd_float4x4(translation: h.p) * simd_float4x4(h.q) * simd_float4x4(diagonal: simd_float4(h.s, h.s, h.s, 1))
        }
        pos.withUnsafeBytes { P in
            ji.withUnsafeBytes { J in
                jw.withUnsafeBytes { W in
                    for i in stride(from: 0, to: V, by: 9) {
                        let v = simd_float4(P.loadUnaligned(fromByteOffset: i * 12, as: Float.self), P.loadUnaligned(fromByteOffset: i * 12 + 4, as: Float.self), P.loadUnaligned(fromByteOffset: i * 12 + 8, as: Float.self), 1)
                        var r = simd_float4(repeating: 0)
                        for k in 0..<4 {
                            let w = W.loadUnaligned(fromByteOffset: i * 16 + k * 4, as: Float.self)
                            if w <= 0 { continue }
                            let j = Int(J.loadUnaligned(fromByteOffset: i * 8 + k * 2, as: UInt16.self))
                            if j < mats.count { r += w * (mats[j] * v) }
                        }
                        let p = simd_float3(r.x, r.y, r.z)
                        mn = simd_min(mn, p); mx = simd_max(mx, p)
                    }
                }
            }
        }
        guard mx.y > mn.y else { return }
        centro = (mn + mx) / 2
        alto = mx.y - mn.y
        suelos = mn.y
    }
    private var suelos: Float?

    private func montarLuzYCamara() {
        let cam = SCNCamera()
        cam.fieldOfView = 24
        cam.zNear = 0.01
        cam.zFar = 100
        camara.camera = cam
        // (Me ves entera con algo de aire, como en las fotos: 1,24 veces mi altura, en toda la pantalla.)
        distancia = (alto * aire) / tan(Float(12) * .pi / 180)
        orbita.simdPosition = centro
        orbita.addChildNode(camara)
        escena.rootNode.addChildNode(orbita)
        // Las luces van con la cámara, como en Lilac en el PC («Luz real»): la principal, cálida, arriba a la
        // izquierda y por delante; un relleno frío a la derecha; y el ambiente de alrededor. (Mismas direcciones y
        // fuerzas que su sombreado: Lk, Lf y «around».)
        func luz(_ intensidad: CGFloat, _ color: UIColor, hacia l: simd_float3) {
            let li = SCNLight()
            li.type = .directional
            li.intensity = intensidad
            li.color = color
            let n = SCNNode()
            n.light = li
            // (Una luz direccional alumbra por su -Z: su +Z mira hacia la luz.)
            n.simdOrientation = simd_quatf(from: simd_float3(0, 0, 1), to: simd_normalize(l))
            orbita.addChildNode(n)
        }
        luz(850, UIColor(red: 1, green: 0.97, blue: 0.92, alpha: 1), hacia: simd_float3(-0.45, 0.7, 0.55))
        luz(220, UIColor(red: 0.75, green: 0.82, blue: 1, alpha: 1), hacia: simd_float3(0.7, 0.1, 0.5))
        let amb = SCNLight()
        amb.type = .ambient
        amb.intensity = 1000
        amb.color = UIColor(red: 0.331, green: 0.339, blue: 0.367, alpha: 1)
        let na = SCNNode()
        na.light = amb
        escena.rootNode.addChildNode(na)
        escena.background.contents = UIColor.black
    }

    /// El anillo lila del suelo, como el escenario del PC.
    private func suelo() {
        let lado = CGFloat(alto * 0.95)
        let plano = SCNPlane(width: lado, height: lado)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor.black
        m.emission.contents = Figura3D.anillo()
        m.blendMode = .add
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        plano.materials = [m]
        let n = SCNNode(geometry: plano)
        n.simdOrientation = simd_quatf(angle: -.pi / 2, axis: simd_float3(1, 0, 0))
        n.simdPosition = simd_float3(centro.x, (suelos ?? (centro.y - alto / 2)) + 0.005, centro.z)
        figura.addChildNode(n)
    }

    // MARK: Imágenes

    static func imagen(_ d: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    static func voltear(_ uv: Data) -> Data {
        var f = [Float](repeating: 0, count: uv.count / 4)
        _ = f.withUnsafeMutableBytes { uv.copyBytes(to: $0) }
        for i in stride(from: 1, to: f.count, by: 2) { f[i] = 1 - f[i] }
        return f.withUnsafeBytes { Data($0) }
    }

    private static func lienzo(_ w: Int, _ h: Int, _ dibuja: (CGContext) -> Void) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        dibuja(ctx)
        return ctx.makeImage()
    }

    static func anillo() -> CGImage? {
        lienzo(128, 128) { ctx in
            let cs = CGColorSpaceCreateDeviceRGB()
            let c = CGPoint(x: 64, y: 64)
            guard let g = CGGradient(colorsSpace: cs, colors: [
                CGColor(red: 0.45, green: 0.3, blue: 0.8, alpha: 0.5), CGColor(red: 0.2, green: 0.12, blue: 0.4, alpha: 0.2), CGColor(red: 0, green: 0, blue: 0, alpha: 0),
            ] as CFArray, locations: [0, 0.6, 1]) else { return }
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: 64, options: [])
            ctx.setStrokeColor(CGColor(red: 0.6, green: 0.85, blue: 1, alpha: 0.8))
            ctx.setLineWidth(2)
            ctx.strokeEllipse(in: CGRect(x: 14, y: 14, width: 100, height: 100))
        }
    }
}

extension simd_float4x4 {
    init(translation t: simd_float3) {
        self.init(simd_float4(1, 0, 0, 0), simd_float4(0, 1, 0, 0), simd_float4(0, 0, 1, 0), simd_float4(t.x, t.y, t.z, 1))
    }
}
