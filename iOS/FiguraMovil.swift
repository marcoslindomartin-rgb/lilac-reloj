// Mi gemelo 3D en el iPhone, para la ventana flotante (28/12/2026). Es una copia adaptada de Watch/Figura3D.swift
// (que no se toca: cada target compila por separado): lee lo mismo (figura.l3d y un .lrh por movimiento), pero del
// almacén del iPhone, y sin dedo, sin corona y sin muñeca. Me muevo como en el PC, parpadeo (la textura «cerrados») y
// pongo las caras que manda el PC (las formas de mi malla). La dibuja Flotante con un SCNRenderer fuera de pantalla;
// cada fotograma pasa por renderer(_:updateAtTime:), en su hilo.
//   Para grabar (cuando iOS no deja usar la GPU en segundo plano), una pose fija: un movimiento y un fotograma, con
//   los ojos abiertos o cerrados y sin gestos.
//
//   figura.l3d: «L3D1», el tamaño del JSON (u32), el JSON (verts, tris, huesos, idx 16|32, bb, partes:
//     {pos, nor, uv, ji, jw, idx, color, relieve, cerrados, g_<gesto>_i/_d} = [desde, bytes] tras el JSON) y los datos.
//   <movimiento>.lrh: «LRH1», fps y huesos (u16), cuántas fotos (u32) y, por foto y hueso, 8 float32
//     (posición, giro x y z w, escala), en el espacio de la figura.
import Foundation
import ImageIO
import SceneKit
import simd
import UIKit

/// Los huesos de un movimiento, leídos sin cargarlos enteros.
struct LRHMovil {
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

struct InfoL3DMovil: Decodable {
    let v: Int
    let verts: Int
    let tris: Int
    let huesos: Int
    let idx: Int
    let bb: [Float]
    let partes: [String: [Int]?]
    let gestos: [String: Int]?
    let nombres: [String]?
    let boca: BocaL3DMovil?
}

struct BocaL3DMovil: Decodable {
    let c: [Float]
    let u: [Float]
    let v: [Float]
    let f: [Float]
    let w: Float
}

final class FiguraMovil: NSObject, SCNSceneRendererDelegate, RepertorioMovil {
    let avatar: String
    let indice: IndicePaquete
    let escena = SCNScene()
    let camara = SCNNode()
    let tris: Int
    /// ¿Tengo la textura de los ojos cerrados? (Si no, no se graba el parpadeo.)
    var parpadea: Bool { materialCerrado != nil }
    private let orbita = SCNNode()
    private let figura = SCNNode()
    private var huesos: [SCNNode] = []
    private var pistas: [String: LRHMovil] = [:]
    private let candado = NSLock()
    private var centro = simd_float3(0, 0, 0)
    private var alto: Float = 1.8
    private var distancia: Float = 5
    private var aire: Float = 0.62

    // Lo que ponen la app y el vigía (con candado; se lee en el hilo de dibujo).
    private var _animador: AnimadorMovil?
    private var _sigoAlPC = false
    private var _pensando = false
    private var gestoPedido: (nombre: String, hasta: Date)?
    var animador: AnimadorMovil? {
        get { candado.lock(); defer { candado.unlock() }; return _animador }
        set { candado.lock(); _animador = newValue; candado.unlock() }
    }
    var sigoAlPC: Bool {
        get { candado.lock(); defer { candado.unlock() }; return _sigoAlPC }
        set { candado.lock(); _sigoAlPC = newValue; candado.unlock() }
    }
    var pensando: Bool {
        get { candado.lock(); defer { candado.unlock() }; return _pensando }
        set { candado.lock(); _pensando = newValue; candado.unlock() }
    }
    /// Solo en el hilo de dibujo, justo antes de dibujar: una pose fija para grabarla (nil: en vivo).
    var poseFija: (clip: String, x: Double, cerrados: Bool)?
    private var tocadoAlGrabar = false

    // El parpadeo.
    private var geometria: SCNGeometry?
    private var materialAbierto: SCNMaterial?
    private var materialCerrado: SCNMaterial?
    private var proximoParpadeo = Date().addingTimeInterval(2.5)
    private var parpadeoHasta: Date?
    // Mis gestos (formas de la malla).
    private var morfador: SCNMorpher?
    private var morfos: [String: Int] = [:]
    private var pesos: [String: Float] = [:]

