// El estilo de la app del iPhone (29/12/2026, Marcos: «la propia app hay que modernizarla; el interface es feísimo y
// básico»; eligió el diseño A): siempre oscuro, casi negro con un toque violeta; tarjetas con esquinas grandes, letra
// redondeada, mi lila de siempre y el ámbar para mis preguntas. Aquí, los colores y las piezas que usan las tres
// pestañas (Inicio, Hilos y Reloj): tarjetas, botones, cabeceras, estados vacíos, yo en pequeño y los avisos de arriba.
import SwiftUI
import UIKit

enum Tema {
    static let fondo = Color(hex: 0x0D0B14)
    static let tarjeta = Color(hex: 0x16121F)
    static let tarjeta2 = Color(hex: 0x1B1630)
    static let borde = Color.white.opacity(0.07)
    static let lila = Color(hex: 0x7F77DD)
    static let lilaOscuro = Color(hex: 0x6058C8)
    static let lilaClaro = Color(hex: 0xCECBF6)
    static let texto = Color(hex: 0xECEAF7)
    static let secundario = Color(hex: 0x8E89AE)
    static let ambar = Color(hex: 0xEF9F27)
    static let ambarFondo = Color(hex: 0x2A1D10)
    static let ambarTitulo = Color(hex: 0xFAC775)
    static let verde = Color(hex: 0x1D9E75)
    static let verdeClaro = Color(hex: 0x5DCAA5)
    static let rojo = Color(hex: 0xE2625F)
    /// Las burbujas de los hilos: las mías, en violeta; las tuyas, en gris oscuro.
    static let burbujaMia = Color(hex: 0x3C3489)
    static let burbujaTuya = Color(hex: 0x26232F)

    static func letra(_ estilo: Font.TextStyle, _ peso: Font.Weight = .regular) -> Font {
        .system(estilo, design: .rounded).weight(peso)
    }

    static let muelle = Animation.spring(response: 0.42, dampingFraction: 0.86)

    /// La barra de abajo, oscura y con mi lila (en iOS 26 la deja el sistema: es de cristal).
    @MainActor
    static func prepararBarra() {
        if #available(iOS 26.0, *) { return }
        let a = UITabBarAppearance()
        a.configureWithDefaultBackground()
        a.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
        a.backgroundColor = UIColor(Tema.fondo).withAlphaComponent(0.78)
        a.shadowColor = UIColor.white.withAlphaComponent(0.06)
        let item = UITabBarItemAppearance()
        item.normal.iconColor = UIColor(Tema.secundario)
        item.normal.titleTextAttributes = [.foregroundColor: UIColor(Tema.secundario)]
        item.normal.badgeBackgroundColor = UIColor(Tema.ambar)
        item.selected.iconColor = UIColor(Tema.lilaClaro)
        item.selected.titleTextAttributes = [.foregroundColor: UIColor(Tema.lilaClaro)]
        a.stackedLayoutAppearance = item
        a.inlineLayoutAppearance = item
        a.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = a
        UITabBar.appearance().scrollEdgeAppearance = a
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

extension View {
    /// Una tarjeta: su fondo, esquinas grandes y un borde muy fino.
    func tarjeta(_ color: Color = Tema.tarjeta, radio: CGFloat = 22, borde: Color = Tema.borde) -> some View {
        background(RoundedRectangle(cornerRadius: radio, style: .continuous).fill(color))
            .overlay(RoundedRectangle(cornerRadius: radio, style: .continuous).strokeBorder(borde, lineWidth: 1))
    }

    /// Cristal: el Liquid Glass de iOS 26 y, antes, un material translúcido.
    @ViewBuilder
    func cristal<S: Shape>(_ forma: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: forma)
        } else {
            background(.ultraThinMaterial, in: forma)
                .overlay(forma.stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
        #else
        background(.ultraThinMaterial, in: forma)
            .overlay(forma.stroke(Color.white.opacity(0.08), lineWidth: 1))
        #endif
    }
}

/// Un botón que se hunde un poco al tocarlo.
struct EstiloPulsar: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Una fila de lista: se ilumina un poco al tocarla.
struct EstiloFila: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.white.opacity(0.05) : Color.clear)
            .contentShape(Rectangle())
    }
}

/// Uno de los tres botones grandes de Inicio (icono arriba, nombre debajo).
struct BotonGrande: View {
    let titulo: String
    let icono: String
    var principal = false
    let accion: () -> Void
    @State private var toques = 0

    init(titulo: String, icono: String, principal: Bool = false, accion: @escaping () -> Void) {
        self.titulo = titulo
        self.icono = icono
        self.principal = principal
        self.accion = accion
    }

    var body: some View {
        Button {
            toques += 1
            accion()
        } label: {
            VStack(spacing: 8) {
                Image(systemName: icono)
                    .font(.system(size: 22, weight: .semibold))
                    .symbolEffect(.bounce, value: toques)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(height: 26)
                Text(titulo)
                    .font(Tema.letra(.subheadline, .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(principal ? Color.white : Tema.lilaClaro)
            .frame(maxWidth: .infinity, minHeight: 80)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(principal ? AnyShapeStyle(LinearGradient(colors: [Tema.lila, Tema.lilaOscuro], startPoint: .top, endPoint: .bottom))
                                    : AnyShapeStyle(Tema.tarjeta2))
            }
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(principal ? Color.white.opacity(0.2) : Tema.borde, lineWidth: 1))
            .shadow(color: principal ? Tema.lila.opacity(0.35) : .clear, radius: 14, y: 6)
        }
        .buttonStyle(EstiloPulsar())
        .sensoryFeedback(.impact(weight: .light), trigger: toques)
    }
}

/// El título de una pestaña, grande, con algo a la derecha (yo en pequeño).
struct CabeceraPestana<Derecha: View>: View {
    let titulo: String
    var subtitulo: String?
    @ViewBuilder var derecha: Derecha

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(Tema.texto)
                if let s = subtitulo, !s.isEmpty {
                    Text(s)
                        .font(Tema.letra(.subheadline))
                        .foregroundStyle(Tema.secundario)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            derecha
        }
    }
}

