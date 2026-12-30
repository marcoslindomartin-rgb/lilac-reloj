// Cómo se me ve en la Live Activity: en la pantalla bloqueada (y en StandBy, que la agranda a toda la pantalla) y en
// la isla dinámica (compacta, mínima y desplegada). Mi cara es un orbe lila hecho aquí (sin fotos del avatar: la
// extensión no ve el almacén de la app sin grupo de apps, que la firma gratuita puede no dar). El color del orbe y el
// icono dicen lo que hago; si te he preguntado algo, un punto naranja y, abajo, la pregunta con «Sí» y «No».
// Las usan la extensión (Actividad/) y, en las pruebas, la app (para verlas en una captura).
// (30/12/2026, Marcos: «que en la Dynamic Island te muevas o la uses de forma más animada; ahora solo sales pero no haces
// más».) Si el paquete de mi avatar trae figuritas, voy yo entera (la figurita de ahora, que la app cambia cada ~1,5 s):
//   · en la isla compacta, a la izquierda; al andar cruzo por detrás de la cámara al otro lado (y lo de la derecha pasa
//     a la izquierda);
//   · en la desplegada y en la pantalla bloqueada, en una franja por la que ando según x, volteada según hacia dónde
//     miro, sobre un suelo que es el indicador de trabajo (se va llenando solo, minuto a minuto); debajo, mis
//     subtítulos con «Callar»; y arriba, «Abrir hilo». Con una pregunta, la franja se quita (no cabe) y salgo quieta
//     a la izquierda, con «Sí», «No» y, si hablo, «Callar».
// El paso de un sitio a otro se anima (1,3 s) y una figurita se funde con la siguiente. Sin figuritas, como antes.
import AppIntents
import SwiftUI

enum ColoresIsla {
    static let lila = Color(red: 0.62, green: 0.48, blue: 0.98)
    static let lilaClaro = Color(red: 0.86, green: 0.78, blue: 1.0)
    static let fondo = Color(red: 0.07, green: 0.05, blue: 0.14)
    static let tarjeta = Color(red: 0.2, green: 0.14, blue: 0.38)
    static let anillo = Color(red: 0.6, green: 0.85, blue: 1.0)

    static func de(_ modo: String) -> Color {
        switch modo {
        case "thinking": return Color(red: 0.72, green: 0.56, blue: 1.0)
        case "tool", "typing", "writing": return Color(red: 0.55, green: 0.42, blue: 1.0)
        case "done": return Color(red: 0.45, green: 0.85, blue: 0.7)
        case "error": return Color(red: 1.0, green: 0.45, blue: 0.45)
        case "sin": return Color(white: 0.45)
        default: return Color(red: 0.45, green: 0.35, blue: 0.75)
        }
    }
}

/// (30/12/2026) Los tiempos de la isla animada: el paso (cuando ando) y el fundido de una figurita con la siguiente.
enum AnimacionIsla {
    static let paso = Animation.easeInOut(duration: 1.3)
    static let fundido = Animation.easeInOut(duration: 0.6)
    static let cruce = Animation.easeInOut(duration: 1.0)
}

/// Mi orbe: una esfera lila con brillo arriba a la izquierda y su anillo; con un punto naranja si te pregunto algo.
struct OrbeIsla: View {
    var modo: String
    var aviso = false
    /// (29/12/2026) La cara en miniatura que viene en el estado de la isla (si la hay, antes que la del grupo).
    var cara: Data? = nil

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // (29/12/2026) La cara de mi avatar, si la app la ha dejado en el grupo; si no, el orbe.
            if let img = cara.flatMap({ UIImage(data: $0) }) ?? CaraIsla.imagen() {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(ColoresIsla.de(modo).opacity(0.9), lineWidth: 1.5))
            } else {
                Circle()
                    .fill(EllipticalGradient(colors: [ColoresIsla.lilaClaro, ColoresIsla.de(modo), Color(red: 0.16, green: 0.09, blue: 0.34)],
                                             center: UnitPoint(x: 0.36, y: 0.3), startRadiusFraction: 0, endRadiusFraction: 0.75))
                    .overlay(Circle().strokeBorder(ColoresIsla.anillo.opacity(0.55), lineWidth: 1))
            }
            if aviso { PuntoNaranja() }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// El punto naranja de «te pregunto algo».
