// «Sí» y «No» desde la isla dinámica o la pantalla bloqueada, sin abrir la app (iOS 17). Es un LiveActivityIntent:
// iOS lo ejecuta en el proceso de la app (la despierta en segundo plano si hace falta), así que tiene la dirección de
// Lilac sin grupo de apps. La respuesta va a ese chat y a ningún otro (POST /m/reloj/texto, como el reloj).
// Va en los dos targets: la extensión lo necesita para dibujar los botones; en ella no hace nada (ISLA_EXTENSION).
import AppIntents
import Foundation

struct ResponderLilac: LiveActivityIntent {
    static var title: LocalizedStringResource = "Contestar a Lilac"
    static var description = IntentDescription("Contesta «Sí» o «No» a una pregunta de Lilac sin abrir la app.")

    @Parameter(title: "Chat")
    var sid: String

    @Parameter(title: "Cuándo preguntó")
    var at: Double

    @Parameter(title: "Respuesta")
    var respuesta: String

    init() {}

    init(sid: String, at: Double, respuesta: String) {
        self.sid = sid
        self.at = at
        self.respuesta = respuesta
    }

    func perform() async throws -> some IntentResult {
        #if !ISLA_EXTENSION
        await ActividadMovil.shared.contestar(sid: sid, at: at, respuesta: respuesta)
        #endif
        return .result()
    }
}
