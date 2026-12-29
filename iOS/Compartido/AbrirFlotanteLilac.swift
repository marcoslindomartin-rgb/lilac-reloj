// Abrirme en el iPhone con la ventana flotante (29/12/2026): lo que hace el botón «Lilac» del centro de control
// (iOS 18, Actividad/WidgetsLilac.swift) y, de paso, una acción de Atajos («Abrir Lilac flotante»), que se puede poner
// en el botón de acción. Abre la app (openAppWhenRun) y en ella hace lo mismo que lilacreloj://flotante: la ventana
// flotante en cuanto se pueda (PeticionFlotante, en iOS/WidgetsMovil.swift).
// Va en los dos targets: la extensión lo necesita para el control. Si iOS lo ejecutara en la extensión y no en la app,
// queda la petición en el grupo de apps y la app la recoge al abrirse.
import AppIntents
import Foundation

struct AbrirFlotanteLilac: AppIntent {
    static var title: LocalizedStringResource = "Abrir Lilac flotante"
    static var description = IntentDescription("Abre Lilac en el iPhone y su ventana flotante.")
    static var openAppWhenRun: Bool = true

    /// (La petición en el grupo de apps: cuándo, en segundos desde 1970.)
    static let clavePedido = "flotantePedido"

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if ISLA_EXTENSION
        DatosWidget.almacen?.set(Date().timeIntervalSince1970, forKey: AbrirFlotanteLilac.clavePedido)
        #else
        PeticionFlotante.shared.pedir()
        #endif
        return .result()
    }
}
