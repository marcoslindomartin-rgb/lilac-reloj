// Mis widgets del iPhone (29/12/2026), en la misma extensión que la Live Activity:
//   · «Lilac» en la pantalla de inicio (pequeño y mediano; también en StandBy);
//   · «Lilac» en la pantalla bloqueada (circular, rectangular y en línea);
//   · (iOS 18) el botón «Lilac» del centro de control, que me abre en la ventana flotante.
// Lo que enseñan lo deja la app en el grupo de apps (DatosWidget) y es ella quien avisa de recargar; aquí solo se lee
// y se reparte en entradas (las de «hace rato» y medianoche van solas, sin gastar recargas). Se dibuja con
// iOS/Compartido/VistasWidget.swift. Al tocarlos: el hilo de mi pregunta o la lista de hilos.
import AppIntents
import SwiftUI
import WidgetKit

struct ProveedorLilac: TimelineProvider {
    func placeholder(in context: Context) -> EntradaLilac { .ejemplo }

    func getSnapshot(in context: Context, completion: @escaping (EntradaLilac) -> Void) {
        let d = DatosWidget.leer()
        // (En la galería, sin datos aún, el ejemplo: así se ve qué es.)
        completion(d == nil && context.isPreview ? .ejemplo : EntradaLilac(date: Date(), datos: d))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<EntradaLilac>) -> Void) {
        completion(Timeline(entries: EntradaLilac.linea(DatosWidget.leer(), desde: Date()), policy: .never))
    }
}

/// Lo que se pone en el widget de cada familia: la vista, su fondo y adónde lleva al tocarlo.
struct VistaWidgetEnSitio: View {
    @Environment(\.widgetFamily) private var familia
    let entrada: EntradaLilac

    var body: some View {
        switch familia {
        case .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge:
            VistaWidgetLilac(entrada: entrada, familia: familia)
                .containerBackground(for: .widget) { FondoWidget() }
                .widgetURL(entrada.datos?.enlace ?? DatosWidget.enlace(sid: nil))
        default:
            VistaWidgetLilac(entrada: entrada, familia: familia)
                .containerBackground(for: .widget) { Color.clear }
                .widgetURL(entrada.datos?.enlace ?? DatosWidget.enlace(sid: nil))
        }
    }
}

struct WidgetInicioLilac: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TiposWidget.inicio, provider: ProveedorLilac()) { e in
            VistaWidgetEnSitio(entrada: e)
        }
        .configurationDisplayName("Lilac")
        .description("Lo que hago en el PC y si te he preguntado algo.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct WidgetBloqueoLilac: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TiposWidget.bloqueo, provider: ProveedorLilac()) { e in
            VistaWidgetEnSitio(entrada: e)
        }
        .configurationDisplayName("Lilac")
        .description("Mi cara, lo que hago o mi pregunta, en la pantalla bloqueada.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// (iOS 18) El botón «Lilac» del centro de control (y de la pantalla bloqueada o el botón de acción): me abre con la
/// ventana flotante.
@available(iOS 18.0, *)
struct ControlLilac: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: TiposWidget.control) {
            ControlWidgetButton(action: AbrirFlotanteLilac()) {
                Label("Lilac", systemImage: "pip.enter")
            }
        }
        .displayName("Lilac")
        .description("Me abre en el iPhone, en la ventana flotante.")
    }
}
