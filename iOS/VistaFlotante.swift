// Yo en la app del iPhone (28/12/2026): la misma capa que sale a la ventana flotante (tiene que verse en la app para
// que iOS la deje flotar). (29/12/2026, diseño nuevo) Arriba en Inicio, en grande (TarjetaYo), con la píldora de lo que
// hago; en pequeño en la cabecera de Hilos y de Reloj (MiniYo, en Estilo.swift), para que la ventana pueda salir sola
// al salir de la app desde cualquier pestaña. Y, para las pruebas del simulador, una vista previa de la Live Activity
// (como se ve en la pantalla bloqueada y en la isla desplegada).
import AVFoundation
import SwiftUI
import UIKit

/// La capa de la ventana flotante, dentro de la app. (29/12/2026) Hay una sola capa y puede haber varias de estas
/// vistas (una por pestaña): se la queda la que está en pantalla, al entrar en la ventana o al redibujarse; las de las
/// pestañas escondidas (fuera de la ventana) no la tocan.
struct CapaFlotante: UIViewRepresentable {
    final class Vista: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { reclamar() }
        }

        func reclamar() {
            let capa = Flotante.shared.capa
            // (29/12/2026) Debajo, la capa del vídeo del PC: la que sale a la ventana flotante cuando hay PC.
            let pc = Flotante.shared.capaPC
            if pc.superlayer !== layer { layer.insertSublayer(pc, at: 0) }
            if capa.superlayer !== layer { layer.addSublayer(capa) }
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let capa = Flotante.shared.capa
            guard capa.superlayer === layer else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            capa.frame = bounds
            if Flotante.shared.capaPC.superlayer === layer { Flotante.shared.capaPC.frame = bounds }
            CATransaction.commit()
        }
    }

    func makeUIView(context: Context) -> Vista {
        let v = Vista()
        v.backgroundColor = .black
        v.clipsToBounds = true
        return v
    }

    func updateUIView(_ uiView: Vista, context: Context) {
        if uiView.window != nil { uiView.reclamar() }
    }
}

/// Yo, en grande, arriba en Inicio: la capa en vivo sobre mi escenario oscuro, la píldora de lo que hago y, si estoy
/// hablando, mis subtítulos. Con la ventana flotante abierta, lo dice (la capa está allí).
struct TarjetaYo: View {
    @ObservedObject private var flotante = Flotante.shared
    @ObservedObject private var vigia = VigiaMovil.shared

    private var forma: RoundedRectangle { RoundedRectangle(cornerRadius: 28, style: .continuous) }

