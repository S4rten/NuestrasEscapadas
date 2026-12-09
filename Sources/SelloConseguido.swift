import SwiftUI
import UIKit

// ============================================================================
// ¡SELLO CONSEGUIDO!
// Cuando termina una escapada, al abrir la app el sello cae sobre el papel con
// un golpe (vibración incluida) y una onda de tinta. Sale una vez en cada iPhone
// (se apunta en UserDefaults). En el Pasaporte se puede repetir manteniendo
// pulsado un sello › «Volver a sellar».
// ============================================================================

struct SelloAnimado: Identifiable {
    let id: String
    let sello: Sello
    let titulo: String
}

/// Qué escapadas ya enseñaron su sello en este iPhone.
enum RegistroSellos {
    static let clave = "sellosVistos"
    /// Solo se anima el sello de viajes acabados hace menos de esto (si abrís la app
    /// meses después, no salen de golpe todos los viajes atrasados).
    static let diasMaximos = 45

    static func leer() -> Set<String>? {
        (UserDefaults.standard.array(forKey: clave) as? [String]).map(Set.init)
    }

    static func guardar(_ vistos: Set<String>) {
        UserDefaults.standard.set(Array(vistos).sorted(), forKey: clave)
    }

    /// La primera vez: los viajes ya vividos cuentan como vistos, salvo los recién acabados
    /// (así, al instalar la actualización, sale el sello del último viaje y no el de todos).
    static func vistosIniciales(_ escapadas: [Escapada], hoy: Date = Date()) -> Set<String> {
        Set(escapadas.filter { $0.yaVivida && !reciente($0, hoy: hoy) }.map(\.id))
    }

    /// Los sellos que faltan por enseñar, del viaje que acabó antes al último.
    static func pendientes(_ escapadas: [Escapada], vistos: Set<String>, hoy: Date = Date()) -> [Escapada] {
        escapadas
            .filter { $0.yaVivida && !vistos.contains($0.id) && reciente($0, hoy: hoy) }
            .filter { CatalogoSellos.sello(para: $0) != nil }
            .sorted { $0.fechaFin < $1.fechaFin }
    }

    private static func reciente(_ e: Escapada, hoy: Date) -> Bool {
        let dias = Calendar.current.dateComponents([.day], from: e.fechaFin.inicioDelDia, to: hoy.inicioDelDia).day ?? 0
        return dias <= diasMaximos
    }
}

// MARK: - La animación

struct SelloConseguidoView: View {
    let sello: Sello
    let titulo: String
    let alCerrar: () -> Void

    @Environment(\.accessibilityReduceMotion) private var sinMovimiento
    @Environment(\.dynamicTypeSize) private var tamanoLetra

    /// Con la letra muy grande, el sello se encoge para que quepa todo.
    private var ladoSello: CGFloat { tamanoLetra.isAccessibilitySize ? 150 : 210 }

    @State private var visible = false      // velo y tarjeta
    @State private var sellado = false      // el sello ya está en el papel
    @State private var impacto = false      // aparece la onda de tinta…
    @State private var onda = false         // …y se abre hasta desaparecer
    @State private var golpe = false        // la tarjeta se hunde un poco
    @State private var textos = false
    @State private var cerrando = false

