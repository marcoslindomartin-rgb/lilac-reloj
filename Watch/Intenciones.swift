// Hablarme sin abrir la app (28/12/2026, Marcos «aplica todas»): «Oye Siri, habla con Lilac», o el botón de
// Acción del Ultra (Ajustes › Botón de Acción › Atajo › «Hablar con Lilac»). Siri pregunta qué me dices y lo
// lleva a tu chat como el micro de la app. Va directo a la dirección de Lilac guardada en el reloj; si no
// llega, lo dice (por el iPhone solo se puede con la app abierta).
import AppIntents
import Foundation

struct HablarConLilac: AppIntent {
    static var title: LocalizedStringResource = "Hablar con Lilac"
    static var description = IntentDescription("Dile algo a Lilac: le llega a tu chat como si lo dijeras en el PC.")
    static var openAppWhenRun = false

    @Parameter(title: "Qué le digo", requestValueDialog: IntentDialog("¿Qué le digo a Lilac?"))
    var texto: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let base = UserDefaults.standard.string(forKey: Lilac.claveDireccion) ?? ""
        guard !base.isEmpty else { return .result(dialog: "Primero manda la dirección de Lilac desde el iPhone.") }
        // (Por donde vaya la app: directo o, fuera de casa, por el iPhone; antes solo iba directo y fuera fallaba.)
        _ = base
        await Enlace.shared.dictar(texto)
        let r = await MainActor.run { Enlace.shared.dictado?.resultado }
        guard let r else { return .result(dialog: "No he podido llegar al PC.") }
        return .result(dialog: IntentDialog(stringLiteral: "Hecho: va a \(r.a ?? "tu chat")."))
    }
}

struct AtajosLilac: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: HablarConLilac(),
                    phrases: ["Habla con \(.applicationName)", "Dile algo a \(.applicationName)"],
                    shortTitle: "Hablar con Lilac",
                    systemImageName: "mic.fill")
    }
}