    var body: some View {
        ZStack {
            Color.black
            CapaFlotante()
            // (Un resplandor lila en los lados y abajo, sobre el negro del escenario; a mí, en el centro, casi no me toca.)
            RadialGradient(colors: [Tema.lila.opacity(0.30), .clear], center: UnitPoint(x: 0, y: 1), startRadius: 0, endRadius: 230)
                .allowsHitTesting(false)
            RadialGradient(colors: [Tema.lila.opacity(0.22), .clear], center: UnitPoint(x: 1, y: 0.95), startRadius: 0, endRadius: 200)
                .allowsHitTesting(false)
            LinearGradient(colors: [.clear, Tema.fondo.opacity(0.7)], startPoint: UnitPoint(x: 0.5, y: 0.72), endPoint: .bottom)
                .allowsHitTesting(false)
            if flotante.activa { enLaVentana.transition(.opacity) }
        }
        .overlay(alignment: .topLeading) {
            PildoraEstado()
                .padding(14)
        }
        .overlay(alignment: .bottom) { subtitulos }
        .clipShape(forma)
        .overlay(forma.strokeBorder(LinearGradient(colors: [Tema.lila.opacity(0.6), Tema.lila.opacity(0.1)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .shadow(color: Tema.lila.opacity(0.2), radius: 24, y: 10)
        .animation(Tema.muelle, value: flotante.activa)
    }

    private var enLaVentana: some View {
        VStack(spacing: 10) {
            Image(systemName: "pip.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Tema.lilaClaro)
                .symbolEffect(.pulse)
            Text("Estoy en la ventana flotante")
                .font(Tema.letra(.headline, .semibold))
                .foregroundStyle(Tema.texto)
            Text("Toca «Quitar» para volver aquí.")
                .font(Tema.letra(.footnote))
                .foregroundStyle(Tema.secundario)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Tema.fondo.opacity(0.86))
    }

    /// Lo que estoy diciendo, mientras lo digo.
    @ViewBuilder
    private var subtitulos: some View {
        if let d = vigia.estado?.reloj?.dice, (d.hace ?? 99) < 14, !d.texto.isEmpty, !flotante.activa {
            Text(d.texto)
                .font(Tema.letra(.callout, .medium))
                .foregroundStyle(Tema.texto)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .shadow(color: .black.opacity(0.8), radius: 6)
                .padding(.horizontal, 22)
                .padding(.bottom, 16)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .id(d.texto)
        }
    }
}

/// La píldora de lo que hago: «Trabajando · <chat> · 3:35», «Te pregunto · <chat>», «En reposo» o «Sin conexión con
/// el PC». Si te pregunto algo mientras trabajo, un punto ámbar al final.
struct PildoraEstado: View {
    @ObservedObject private var vigia = VigiaMovil.shared
    @ObservedObject private var respuestas = RespuestasMovil.shared

    struct Datos: Equatable {
        var texto: String
        var icono: String
        var color: Color
        var vivo = false
        var cronometro = false
        var puntoAmbar = false
    }

    static func datos(_ e: EstadoLilac?, preguntas: [EstadoLilac.Pregunta]) -> Datos {
        guard let e, let s = e.estado else { return Datos(texto: "Sin conexión con el PC", icono: "wifi.slash", color: Tema.secundario) }
        let titulo = (s.titulo ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let conChat = { (t: String) in titulo.isEmpty ? t : t + " · " + titulo }
        if Lilac.activa(e) {
            return Datos(texto: conChat(TextosHilos.modo(s.mode)), icono: TextosHilos.icono(s.mode), color: Tema.lilaClaro,
                         vivo: true, cronometro: true, puntoAmbar: !preguntas.isEmpty)
        }
        if let p = preguntas.first {
            return Datos(texto: "Te pregunto · " + p.chat, icono: "questionmark.bubble.fill", color: Tema.ambar, vivo: true)
        }
        switch s.mode ?? "" {
        case "done": return Datos(texto: conChat("Terminado"), icono: "checkmark.circle.fill", color: Tema.verdeClaro)
        case "error": return Datos(texto: conChat("Algo ha fallado"), icono: "exclamationmark.triangle.fill", color: Tema.rojo)
        default: return Datos(texto: "En reposo", icono: "moon.zzz.fill", color: Tema.secundario)
        }
    }

    var body: some View {
        let ps = (vigia.estado?.reloj?.preguntas ?? []).filter { !respuestas.luego.contains($0.id) && respuestas.hechas[$0.id] == nil }.sorted { $0.at > $1.at }
        let d = PildoraEstado.datos(vigia.estado, preguntas: ps)
        HStack(spacing: 7) {
            Image(systemName: d.icono)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(d.color)
                .symbolEffect(.pulse, isActive: d.vivo)
                .contentTransition(.symbolEffect(.replace))
            Text(d.texto)
                .font(Tema.letra(.subheadline, .semibold))
                .foregroundStyle(Tema.texto)
                .lineLimit(1)
            if d.cronometro {
                Text("·")
                    .font(Tema.letra(.subheadline, .semibold))
                    .foregroundStyle(Tema.secundario)
                Text(vigia.modoDesde, style: .timer)
                    .font(Tema.letra(.subheadline, .semibold).monospacedDigit())
                    .foregroundStyle(Tema.lilaClaro)
                    .fixedSize()
                    .layoutPriority(1)
            }
            if d.puntoAmbar { PuntoAmbar(tamano: 8).layoutPriority(1) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .cristal(Capsule())
        .animation(Tema.muelle, value: d)
    }
}

/// (Pruebas) (30/12/2026) La vista previa con lo que la app prepara para la isla en cada latido (la figurita de ahora,
/// por dónde voy, mis subtítulos…), para verla moverse en las capturas del simulador; sin nada aún, el ejemplo.
struct VistaPreviaIslaViva: View {
    @ObservedObject private var viva = IslaViva.shared

    var body: some View {
        VistaPreviaIsla(estado: viva.estado ?? VistaPreviaIsla.ejemplo, conDatos: true)
            .onAppear { IslaViva.shared.mirando = true }
            .onDisappear { IslaViva.shared.mirando = false }
    }
}

/// (Pruebas) La Live Activity como se ve en la pantalla bloqueada y en la isla (desplegada, compacta y mínima). En el
/// simulador no se puede desplegar la isla de verdad sin dedo.
struct VistaPreviaIsla: View {
    let estado: AtributosLilac.ContentState
    /// (30/12/2026) Con los datos de la isla animada debajo (postura, x, pesos) y mis figuritas.
    var conDatos = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.2, green: 0.25, blue: 0.45), Color(red: 0.45, green: 0.3, blue: 0.55)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                Text("Vista previa (pruebas)").font(.caption).foregroundStyle(.white.opacity(0.7))
                // La isla desplegada.
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 10) {
                        IslaIzquierda(estado: estado)
                        IslaCentro(estado: estado)
                        IslaDerecha(estado: estado)
                    }
                    IslaAbajo(estado: estado)
                }
                .padding(16)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 40))
                .padding(.horizontal, 10)
                HStack(spacing: 18) {
                    // La isla compacta (con el hueco de la cámara en medio, por donde cruzo al andar).
                    HStack(spacing: 0) {
                        IslaCompactaIzquierda(estado: estado)
                            .frame(minWidth: 42, alignment: .leading)
                        Spacer(minLength: 0)
                        Capsule().fill(Color(white: 0.1)).frame(width: 90, height: 26)
                        Spacer(minLength: 0)
                        IslaCompactaDerecha(estado: estado)
                            .frame(minWidth: 42, alignment: .trailing)
                    }
                    .padding(.horizontal, 10)
                    .frame(width: 250, height: 37)
                    .background(Color.black, in: Capsule())
                    // La mínima.
                    IslaMinima(estado: estado)
                        .frame(width: 37, height: 37)
                        .background(Color.black, in: Circle())
                }
                // La pantalla bloqueada.
                VistaBloqueoLilac(estado: estado)
                    .background(ColoresIsla.fondo.opacity(0.92), in: RoundedRectangle(cornerRadius: 22))
                    .padding(.horizontal, 12)
                if conDatos { datos }
                Spacer(minLength: 0)
            }
            .padding(.top, 14)
        }
    }

