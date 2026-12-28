// Mi complicación en tu esfera, al día (29/12/2026, Marcos: «complicaciones con mi cara»): lo que hago, cuántas
// preguntas te tengo pendientes y la primera, en el grupo de apps, que la complicación lee. Se refresca:
//   · con la app abierta, con cada estado (las preguntas en cuanto cambian; la frase, cada 10 min como mucho:
//     watchOS da pocas recargas al día);
//   · con la app cerrada, en segundo plano cada ~15 min (lo que watchOS deje), pidiendo el estado a Lilac;
//   · y si el iPhone me manda la esfera (transferCurrentComplicationUserInfo), al llegar.
import Foundation
import WatchKit
import WidgetKit

enum Esfera {
    static let grupo = "group.com.lilac.reloj"
    private static var cuandoFrase = Date.distantPast

    /// Lo de ahora, del estado del PC.
    @MainActor
    static func actualizar(_ e: EstadoLilac?) {
        guard let e else { return }
        let pregs = e.reloj?.preguntas ?? []
        poner(frase: Lilac.frase(e), preguntas: pregs.count, pregunta: pregs.first?.texto ?? "")
    }

    /// Guarda y recarga la complicación si cambió algo que se vea.
    static func poner(frase: String, preguntas: Int, pregunta: String) {
        guard let d = UserDefaults(suiteName: grupo) else { return }
        let antesN = d.integer(forKey: "preguntas"), antesF = d.string(forKey: "frase") ?? "", antesP = d.string(forKey: "pregunta") ?? ""
        d.set(Date().timeIntervalSince1970, forKey: "cuando")
        var recarga = false
        if preguntas != antesN || pregunta != antesP {
            d.set(preguntas, forKey: "preguntas")
            d.set(String(pregunta.prefix(120)), forKey: "pregunta")
            recarga = true
        }
        if frase != antesF, Date().timeIntervalSince(cuandoFrase) > 600 || recarga {
            d.set(frase, forKey: "frase")
            cuandoFrase = Date()
            recarga = true
        }
        if recarga { WidgetCenter.shared.reloadTimelines(ofKind: "LilacCara") }
    }

    /// El siguiente refresco en segundo plano (watchOS decide cuándo, más o menos a esa hora).
    static func programar(_ minutos: Double = 15) {
        WKApplication.shared().scheduleBackgroundRefresh(withPreferredDate: Date().addingTimeInterval(minutos * 60), userInfo: nil) { _ in }
    }

    /// En segundo plano: pido el estado (con poco tiempo) y dejo la esfera al día.
    @MainActor
    static func refrescoEnFondo() async {
        CajaNegra.shared.apunta("esfera: refresco en segundo plano")
        await Enlace.shared.actualizar()
        actualizar(Enlace.shared.estado)
        programar()
        CajaNegra.shared.apunta("fondo")
    }
}
