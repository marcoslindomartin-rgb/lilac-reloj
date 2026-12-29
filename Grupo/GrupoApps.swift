// El grupo de apps de verdad (29/12/2026). WatchBridge (isideload), al firmar con una cuenta gratuita, añade el número
// del equipo al identificador de la app (com.lilac.reloj → com.lilac.reloj.ABCDE12345, y sus partes:
// …ABCDE12345.watchkitapp, …ABCDE12345.isla…) y llama al grupo «group.» + ese identificador. Con el nombre escrito a
// mano («group.com.lilac.reloj») no había grupo: la complicación y la isla sacaban el orbe y los widgets no tenían
// datos. Se saca del propio identificador; sin número de equipo, el de siempre.
import Foundation

enum GrupoApps {
    static let id: String = {
        let partes = (Bundle.main.bundleIdentifier ?? "").split(separator: ".")
        if partes.count >= 4, partes[0] == "com", partes[1] == "lilac", partes[2] == "reloj",
           partes[3].count == 10, partes[3].allSatisfy({ $0.isUppercase || $0.isNumber }) {
            return "group.com.lilac.reloj.\(partes[3])"
        }
        return "group.com.lilac.reloj"
    }()
}
