// Capturas de mi Live Activity de verdad en el simulador (30/12/2026, la isla animada): el simulador no tiene dedo para
// mantener pulsada la isla ni botón para bloquear el iPhone, así que lo hace esta prueba de interfaz (XCUITest), solo en
// GitHub Actions (.github/workflows/compilar.yml), con el «PC» de prueba. Abre la app (que empieza la Live Activity), sale
// a la pantalla de inicio (la isla compacta), mantiene pulsada la isla (la desplegada) y, en la de andar, bloquea el
// iPhone (la pantalla bloqueada). Cada captura va al resultado de la prueba y, si se puede, a la carpeta CAPTURAS.
// No comprueba nada: si algo no sale, la captura lo dirá.
import XCTest

final class CapturasIsla: XCTestCase {
    private let entorno = ProcessInfo.processInfo.environment

    override func setUp() {
        continueAfterFailure = true
    }

    /// Con una pregunta mía y hablando (el «PC» lo pone antes de lanzar esta prueba).
    func testPregunta() {
        recorrido("11", bloquear: false)
    }

    /// Trabajando: ando por la isla (y al final, la pantalla bloqueada).
    func testAndando() {
        recorrido("10", bloquear: true)
    }

    private func recorrido(_ n: String, bloquear: Bool) {
        let app = XCUIApplication()
        if let d = entorno["DIRECCION"] { app.launchArguments += ["-direccionLilac", d] }
        app.launch()
        // (Que llegue el estado del «PC», se preparen mis figuritas y empiece la Live Activity.)
        sleep(9)
        guardar("\(n)a-app")
        XCUIDevice.shared.press(.home)
        sleep(3)
        guardar("\(n)b-compacta")
        sleep(2)
        guardar("\(n)b-compacta-2")
        // La isla, mantenida pulsada: arriba, en el centro.
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let isla = sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 30))
        isla.press(forDuration: 1.2)
        sleep(1)
        guardar("\(n)c-desplegada")
        sleep(2)
        guardar("\(n)c-desplegada-2")
        if bloquear {
            XCUIDevice.shared.press(.home)
            sleep(1)
            _ = XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
            sleep(3)
            guardar("\(n)d-bloqueo")
            sleep(2)
            guardar("\(n)d-bloqueo-2")
            // (Si la pantalla se ha apagado al bloquear, la despierto.)
            XCUIDevice.shared.press(.home)
            sleep(2)
            guardar("\(n)e-bloqueo-despierta")
        }
    }

    private func guardar(_ nombre: String) {
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = nombre
        a.lifetime = .keepAlways
        add(a)
        if let dir = entorno["CAPTURAS"] {
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(nombre + ".png"))
        }
    }
}