struct PuntoNaranja: View {
    var body: some View {
        Circle().fill(Color.orange)
            .overlay(Circle().strokeBorder(Color.black.opacity(0.6), lineWidth: 1))
            .frame(width: 9, height: 9)
            .offset(x: 2, y: -2)
    }
}

// MARK: La figurita (30/12/2026)

/// Yo, en figurita: la de ahora, volteada si miro a la izquierda; cada figurita nueva se funde con la anterior. Sin
/// figurita, mi cara en miniatura o el orbe.
struct FiguraIsla: View {
    let estado: AtributosLilac.ContentState
    var lado: CGFloat
    var aviso = false
    /// (Fuera de la isla, que es negra: un fondo negro redondeado, para que no se vea el cuadrado negro de la figurita.)
    var fondo = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let d = estado.sprite, let img = UIImage(data: d) {
                if fondo {
                    RoundedRectangle(cornerRadius: lado * 0.24).fill(Color.black)
                }
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.medium)
                    .scaledToFit()
                    .frame(width: lado, height: lado)
                    .scaleEffect(x: estado.volteada ? -1 : 1, y: 1)
                    // (Cada figurita es una vista nueva: así la anterior se va fundiendo.)
                    .id(d)
                    .transition(.opacity)
            } else {
                OrbeIsla(modo: estado.modo, cara: estado.caraMini)
                    .frame(width: lado, height: lado)
            }
            if aviso { PuntoNaranja() }
        }
        .frame(width: lado, height: lado)
        .animation(AnimacionIsla.fundido, value: estado.sprite)
    }
}

/// El suelo por el que ando: mientras trabajo, el indicador de trabajo (se llena él solo cada dos minutos desde que
/// empecé, sin que la app tenga que ponerlo al día); en reposo, una raya tenue.
struct SueloIsla: View {
    let estado: AtributosLilac.ContentState

    var body: some View {
        if estado.activa {
            ProgressView(timerInterval: estado.tramoDeTrabajo, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .progressViewStyle(.linear)
            .tint(ColoresIsla.de(estado.modo))
            .frame(height: 4)
        } else {
            Capsule()
                .fill(Color.white.opacity(0.14))
                .frame(height: 2)
        }
    }
}

/// La franja por la que me muevo: voy de un lado a otro según x (el paso se anima) sobre mi suelo.
struct FranjaIsla: View {
    let estado: AtributosLilac.ContentState
    var alto: CGFloat = 36
    /// (En la pantalla bloqueada, que no es negra: la franja, en un escenario negro redondeado, para que no se vea el
    /// cuadrado negro de la figurita.)
    var escenario = false

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottomLeading) {
                SueloIsla(estado: estado)
                    .frame(width: g.size.width)
                FiguraIsla(estado: estado, lado: alto)
                    .offset(x: max(0, g.size.width - alto) * CGFloat(estado.posX), y: -3)
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .bottomLeading)
        }
        .frame(height: alto + 4)
        .animation(AnimacionIsla.paso, value: estado.posX)
        .padding(.horizontal, escenario ? 10 : 0)
        .padding(.vertical, escenario ? 4 : 0)
        .background(escenario ? Color.black : Color.clear, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Lo que digo ahora (mis subtítulos).
struct SubtitulosIsla: View {
    let texto: String
    var lineas = 2

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "waveform")
                .foregroundStyle(ColoresIsla.lilaClaro)
            Text(texto)
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(lineas)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .font(.caption)
        .animation(AnimacionIsla.fundido, value: texto)
    }
}

/// «Callar»: que deje de hablar (CallarLilac, sin abrir la app). Con soloIcono, pequeño (junto a «Sí» y «No»).
struct BotonCallar: View {
    var soloIcono = false