    init?(avatar: String, indice: IndicePaquete) {
        guard let f = indice.figura else { return nil }
        let url = AlmacenMovil.shared.url(avatar, f.archivo)
        guard AlmacenMovil.shared.tiene(avatar, f.archivo, bytes: f.bytes),
              let d = try? Data(contentsOf: url, options: .alwaysMapped), d.count > 8,
              d.prefix(4) == Data("L3D1".utf8) else { return nil }
        let jl = Int(d[d.startIndex + 4]) | Int(d[d.startIndex + 5]) << 8 | Int(d[d.startIndex + 6]) << 16 | Int(d[d.startIndex + 7]) << 24
        guard d.count >= 8 + jl, let info = try? JSONDecoder().decode(InfoL3DMovil.self, from: d.subdata(in: (d.startIndex + 8)..<(d.startIndex + 8 + jl))) else { return nil }
        let base = d.startIndex + 8 + jl
        func trozo(_ k: String) -> Data? {
            guard let p = info.partes[k] ?? nil, p.count == 2, p[0] >= 0, p[1] >= 0, base + p[0] + p[1] <= d.endIndex else { return nil }
            return d.subdata(in: (base + p[0])..<(base + p[0] + p[1]))
        }
        guard let pos = trozo("pos"), let idx = trozo("idx") else { return nil }
        // (Que el archivo cuadre antes de dárselo a SceneKit: uno de otra versión o roto la cerraría al leer fuera.)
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
        if let uv = trozo("uv") {
            fuentes.append(SCNGeometrySource(data: uv, semantic: .texcoord, vectorCount: V, usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: 8))
        }
        let elemento = SCNGeometryElement(data: idx, primitiveType: .triangles, primitiveCount: info.tris, bytesPerIndex: ancho)
        let geo = SCNGeometry(sources: fuentes, elements: [elemento])
        // (La luz de Lilac en el PC, «Luz real»: difusa con un brillo suave. La textura ya trae los colores de la ficha.)
        let m = SCNMaterial()
        m.lightingModel = .blinn
        if let c = trozo("color").flatMap(FiguraMovil.imagen) { m.diffuse.contents = c } else { m.diffuse.contents = UIColor(red: 0.7, green: 0.6, blue: 0.95, alpha: 1) }
        if let r = trozo("relieve").flatMap(FiguraMovil.imagen) { m.normal.contents = r }
        m.diffuse.mipFilter = .linear
        m.specular.contents = UIColor(white: 0.25, alpha: 1)
        m.shininess = 40
        m.isDoubleSided = true
        geo.materials = [m]
        geometria = geo
        materialAbierto = m
        if let c = trozo("cerrados").flatMap(FiguraMovil.imagen), let mc = m.copy() as? SCNMaterial {
            mc.diffuse.contents = c
            materialCerrado = mc
        }
        let malla = SCNNode(geometry: geo)
        figura.addChildNode(malla)
        // Mis gestos: cada uno, una forma completa (mis puntos en reposo más su movimiento), como en el reloj.
        if let gs = info.gestos, !gs.isEmpty {
            var objetivos: [SCNGeometry] = []
            var reposo = [Float](repeating: 0, count: V * 3)
            _ = reposo.withUnsafeMutableBytes { pos.copyBytes(to: $0, count: min(pos.count, V * 12)) }
            for (nombre, n) in gs.sorted(by: { $0.key < $1.key }) {
                guard let ii = trozo("g_\(nombre)_i"), let dd = trozo("g_\(nombre)_d"), dd.count >= n * 12, ii.count >= n * ancho else { continue }
                var delta = reposo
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
                var fuentesForma = [SCNGeometrySource(data: datos, semantic: .vertex, vectorCount: V, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)]
                if let nn = normalesLeidas { fuentesForma.append(SCNGeometrySource(data: nn, semantic: .normal, vectorCount: V, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)) }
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
            let pesosPiel = SCNGeometrySource(data: jw, semantic: .boneWeights, vectorCount: V, usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
            let ident = [NSValue](repeating: NSValue(scnMatrix4: SCNMatrix4Identity), count: B)
            // (Un busto, un solo hueso: sin piel, la malla colgada de su hueso; con piel, las formas no se veían.)
            if B == 1 {
                malla.removeFromParentNode(); huesos[0].addChildNode(malla)
            } else {
                let piel = SCNSkinner(baseGeometry: geo, bones: huesos, boneInverseBindTransforms: ident, boneWeights: pesosPiel, boneIndices: indices)
                malla.skinner = piel
                piel.skeleton = figura
            }
            encuadrar(pos: pos, ji: ji, jw: jw, V: V)
        } else if info.bb.count == 6 {
            centro = simd_float3((info.bb[0] + info.bb[3]) / 2, (info.bb[1] + info.bb[4]) / 2, (info.bb[2] + info.bb[5]) / 2)
            alto = max(0.1, info.bb[4] - info.bb[1])
        }
        // El interior de mi boca: un óvalo oscuro tras los labios (al abrirla no se ve el hueco).
        var nodoCara: SCNNode?
        if huesos.count == 1 {
            nodoCara = huesos[0]
        } else if let ns = info.nombres, let k = ns.firstIndex(where: { let n = $0.lowercased(); return n.hasSuffix("head") || n.hasSuffix("cabeza") }), k < huesos.count {
            nodoCara = huesos[k]
        }
        if let b = info.boca, b.c.count == 3, b.u.count == 3, b.v.count == 3, b.f.count == 3, b.w > 0, let padre = nodoCara ?? (huesos.isEmpty ? figura : nil) {
            let pc = simd_float3(b.c[0], b.c[1], b.c[2])
            let u = simd_normalize(simd_float3(b.u[0], b.u[1], b.u[2])), v = simd_normalize(simd_float3(b.v[0], b.v[1], b.v[2])), f = simd_normalize(simd_float3(b.f[0], b.f[1], b.f[2]))
            let esfera = SCNSphere(radius: 1)
            esfera.segmentCount = 16
            let mi = SCNMaterial()
            mi.lightingModel = .constant
            mi.diffuse.contents = UIColor(red: 0.06, green: 0.015, blue: 0.02, alpha: 1)
            esfera.materials = [mi]
            let interior = SCNNode(geometry: esfera)
            let c = pc - f * (0.5 * b.w)
            interior.simdTransform = simd_float4x4(columns: (simd_float4(u * (0.7 * b.w), 0), simd_float4(v * (0.3 * b.w), 0), simd_float4(f * (0.3 * b.w), 0), simd_float4(c, 1)))
            padre.addChildNode(interior)
        }
        // (Las formas, después de la piel: con ella, SceneKit las pone antes de deformarla con los huesos.)
        if let mo = morfador { malla.morpher = mo }
        escena.rootNode.addChildNode(figura)
        montarLuzYCamara()
        suelo()
        NSLog("LilacFlotante: figura %@ con %ld triángulos, %ld huesos, gestos [%@], parpadeo %@", avatar, info.tris, B, morfos.keys.sorted().joined(separator: ","), materialCerrado == nil ? "no" : "sí")
    }

    // MARK: Lo que pide el PC

    /// La cara que pongo por lo que pasa en el PC (sonrisa al terminar, duda al preguntar…), tres segundos.
    func caraDelPC(_ nombre: String) {
        candado.lock(); gestoPedido = (nombre, Date().addingTimeInterval(3)); candado.unlock()
    }

    // MARK: Repertorio

    private var presentes = Set<String>()
    private let candadoTiene = NSLock()

    func tiene(_ clip: String) -> Bool {
        candadoTiene.lock(); defer { candadoTiene.unlock() }
        if presentes.contains(clip) { return true }
        guard let c = indice.clip(clip), let h = c.huesos, AlmacenMovil.shared.tiene(avatar, h, bytes: c.huesosBytes ?? 0) else { return false }
        presentes.insert(clip)
        return true
    }

    private func pista(_ clip: String) -> LRHMovil? {
        if let p = pistas[clip] { return p }
        guard let c = indice.clip(clip), let h = c.huesos, tiene(clip), let p = LRHMovil(url: AlmacenMovil.shared.url(avatar, h)), p.huesos == huesos.count else { return nil }
        pistas[clip] = p
        return p
    }

    /// ¿Hay algo que mover? (Una figura sin huesos no tiene movimientos: solo respira.)
    var tieneHuesos: Bool { !huesos.isEmpty }

    // MARK: Cada fotograma (hilo de dibujo de Flotante)

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        if let p = poseFija {
            aplicarFija(p)
            return
        }
        let ahora = Date()
        candado.lock()
        let an = _animador, pc = _sigoAlPC, pens = _pensando
        let pedido = gestoPedido
        candado.unlock()
        if tocadoAlGrabar {
            // (Tras grabar una pose: los ojos y los gestos como iban.)
            tocadoAlGrabar = false
            if let a = materialAbierto { geometria?.materials = [parpadeoHasta != nil ? (materialCerrado ?? a) : a] }
            if let mo = morfador { for (nombre, i) in morfos { mo.setWeight(CGFloat(pesos[nombre] ?? 0), forTargetAt: i) } }
        }
        parpadear(ahora)
        gesticular(ahora, pedido: pedido, pensando: pens)
        if huesos.isEmpty {
            // Sin huesos: respiro y miro un poco a los lados.
            let t = Float(time)
            figura.simdOrientation = simd_quatf(angle: 0.07 * sin(t * 0.45), axis: simd_float3(0, 1, 0))
            figura.simdScale = simd_float3(repeating: 1 + 0.006 * sin(t * 1.3))
        }
        if !huesos.isEmpty, let an, let p = an.posicion(ahora, rep: self, sigoAlPC: pc), let lrh = pista(p.clip) {
            colocar(lrh, p.x, bucle: indice.clip(p.clip)?.bucle ?? false)
        }
    }

    private func aplicarFija(_ p: (clip: String, x: Double, cerrados: Bool)) {
        tocadoAlGrabar = true
        if let lrh = pista(p.clip) { colocar(lrh, p.x, bucle: indice.clip(p.clip)?.bucle ?? false) }
        if let a = materialAbierto { geometria?.materials = [p.cerrados ? (materialCerrado ?? a) : a] }
        if let mo = morfador { for (_, i) in morfos { mo.setWeight(0, forTargetAt: i) } }
        if huesos.isEmpty { figura.simdOrientation = simd_quatf(angle: 0, axis: simd_float3(0, 1, 0)); figura.simdScale = simd_float3(repeating: 1) }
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

    /// La cara que manda el PC y una duda leve mientras pienso; todo suave (sin voz aquí: la boca, cerrada).
    private func gesticular(_ ahora: Date, pedido: (nombre: String, hasta: Date)?, pensando: Bool) {
        guard let mo = morfador else { return }
        var meta: [String: Float] = [:]
        if let p = pedido, ahora < p.hasta { meta[p.nombre] = 0.85 }
        if pensando { meta["duda"] = max(meta["duda"] ?? 0, 0.3) }
        for (nombre, i) in morfos {
            let m = meta[nombre] ?? 0, a = pesos[nombre] ?? 0
            let n = abs(m - a) < 0.002 ? m : a + (m - a) * 0.08
            if n != a || pesos[nombre] == nil { mo.setWeight(CGFloat(n), forTargetAt: i); pesos[nombre] = n }
        }
    }

    /// Cada hueso, entre la foto de antes y la de después.
    private func colocar(_ l: LRHMovil, _ x: Double, bucle: Bool) {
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
            return FiguraMovil.traslacion(h.p) * simd_float4x4(h.q) * simd_float4x4(diagonal: simd_float4(h.s, h.s, h.s, 1))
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
        // (Me ves entera con algo de aire: 1,24 veces mi altura en la ventana, que es de 3:4.)
        distancia = (alto * aire) / tan(Float(12) * .pi / 180)
        orbita.simdPosition = centro
        orbita.addChildNode(camara)
        camara.simdPosition = simd_float3(0, -0.03 * alto, distancia)
        escena.rootNode.addChildNode(orbita)
        // Las luces de Lilac en el PC («Luz real»): la principal, cálida, arriba a la izquierda y por delante; un
        // relleno frío a la derecha; y el ambiente.
        func luz(_ intensidad: CGFloat, _ color: UIColor, hacia l: simd_float3) {
            let li = SCNLight()
            li.type = .directional
            li.intensity = intensidad
            li.color = color
            let n = SCNNode()
            n.light = li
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
        m.emission.contents = FiguraMovil.anillo()
        m.blendMode = .add
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        plano.materials = [m]
        let n = SCNNode(geometry: plano)
        n.simdOrientation = simd_quatf(angle: -.pi / 2, axis: simd_float3(1, 0, 0))
        n.simdPosition = simd_float3(centro.x, (suelos ?? (centro.y - alto / 2)) + 0.005, centro.z)
        figura.addChildNode(n)
    }

    // MARK: Utilidades

    static func traslacion(_ t: simd_float3) -> simd_float4x4 {
        simd_float4x4(simd_float4(1, 0, 0, 0), simd_float4(0, 1, 0, 0), simd_float4(0, 0, 1, 0), simd_float4(t.x, t.y, t.z, 1))
    }

    static func imagen(_ d: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    static func anillo() -> CGImage? {
        guard let ctx = CGContext(data: nil, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let c = CGPoint(x: 64, y: 64)
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            CGColor(red: 0.45, green: 0.3, blue: 0.8, alpha: 0.5), CGColor(red: 0.2, green: 0.12, blue: 0.4, alpha: 0.2), CGColor(red: 0, green: 0, blue: 0, alpha: 0),
        ] as CFArray, locations: [0, 0.6, 1]) {
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: 64, options: [])
        }
        ctx.setStrokeColor(CGColor(red: 0.6, green: 0.85, blue: 1, alpha: 0.8))
        ctx.setLineWidth(2)
        ctx.strokeEllipse(in: CGRect(x: 14, y: 14, width: 100, height: 100))
        return ctx.makeImage()
    }
}