/// El nombre de un apartado, pequeño y en mayúsculas.
struct TituloApartado: View {
    let texto: String
    var icono: String?
    var color: Color = Tema.secundario

    var body: some View {
        HStack(spacing: 6) {
            if let icono { Image(systemName: icono) }
            Text(texto.uppercased())
        }
        .font(Tema.letra(.caption, .bold))
        .tracking(0.8)
        .foregroundStyle(color)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }
}

/// Cuando no hay nada que enseñar: un icono en su círculo, una frase y, si toca, un botón.
struct EstadoVacio: View {
    let icono: String
    let titulo: String
    var texto: String?
    var boton: String?
    var accion: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icono)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Tema.lilaClaro)
                .frame(width: 64, height: 64)
                .background(Circle().fill(Tema.lila.opacity(0.15)))
                .padding(.bottom, 4)
            Text(titulo)
                .font(Tema.letra(.headline, .semibold))
                .foregroundStyle(Tema.texto)
                .multilineTextAlignment(.center)
            if let texto {
                Text(texto)
                    .font(Tema.letra(.subheadline))
                    .foregroundStyle(Tema.secundario)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let boton, let accion {
                Button(action: accion) {
                    Text(boton)
                        .font(Tema.letra(.subheadline, .semibold))
                        .foregroundStyle(Tema.lilaClaro)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Tema.lila.opacity(0.18)))
                }
                .buttonStyle(EstiloPulsar())
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .padding(.horizontal, 20)
    }
}

/// El punto ámbar de «te pregunto algo».
struct PuntoAmbar: View {
    var tamano: CGFloat = 9

    var body: some View {
        Circle()
            .fill(Tema.ambar)
            .frame(width: tamano, height: tamano)
            .shadow(color: Tema.ambar.opacity(0.8), radius: 4)
    }
}

/// El icono de lo que hago en un chat, en su cuadrado de color.
struct IconoModo: View {
    let modo: String?
    var tamano: CGFloat = 38

    var body: some View {
        let c = TextosHilos.color(modo)
        Image(systemName: TextosHilos.icono(modo))
            .font(.system(size: tamano * 0.42, weight: .semibold))
            .foregroundStyle(c)
            .symbolEffect(.pulse, isActive: TextosHilos.vivo(modo))
            .frame(width: tamano, height: tamano)
            .background(RoundedRectangle(cornerRadius: tamano * 0.32, style: .continuous).fill(c.opacity(0.16)))
    }
}

/// Yo, en pequeño (en la cabecera de Hilos y de Reloj): la misma capa de la ventana flotante, que así sigue en
/// pantalla y puede salir sola al salir de la app desde cualquier pestaña. Con un punto del color de lo que hago.
struct MiniYo: View {
    @ObservedObject private var vigia = VigiaMovil.shared
    var ancho: CGFloat = 42

    init(ancho: CGFloat = 42) { self.ancho = ancho }

    var body: some View {
        CapaFlotante()
            .frame(width: ancho, height: ancho * 4 / 3)
            .clipShape(RoundedRectangle(cornerRadius: ancho * 0.3, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: ancho * 0.3, style: .continuous).strokeBorder(Tema.lila.opacity(0.55), lineWidth: 1))
            .overlay(alignment: .bottomTrailing) {
                Circle()
                    .fill(vigia.estado == nil ? Tema.secundario : Lilac.activa(vigia.estado) ? Tema.lilaClaro : Tema.verde)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(Tema.fondo, lineWidth: 2))
                    .offset(x: 3, y: 3)
            }
            .accessibilityLabel(Lilac.frase(vigia.estado))
    }
}

/// Los avisos que salen arriba un momento («Enviado a…», «Me pongo…»).
@MainActor
final class AvisosApp: ObservableObject {
    static let shared = AvisosApp()

    struct Aviso: Equatable, Identifiable {
        let id = UUID()
        let texto: String
        let icono: String
        let color: Color
    }

    @Published private(set) var actual: Aviso?
    private var tarea: Task<Void, Never>?

    func mostrar(_ texto: String, icono: String = "checkmark.circle.fill", color: Color = Tema.verdeClaro, segundos: Double = 3) {
        tarea?.cancel()
        withAnimation(Tema.muelle) { actual = Aviso(texto: texto, icono: icono, color: color) }
        tarea = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(segundos * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.actual = nil }
        }
    }
}

struct VistaAviso: View {
    let aviso: AvisosApp.Aviso

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: aviso.icono)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(aviso.color)
            Text(aviso.texto)
                .font(Tema.letra(.subheadline, .semibold))
                .foregroundStyle(Tema.texto)
                .lineLimit(2)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .cristal(Capsule())
        .shadow(color: .black.opacity(0.4), radius: 16, y: 6)
        .padding(.horizontal, 24)
    }
}
