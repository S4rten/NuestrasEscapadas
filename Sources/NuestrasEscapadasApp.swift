import SwiftUI
import FirebaseCore
import FirebaseFirestore

@main
struct NuestrasEscapadasApp: App {
    @StateObject private var sesion = Sesion()
    // @Observable: cada pantalla se redibuja solo con lo que usa del almacén.
    @State private var almacen: Almacen
    @StateObject private var divisas = ServicioDivisas()
    private let firebaseListo: Bool

    init() {
        // Estilo «revista de viajes» (Tema.swift): títulos con letra de revista y pestañas en coral.
        Tema.configurarApariencia()
        if Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            if FirebaseApp.app() == nil {
                FirebaseApp.configure()
                // Copia local más grande (300 MB) para que viajes y fotos estén disponibles sin conexión.
                // Debe hacerse antes de usar Firestore por primera vez.
                let ajustes = Firestore.firestore().settings
                ajustes.cacheSettings = PersistentCacheSettings(sizeBytes: NSNumber(value: 300 * 1024 * 1024))
                Firestore.firestore().settings = ajustes
            }
            firebaseListo = true
        } else {
            firebaseListo = false
        }
        // Se crea una sola vez, al abrir la app (como antes con @StateObject).
        _almacen = State(initialValue: Almacen())
    }

    var body: some Scene {
        WindowGroup {
            RaizView(firebaseListo: firebaseListo)
                .environmentObject(sesion)
                .environment(almacen)
                .environmentObject(divisas)
        }
    }
}

/// Decide qué pantalla se ve: error de configuración, bienvenida o la app.
struct RaizView: View {
    @EnvironmentObject var sesion: Sesion
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var divisas: ServicioDivisas
    /// Enlaces que llegan desde el atajo «Guardar en Escapadas» (CompartirAtajo.swift).
    @ObservedObject private var enlaces = EnlaceCompartido.compartido
    /// Para abrir el anuario al tocar su aviso del 31 de diciembre.
    @ObservedObject private var avisos = Avisos.compartido
    let firebaseListo: Bool

    var body: some View {
        Group {
            if !firebaseListo {
                ErrorConfiguracionView()
            } else if !sesion.estaConfigurada {
                BienvenidaView()
            } else {
                InicioView()
                    .task(id: sesion.codigo) {
                        await almacen.conectar(codigo: sesion.codigo, miId: sesion.miId, miNombre: sesion.miNombre)
                    }
                    .task {
                        await divisas.actualizarSiHaceFalta()
                    }
                    // Avisos del iPhone: se reprograman (1,5 s después) cada vez que cambia algo.
                    .task(id: "\(sesion.miId)|\(almacen.firmaAvisos)") {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        if Task.isCancelled || !almacen.escapadasCargadas { return }
                        await Avisos.compartido.reprogramar(almacen: almacen, miId: sesion.miId)
                        // Si el otro ha cambiado un plan que tenías en el calendario, se actualiza.
                        await Calendario.sincronizar(almacen.planes)
                    }
                    // Copia automática semanal (CopiaAutomatica.swift), cuando ya han llegado los datos.
                    .task(id: almacen.escapadasCargadas) {
                        guard almacen.escapadasCargadas else { return }
                        // Espera (como mucho 30 s) a que lleguen todas las colecciones.
                        var esperas = 0
                        while !almacen.todoCargado && esperas < 30 && !Task.isCancelled {
                            try? await Task.sleep(nanoseconds: 1_000_000_000)
                            esperas += 1
                        }
                        if Task.isCancelled || !almacen.todoCargado { return }
                        await CopiaAutomatica.hacerSiToca(almacen: almacen, codigo: sesion.codigo)
                    }
                    // Compartido desde TikTok, Instagram o Maps con el atajo (CompartirAtajo.swift).
                    .sheet(item: $enlaces.pendiente) { t in
                        GuardarEnlaceCompartidoView(texto: t.texto)
                    }
                    // «Ya está vuestro año en escapadas» (aviso del 31 de diciembre, Avisos.swift).
                    .sheet(isPresented: $avisos.abrirAnuario) {
                        NavigationStack {
                            AnoEnEscapadasView()
                                .toolbar {
                                    ToolbarItem(placement: .confirmationAction) {
                                        Button("Listo") { avisos.abrirAnuario = false }
                                    }
                                }
                        }
                    }
            }
        }
        // Botones, interruptores y enlaces en el coral de la marca (además del AccentColor).
        .tint(Tema.coral)
        .onAppear {
            // Que los avisos también se vean con la app abierta.
            Avisos.compartido.configurar()
        }
    }
}

struct ErrorConfiguracionView: View {
    var body: some View {
        ContentUnavailableView {
            Label("Falta la configuración de Firebase", systemImage: "exclamationmark.triangle.fill")
        } description: {
            Text("No se encuentra GoogleService-Info.plist dentro de la app. Súbelo a la raíz del repositorio de GitHub y vuelve a compilar.")
        }
        .padding()
    }
}