    var body: some View {
        Button(intent: CallarLilac()) {
            Group {
                if soloIcono {
                    Image(systemName: "speaker.slash.fill")
                        .frame(width: 34, height: 30)
                } else {
                    Label("Callar", systemImage: "speaker.slash.fill")
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .background(Color.white.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Callar")
    }
}

/// «Abrir hilo»: el hilo de mi pregunta o el del chat en el que trabajo (o, si no lo sé, la lista de hilos).
struct BotonAbrirHilo: View {
    let estado: AtributosLilac.ContentState

    var body: some View {
        Link(destination: DatosWidget.enlace(sid: estado.hiloParaAbrir)) {
            Image(systemName: "arrow.up.forward.app.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(ColoresIsla.lilaClaro)
                .frame(width: 30, height: 30)
        }
        .accessibilityLabel("Abrir hilo")
    }
}

/// Lo que hago, en un círculo de su color (con el punto naranja si te pregunto algo).
struct SimboloModoIsla: View {
    let estado: AtributosLilac.ContentState
    var lado: CGFloat = 36

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Circle()
                .fill(ColoresIsla.de(estado.modo).opacity(0.22))
                .overlay(Circle().strokeBorder(ColoresIsla.de(estado.modo).opacity(0.7), lineWidth: 1.2))
                .overlay(
                    Image(systemName: estado.simbolo)
                        .font(.system(size: lado * 0.42, weight: .semibold))
                        .foregroundStyle(ColoresIsla.de(estado.modo))
                )
            if estado.pregunta != nil { PuntoNaranja() }
        }
        .frame(width: lado, height: lado)
    }
}

/// Cuántas preguntas mías esperan, en naranja.
struct InsigniaPendientes: View {
    let n: Int
    var body: some View {
        Text("\(n)")
            .font(.caption.weight(.bold))
            .foregroundStyle(.black)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.orange, in: Capsule())
    }
}

/// «Sí» y «No» para una pregunta (o, si no se puede contestar desde aquí, por qué). (30/12/2026) Si estoy hablando,
/// también «Callar», pequeño, en la misma fila.
struct BotonesIsla: View {
    let pregunta: AtributosLilac.PreguntaIsla
    var callar = false

    var body: some View {
        if pregunta.puedeResponder {
            HStack(spacing: 8) {
                boton("Sí", "checkmark", Color(red: 0.3, green: 0.68, blue: 0.45))
                boton("No", "xmark", Color(red: 0.55, green: 0.3, blue: 0.4))
                if callar { BotonCallar(soloIcono: true) }
            }
        } else {
            HStack(spacing: 8) {
                Text("Ese chat no está abierto en el PC: contéstame allí.")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.6))
                if callar {
                    Spacer(minLength: 0)
                    BotonCallar(soloIcono: true)
                }
            }
        }
    }

    private func boton(_ t: String, _ icono: String, _ color: Color) -> some View {
        Button(intent: ResponderLilac(sid: pregunta.sid, at: pregunta.at, respuesta: t)) {
            Label(t, systemImage: icono)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(color, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Lo que hago y desde cuándo (el contador va solo).
struct LineaModo: View {
    let estado: AtributosLilac.ContentState
    var fuente: Font = .subheadline

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: estado.simbolo)
                .foregroundStyle(ColoresIsla.de(estado.modo))
            Text(estado.etiqueta)
                .lineLimit(1)
            if estado.activa {
                Text(estado.desde, style: .timer)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: 64, alignment: .leading)
            }
        }
        .font(fuente)
    }
}

/// La pregunta (o lo último que contestaste, o mi día).
struct PieIsla: View {
    let estado: AtributosLilac.ContentState
    var caducada = false
    /// (30/12/2026) Más apretado (con la figurita, la isla y la pantalla bloqueada no dan más de sí): la pregunta, en
    /// dos líneas.
    var compacto = false