    var body: some View {
        ZStack {
            Color.black
                .opacity(visible ? 0.55 : 0)
                .ignoresSafeArea()
                .onTapGesture { if textos { cerrar() } }
                .accessibilityHidden(true)

            // En trozos (antetitulo, selloCayendo, textosSello): todo junto tarda mucho en compilar.
            VStack(spacing: 16) {
                antetitulo
                selloCayendo
                textosSello
                Button {
                    cerrar()
                } label: {
                    Text("¡Qué bonito!")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(EstiloBotonPrincipal())
                .opacity(textos ? 1 : 0)
            }
            .padding(24)
            .frame(maxWidth: 340)
            .background(
                RoundedRectangle(cornerRadius: Tema.radioTarjeta, style: .continuous)
                    .fill(PasaporteSellosView.papel)
                    .shadow(color: Color.black.opacity(0.25), radius: 24, x: 0, y: 12)
            )
            .offset(y: golpe ? 4 : 0)
            .scaleEffect(visible ? 1 : 0.92)
            .opacity(visible ? 1 : 0)
            // Papel claro siempre: la tinta del sello se lee igual en modo oscuro.
            .environment(\.colorScheme, .light)
            .padding(24)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Sello conseguido: \(titulo)")
            .accessibilityAddTraits(.isModal)
            // Con VoiceOver, el gesto de «atrás» (dos dedos en Z) también la cierra.
            .accessibilityAction(.escape) { cerrar() }
        }
        .task {
            await animar()
            let aviso: String = "¡Sello conseguido! \(titulo). Ya está en vuestro pasaporte."
            AccessibilityNotification.Announcement(aviso).post()
        }
    }

    private var antetitulo: some View {
        Text("¡SELLO CONSEGUIDO!")
            .font(.system(.subheadline, design: .serif, weight: .heavy))
            .tracking(2.4)
            .foregroundStyle(Tema.coral)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .opacity(textos ? 1 : 0)
            .accessibilityHidden(true)   // ya lo dice el aviso de VoiceOver
    }

    private var selloCayendo: some View {
        ZStack {
            if impacto {
                Circle()
                    .stroke(sello.tinta.color.opacity(0.35), lineWidth: 12)
                    .frame(width: ladoSello * 0.8, height: ladoSello * 0.8)
                    .scaleEffect(onda ? 1.5 : 0.75)
                    .opacity(onda ? 0 : 0.9)
                    .accessibilityHidden(true)
            }
            VistaSello(sello: sello, lado: ladoSello)
                .scaleEffect(sellado ? 1 : 2.4)
                .rotationEffect(.degrees(sellado ? 0 : -20))
                .opacity(sellado ? 1 : 0)
        }
        .frame(width: ladoSello + 10, height: ladoSello + 10)
    }

    private var textosSello: some View {
        VStack(spacing: 4) {
            Text(titulo)
                .font(.titular(.title2))
                .foregroundStyle(Tema.tinta)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Text("Ya está en vuestro pasaporte")
                .font(.subheadline)
                .foregroundStyle(Tema.tintaSuave)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .opacity(textos ? 1 : 0)
        .offset(y: textos ? 0 : 8)
    }

    private func animar() async {
        if sinMovimiento {
            withAnimation(.easeOut(duration: 0.25)) {
                visible = true; sellado = true; textos = true
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            return
        }
        withAnimation(.easeOut(duration: 0.25)) { visible = true }
        try? await Task.sleep(for: .milliseconds(380))

        // El sello baja desde «encima» del papel…
        withAnimation(.spring(response: 0.3, dampingFraction: 0.68)) { sellado = true }
        try? await Task.sleep(for: .milliseconds(170))

        // …y golpea: vibración, onda de tinta y la tarjeta se hunde un instante.
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        impacto = true
        withAnimation(.easeOut(duration: 0.08)) { golpe = true }
        withAnimation(.easeOut(duration: 0.75)) { onda = true }
        try? await Task.sleep(for: .milliseconds(90))
        withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { golpe = false }

        try? await Task.sleep(for: .milliseconds(220))
        withAnimation(.easeOut(duration: 0.4)) { textos = true }
    }

    private func cerrar() {
        guard !cerrando else { return }
        cerrando = true
        withAnimation(.easeIn(duration: 0.2)) {
            visible = false
            textos = false
            sellado = false
        }
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            alCerrar()
        }
    }
}

// MARK: - El aviso automático (va en la pantalla principal)

struct AvisoSelloConseguido: ViewModifier {
    @Environment(Almacen.self) var almacen
    @Environment(\.scenePhase) private var fase
    @State private var mostrando: SelloAnimado? = nil

    /// Cambia cuando hay datos nuevos o un viaje pasa a «ya vivido».
    private var revision: String {
        // En una empresa no hay sellos (Empresa.swift).
        guard almacen.escapadasCargadas, almacen.capacidades.sello else { return "" }
        return almacen.escapadas.filter(\.yaVivida).map(\.id).sorted().joined(separator: ",")
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: revision, initial: true) { revisar() }
            .onChange(of: fase) { _, nueva in
                if nueva == .active { revisar() }
            }
            .fullScreenCover(item: $mostrando) { s in
                SelloConseguidoView(sello: s.sello, titulo: s.titulo) {
                    sinAnimacion { mostrando = nil }
                    // Si acabaron dos viajes, el siguiente sale después.
                    Task {
                        try? await Task.sleep(for: .milliseconds(600))
                        revisar()
                    }
                }
                .presentationBackground(.clear)
            }
    }

    private func revisar() {
        guard almacen.escapadasCargadas, almacen.capacidades.sello, mostrando == nil else { return }
        var vistos: Set<String>
        if let guardados = RegistroSellos.leer() {
            vistos = guardados
        } else {
            vistos = RegistroSellos.vistosIniciales(almacen.escapadas)
            RegistroSellos.guardar(vistos)
        }
        guard let e = RegistroSellos.pendientes(almacen.escapadas, vistos: vistos).first,
              let sello = CatalogoSellos.sello(para: e) else { return }
        // Se apunta ya: aunque se cierre la app a medias, no vuelve a salir.
        vistos.insert(e.id)
        RegistroSellos.guardar(vistos)
        sinAnimacion {
            mostrando = SelloAnimado(id: e.id, sello: sello, titulo: e.titulo.recortado.isEmpty ? sello.titulo : e.titulo)
        }
    }
}

extension View {
    func avisoSelloConseguido() -> some View { modifier(AvisoSelloConseguido()) }
}
