// Cómo se me ve en la Live Activity: en la pantalla bloqueada (y en StandBy, que la agranda a toda la pantalla) y en
// la isla dinámica (compacta, mínima y desplegada). Mi cara es un orbe lila hecho aquí (sin fotos del avatar: la
// extensión no ve el almacén de la app sin grupo de apps, que la firma gratuita puede no dar). El color del orbe y el
// icono dicen lo que hago; si te he preguntado algo, un punto naranja y, abajo, la pregunta con «Sí» y «No».
// Las usan la extensión (Actividad/) y, en las pruebas, la app (para verlas en una captura).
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
            if aviso {
                Circle().fill(Color.orange)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.6), lineWidth: 1))
                    .frame(width: 9, height: 9)
                    .offset(x: 2, y: -2)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// «Sí» y «No» para una pregunta (o, si no se puede contestar desde aquí, por qué).
struct BotonesIsla: View {
    let pregunta: AtributosLilac.PreguntaIsla

    var body: some View {
        if pregunta.puedeResponder {
            HStack(spacing: 8) {
                boton("Sí", "checkmark", Color(red: 0.3, green: 0.68, blue: 0.45))
                boton("No", "xmark", Color(red: 0.55, green: 0.3, blue: 0.4))
            }
        } else {
            Text("Ese chat no está abierto en el PC: contéstame allí.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.6))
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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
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
                    .font(.callout)
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if !caducada { BotonesIsla(pregunta: p) }
            } else if estado.aviso == nil, let d = estado.dia {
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

/// En la pantalla bloqueada y en StandBy.
struct VistaBloqueoLilac: View {
    let estado: AtributosLilac.ContentState
    var caducada = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                OrbeIsla(modo: caducada ? "sin" : estado.modo, aviso: estado.pregunta != nil, cara: estado.caraMini)
                    .frame(width: 46, height: 46)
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
            }
            PieIsla(estado: estado, caducada: caducada)
        }
        .padding(14)
    }
}

// MARK: La isla dinámica, por partes (las monta Actividad/ActividadLilac.swift; la vista previa de la app, también).

struct IslaIzquierda: View {
    let estado: AtributosLilac.ContentState
    var body: some View {
        OrbeIsla(modo: estado.modo, aviso: estado.pregunta != nil, cara: estado.caraMini)
            .frame(width: 42, height: 42)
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
        if estado.pendientes > 0 {
            Text("\(estado.pendientes)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.black)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.orange, in: Capsule())
        } else {
            Image(systemName: estado.simbolo)
                .foregroundStyle(ColoresIsla.de(estado.modo))
        }
    }
}

struct IslaAbajo: View {
    let estado: AtributosLilac.ContentState
    var caducada = false
    var body: some View {
        PieIsla(estado: estado, caducada: caducada)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 2)
    }
}

struct IslaCompactaIzquierda: View {
    let estado: AtributosLilac.ContentState
    var body: some View {
        OrbeIsla(modo: estado.modo, cara: estado.caraMini).frame(width: 22, height: 22)
    }
}

struct IslaCompactaDerecha: View {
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
        } else {
            Image(systemName: estado.simbolo).foregroundStyle(ColoresIsla.de(estado.modo))
        }
    }
}

struct IslaMinima: View {
    let estado: AtributosLilac.ContentState
    var body: some View {
        OrbeIsla(modo: estado.modo, aviso: estado.pregunta != nil, cara: estado.caraMini).frame(width: 22, height: 22)
    }
}
