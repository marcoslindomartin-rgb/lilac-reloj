// «Callar» desde la isla dinámica o la pantalla bloqueada, sin abrir la app (30/12/2026, Marcos eligió «botones en la
// isla»). Como «Sí» y «No» (ResponderLilac), es un LiveActivityIntent: iOS lo ejecuta en el proceso de la app (la
// despierta en segundo plano si hace falta), que tiene la dirección de Lilac. Me calla en el PC (POST /m/reloj/callar)
// y la isla deja de enseñar mis subtítulos. No sale en Atajos ni en Siri (isDiscoverable = false).
// Va en los dos targets: la extensión lo necesita para dibujar el botón; en ella no hace nada (ISLA_EXTENSION).
import AppIntents
import Foundation

struct CallarLilac: LiveActivityIntent {
    static var title: LocalizedStringResource = "Callar a Lilac"
    static var description = IntentDescription("Hace que Lilac deje de hablar, sin abrir la app.")
    static var isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        #if !ISLA_EXTENSION
        await ActividadMovil.shared.callar()
        #endif
        return .result()
    }
}