    /// Lo que lleva el estado (y cuánto ocupa: iOS no admite más de 4 KB) y las figuritas que tengo, por postura.
    @ViewBuilder private var datos: some View {
        let bytes = (try? JSONEncoder().encode(estado))?.count ?? 0
        VStack(alignment: .leading, spacing: 6) {
            Text("postura \(estado.postura ?? "—") · x \(String(format: "%.2f", estado.posX)) · mira \(estado.mira ?? 1) · figurita \(estado.sprite?.count ?? 0) B · estado \(bytes) B")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(FigurasIsla.shared.resumen) { r in
                        VStack(spacing: 2) {
                            Group {
                                if let d = r.primera, let img = UIImage(data: d) {
                                    Image(uiImage: img).resizable().interpolation(.medium).scaledToFit()
                                } else {
                                    Image(systemName: "questionmark.square.dashed").foregroundStyle(.white.opacity(0.4))
                                }
                            }
                            .frame(width: 34, height: 34)
                            .background(Color.black, in: RoundedRectangle(cornerRadius: 6))
                            Text(r.postura).font(.system(size: 9, weight: .semibold))
                            Text(r.n == 0 ? "falta" : "\(r.n) · \(r.bytes) B").font(.system(size: 8).monospacedDigit())
                        }
                        .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    static let ejemplo = AtributosLilac.ContentState(
        modo: "tool", titulo: "Repaso del plan", herramienta: "Bash", desde: Date().addingTimeInterval(-205),
        pregunta: AtributosLilac.PreguntaIsla(sid: "prueba", at: 1, chat: "Repaso del plan", texto: "¿Sigo con el siguiente paso del plan?", puedeResponder: true),
        pendientes: 1, tareas: 3, minutos: 95, aviso: nil)
}