    var body: some View {
        VStack(alignment: .leading, spacing: compacto ? 4 : 6) {
            if let a = estado.aviso {
                Text(a)
                    .font(.footnote)
                    .foregroundStyle(Color(red: 0.6, green: 0.95, blue: 0.7))
                    .lineLimit(2)
            }
            if let p = estado.pregunta {
                HStack(spacing: 4) {
                    Image(systemName: "questionmark.bubble.fill").foregroundStyle(.orange)
                    Text(estado.pendientes > 1 ? "Te pregunto (\(estado.pendientes) esperan) · \(p.chat)" : "Te pregunto · \(p.chat)")
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))
                Text(p.texto)
                    .font(compacto ? Font.footnote : Font.callout)
                    .foregroundStyle(.white)
                    .lineLimit(compacto ? 2 : 3)
                    .fixedSize(horizontal: false, vertical: true)
                if !caducada { BotonesIsla(pregunta: p, callar: estado.dice != nil) }
            } else if estado.aviso == nil, estado.dice == nil, let d = estado.dia {
                Text(d)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
            if caducada {
                Text("Sin noticias del PC: abre Lilac en el iPhone para ponerme al día.")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
    }
}

/// (30/12/2026) Mis subtítulos con «Callar» (si hablo y no hay pregunta: con pregunta, «Callar» va junto a «Sí» y «No»).
struct HablaIsla: View {
    let estado: AtributosLilac.ContentState
    var caducada = false

    var body: some View {
        if estado.pregunta == nil, !caducada, let d = estado.dice {
            HStack(alignment: .center, spacing: 8) {
                SubtitulosIsla(texto: d)
                Spacer(minLength: 0)
                BotonCallar()
            }
        }
    }
}

/// En la pantalla bloqueada y en StandBy.
struct VistaBloqueoLilac: View {
    let estado: AtributosLilac.ContentState
    var caducada = false

    /// ¿Con la franja? (Con figurita y sin pregunta: con pregunta no cabe todo en la pantalla bloqueada.)
    private var conFranja: Bool { estado.sprite != nil && estado.pregunta == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if estado.sprite == nil {
                    OrbeIsla(modo: caducada ? "sin" : estado.modo, aviso: estado.pregunta != nil, cara: estado.caraMini)
                        .frame(width: 42, height: 42)
                } else if conFranja {
                    SimboloModoIsla(estado: estado, lado: 34)
                } else {
                    FiguraIsla(estado: estado, lado: 42, aviso: estado.pregunta != nil, fondo: true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Lilac").font(.headline).foregroundStyle(.white)
                        LineaModo(estado: estado).foregroundStyle(.white.opacity(0.9))
                    }
                    if !estado.titulo.isEmpty {
                        Text(estado.titulo)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if estado.pendientes > 0 { InsigniaPendientes(n: estado.pendientes) }
                BotonAbrirHilo(estado: estado)
            }
            if conFranja {
                FranjaIsla(estado: estado, alto: estado.dice == nil ? 36 : 30, escenario: true)
            } else if estado.sprite == nil, estado.activa, estado.pregunta == nil {
                SueloIsla(estado: estado)
            }
            HablaIsla(estado: estado, caducada: caducada)
            PieIsla(estado: estado, caducada: caducada, compacto: estado.sprite != nil)
        }
        .padding(estado.sprite == nil ? 14 : 12)
    }
}

// MARK: La isla dinámica, por partes (las monta Actividad/ActividadLilac.swift; la vista previa de la app, también).

struct IslaIzquierda: View {
    let estado: AtributosLilac.ContentState
    var body: some View {
        Group {
            if estado.sprite == nil {
                OrbeIsla(modo: estado.modo, aviso: estado.pregunta != nil, cara: estado.caraMini)
                    .frame(width: 42, height: 42)
            } else if estado.pregunta == nil {
                // (Yo voy abajo, en la franja; aquí, lo que hago.)
                SimboloModoIsla(estado: estado, lado: 36)
            } else {
                // (Con pregunta no hay franja: aquí, yo, quieta.)
                FiguraIsla(estado: estado, lado: 42, aviso: true)
            }
        }
        .padding(.leading, 2)
    }
}

struct IslaCentro: View {
    let estado: AtributosLilac.ContentState
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            LineaModo(estado: estado, fuente: .headline).foregroundStyle(.white)
            Text(estado.titulo.isEmpty ? "Lilac" : estado.titulo)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct IslaDerecha: View {
    let estado: AtributosLilac.ContentState
    var body: some View {
        HStack(spacing: 4) {
            if estado.pendientes > 0 {
                InsigniaPendientes(n: estado.pendientes)
            } else if estado.sprite == nil {
                Image(systemName: estado.simbolo)
                    .foregroundStyle(ColoresIsla.de(estado.modo))
            }
            // (30/12/2026) «Abrir hilo».
            BotonAbrirHilo(estado: estado)
        }
    }
}

struct IslaAbajo: View {
    let estado: AtributosLilac.ContentState
    var caducada = false
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if estado.sprite != nil, estado.pregunta == nil {
                FranjaIsla(estado: estado, alto: estado.dice == nil ? 38 : 32)
            } else if estado.sprite == nil, estado.activa, estado.pregunta == nil {
                SueloIsla(estado: estado)
            }
            HablaIsla(estado: estado, caducada: caducada)
            PieIsla(estado: estado, caducada: caducada, compacto: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 2)
        // (30/12/2026) Algo de margen a los lados y abajo: la esquina redondeada de la isla desplegada cortaba la primera
        // letra de la última línea (se vio en la captura de la isla de verdad).
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
    }
}

/// (30/12/2026) Yo en la isla compacta: mi figurita, un poco más allá o más acá dentro de mi lado (según x).
struct FiguraCompacta: View {
    let estado: AtributosLilac.ContentState
    /// A la derecha de la cámara (cuando la he cruzado).
    var derecha = false

    var body: some View {
        FiguraIsla(estado: estado, lado: 30)
            .offset(x: 12 * CGFloat(estado.posLado))
            .frame(width: 42, height: 30, alignment: .leading)
            .animation(AnimacionIsla.paso, value: estado.posX)
            .transition(.move(edge: derecha ? Edge.leading : Edge.trailing).combined(with: .opacity))
    }
}

/// Lo que va al otro lado de la isla compacta: mi pregunta, el contador de trabajo o lo que hago.
struct InfoCompacta: View {
    let estado: AtributosLilac.ContentState
    var body: some View {
        if estado.pregunta != nil {
            Image(systemName: "questionmark.bubble.fill").foregroundStyle(.orange)
        } else if estado.activa {
            Text(estado.desde, style: .timer)
                .monospacedDigit()
                .font(.caption2)
                .foregroundStyle(ColoresIsla.lilaClaro)
                .frame(maxWidth: 44)
        } else if estado.dice != nil {
            Image(systemName: "waveform").foregroundStyle(ColoresIsla.lilaClaro)
        } else {
            Image(systemName: estado.simbolo).foregroundStyle(ColoresIsla.de(estado.modo))
        }
    }
}

struct IslaCompactaIzquierda: View {
    let estado: AtributosLilac.ContentState
    var body: some View {
        Group {
            if estado.sprite == nil {
                OrbeIsla(modo: estado.modo, cara: estado.caraMini).frame(width: 22, height: 22)
            } else if estado.porLaDerecha {
                InfoCompacta(estado: estado).transition(.opacity)
            } else {
                FiguraCompacta(estado: estado)
            }
        }
        .animation(AnimacionIsla.cruce, value: estado.porLaDerecha)
    }
}

struct IslaCompactaDerecha: View {
    let estado: AtributosLilac.ContentState
    var body: some View {
        Group {
            if estado.porLaDerecha {
                FiguraCompacta(estado: estado, derecha: true)
            } else {
                InfoCompacta(estado: estado).transition(.opacity)
            }
        }
        .animation(AnimacionIsla.cruce, value: estado.porLaDerecha)
    }
}

struct IslaMinima: View {
    let estado: AtributosLilac.ContentState
    var body: some View {
        if estado.sprite != nil {
            FiguraIsla(estado: estado, lado: 22, aviso: estado.pregunta != nil)
        } else {
            OrbeIsla(modo: estado.modo, aviso: estado.pregunta != nil, cara: estado.caraMini).frame(width: 22, height: 22)
        }
    }
}
