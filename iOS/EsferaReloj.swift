// La complicación del reloj, desde el iPhone (29/12/2026): cuando cambian mis preguntas pendientes (o lo que hago,
// cada 15 min como mucho), se las paso al reloj con transferCurrentComplicationUserInfo, que despierta a su app aunque
// esté cerrada (Watch/Esfera.swift las recibe). Solo si mi complicación está en la esfera; watchOS da unas 50 al día.
import Foundation
import WatchConnectivity

enum EsferaReloj {
    private static var ultimasPreguntas = ""
    private static var ultimaFrase = ""
    private static var cuandoFrase = Date.distantPast

    static func avisar(_ e: EstadoLilac) {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated, s.isPaired, s.isWatchAppInstalled, s.isComplicationEnabled,
              s.remainingComplicationUserInfoTransfers > 0 else { return }
        let pregs = e.reloj?.preguntas ?? []
        let clave = "\(pregs.count)|\(pregs.first?.sid ?? "")|\(pregs.first?.texto ?? "")"
        let frase = Lilac.frase(e)
        let cambianPreguntas = clave != ultimasPreguntas
        let cambiaFrase = frase != ultimaFrase && Date().timeIntervalSince(cuandoFrase) > 900
        guard cambianPreguntas || cambiaFrase else { return }
        ultimasPreguntas = clave
        ultimaFrase = frase
        cuandoFrase = Date()
        s.transferCurrentComplicationUserInfo(["esfera": [
            "frase": frase,
            "preguntas": pregs.count,
            "pregunta": String((pregs.first?.texto ?? "").prefix(120)),
        ]])
    }
}
