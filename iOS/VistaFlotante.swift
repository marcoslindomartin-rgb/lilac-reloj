// Arriba en la app del iPhone (28/12/2026): yo en 3D en pequeño (la misma capa que sale a la ventana flotante: tiene
// que verse en la app para que iOS la deje flotar), el botón «Flotante», si salgo sola al salir de la app y si quieres
// la isla dinámica. Y, para las pruebas del simulador, una vista previa de la Live Activity (como se ve en la pantalla
// bloqueada y en la isla desplegada).
import AVFoundation
import SwiftUI
import UIKit

/// La capa de la ventana flotante, dentro de la app.
struct CapaFlotante: UIViewRepresentable {
    final class Vista: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            Flotante.shared.capa.frame = bounds
            CATransaction.commit()
        }
    }

    func makeUIView(context: Context) -> Vista {
        let v = Vista()
        v.backgroundColor = .black
        v.layer.addSublayer(Flotante.shared.capa)
        return v
    }

    func updateUIView(_ uiView: Vista, context: Context) {
        if Flotante.shared.capa.superlayer !== uiView.layer { uiView.layer.addSublayer(Flotante.shared.capa) }
        uiView.setNeedsLayout()
    }
}

struct TarjetaFlotante: View {
    @ObservedObject private var flotante = Flotante.shared
    @ObservedObject private var vigia = VigiaMovil.shared
    @ObservedObject private var actividad = ActividadMovil.shared
    @AppStorage(Flotante.claveAuto) private var auto = true
    @AppStorage(ActividadMovil.clave) private var isla = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            fila
            VStack(alignment: .leading, spacing: 2) {
                ForEach([flotante.modo, flotante.grabado, vigia.paquete, flotante.aviso, actividad.aviso].filter { !$0.isEmpty }, id: \.self) { t in
                    Text(t).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
        }
    }

    private var fila: some View {
        HStack(alignment: .top, spacing: 14) {
            CapaFlotante()
                .frame(width: 120, height: 160)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ColoresIsla.lila.opacity(0.5), lineWidth: 1))
            VStack(alignment: .leading, spacing: 8) {
                Text(Lilac.frase(vigia.estado))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Button {
                    flotante.alternar()
                } label: {
                    Label(flotante.activa ? "Quitar flotante" : "Flotante", systemImage: flotante.activa ? "pip.exit" : "pip.enter")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(ColoresIsla.lila)
                Toggle("Flotar al salir", isOn: $auto)
                    .font(.footnote)
                    .onChange(of: auto) { _, v in flotante.ponerAuto(v) }
                Toggle("En la isla", isOn: $isla)
                    .font(.footnote)
                    .onChange(of: isla) { _, v in if !v { Task { await actividad.terminar() } } }
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }
}

/// (Pruebas) La Live Activity como se ve en la pantalla bloqueada y en la isla desplegada, con un estado de ejemplo.
struct VistaPreviaIsla: View {
    let estado: AtributosLilac.ContentState

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.2, green: 0.25, blue: 0.45), Color(red: 0.45, green: 0.3, blue: 0.55)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 22) {
                Text("Vista previa (pruebas)").font(.caption).foregroundStyle(.white.opacity(0.7))
                // La isla desplegada.
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 10) {
                        IslaIzquierda(estado: estado)
                        IslaCentro(estado: estado)
                        IslaDerecha(estado: estado)
                    }
                    IslaAbajo(estado: estado)
                }
                .padding(16)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 40))
                .padding(.horizontal, 10)
                // La isla compacta.
                HStack {
                    IslaCompactaIzquierda(estado: estado)
                    Spacer()
                    IslaCompactaDerecha(estado: estado)
                }
                .padding(.horizontal, 10)
                .frame(width: 230, height: 36)
                .background(Color.black, in: Capsule())
                // La pantalla bloqueada.
                VistaBloqueoLilac(estado: estado)
                    .background(ColoresIsla.fondo.opacity(0.92), in: RoundedRectangle(cornerRadius: 22))
                    .padding(.horizontal, 12)
                Spacer()
            }
            .padding(.top, 20)
        }
    }

    static let ejemplo = AtributosLilac.ContentState(
        modo: "tool", titulo: "Repaso del plan", herramienta: "Bash", desde: Date().addingTimeInterval(-205),
        pregunta: AtributosLilac.PreguntaIsla(sid: "prueba", at: 1, chat: "Repaso del plan", texto: "¿Sigo con el siguiente paso del plan?", puedeResponder: true),
        pendientes: 1, tareas: 3, minutos: 95, aviso: nil)
}
