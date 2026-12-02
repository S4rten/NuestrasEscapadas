import SwiftUI
import UIKit
import CoreLocation
import GoogleMaps

// ============================================================================
// MAPA DEL DÍA CON GOOGLE MAPS (pestaña Plan)
// Con una clave de Google (Ajustes › Mapa de Google) el mapa del día se ve con
// Google Maps: los planes numerados en orden y unidos por una línea, como antes.
// Sin clave se sigue viendo el mapa de Apple, así que nada deja de funcionar.
//  · Los mapas dentro del iPhone no se cobran (son gratis y sin límite si no se
//    usa un «Map ID», y aquí no se usa), pero Google pide tener la facturación
//    activada en el proyecto de la clave.
//  · La clave va en el documento del espacio (como la de vuelos): sirve para los
//    dos iPhones y no está en el código.
// ============================================================================

@MainActor
enum MapasGoogle {
    /// Clave con la que se activó Google Maps. Google solo deja activarlo una vez
    /// cada vez que se abre la app.
    private static var claveActiva: String? = nil

    /// true si el mapa de Google se puede usar ya con esta clave (lo activa la primera vez).
    static func preparar(clave: String) -> Bool {
        let limpia = clave.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpia.isEmpty else { return false }
        if let activa = claveActiva { return activa == limpia }
        guard GMSServices.provideAPIKey(limpia) else { return false }
        claveActiva = limpia
        return true
    }

    /// Se ha cambiado la clave después de activar Google Maps: hay que cerrar y abrir la app.
    static func hayQueReabrir(clave: String) -> Bool {
        let limpia = clave.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let activa = claveActiva, !limpia.isEmpty else { return false }
        return activa != limpia
    }

    /// Clave con la que se activó Google Maps en esta apertura de la app (nil si aún no).
    static var claveEnUso: String? { claveActiva }
}

/// El mapa de Google con los planes del día. Solo se crea si `MapasGoogle.preparar` dio true.
struct MapaGoogleDia: UIViewRepresentable {
    let puntos: [PuntoDia]

    func makeUIView(context: Context) -> ContenedorMapaGoogle {
        ContenedorMapaGoogle()
    }

    func updateUIView(_ vista: ContenedorMapaGoogle, context: Context) {
        vista.mostrar(puntos)
    }
}

/// Contiene el mapa de Google y lo encuadra cuando ya sabe su tamaño.
final class ContenedorMapaGoogle: UIView {
    private let mapa: GMSMapView
    private var firma = ""                               // para no repintar si nada ha cambiado
    private var coordenadas: [CLLocationCoordinate2D] = []
    private var tamanoEncuadrado: CGSize = .zero

    override init(frame: CGRect) {
        mapa = GMSMapView(options: GMSMapViewOptions())
        super.init(frame: frame)
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        clipsToBounds = true
        mapa.frame = bounds
        mapa.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mapa.settings.rotateGestures = false
        mapa.settings.tiltGestures = false
        addSubview(mapa)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) no se usa")
    }

    /// Pone los puntos numerados y la línea que los une (solo si algo ha cambiado).
    func mostrar(_ puntos: [PuntoDia]) {
        let nueva = puntos.map {
            "\($0.id)|\($0.numero)|\($0.completada)|\($0.coordenada.latitude)|\($0.coordenada.longitude)|\($0.nombre)"
        }.joined(separator: ";")
        guard nueva != firma else { return }
        firma = nueva

        mapa.clear()
        let ruta = GMSMutablePath()
        for p in puntos {
            ruta.add(p.coordenada)
            let marcador = GMSMarker(position: p.coordenada)
            marcador.title = p.nombre                    // al tocarlo sale el nombre del plan
            marcador.icon = ContenedorMapaGoogle.icono(numero: p.numero, completada: p.completada)
            marcador.groundAnchor = CGPoint(x: 0.5, y: 0.5)
            marcador.map = mapa
        }
        if puntos.count > 1 {
            let linea = GMSPolyline(path: ruta)
            linea.strokeWidth = 3
            linea.strokeColor = UIColor(Color.accentColor).withAlphaComponent(0.7)
            linea.map = mapa
        }

        coordenadas = puntos.map { $0.coordenada }
        tamanoEncuadrado = .zero                         // otros puntos: hay que volver a encuadrar
        encuadrar()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        mapa.frame = bounds
        if bounds.size != tamanoEncuadrado { encuadrar() }
    }

    /// Encuadra todos los puntos (cuando el mapa ya tiene tamaño en pantalla).
    private func encuadrar() {
        guard bounds.width > 0, bounds.height > 0, let primera = coordenadas.first else { return }
        tamanoEncuadrado = bounds.size
        if coordenadas.count == 1 {
            mapa.camera = GMSCameraPosition(target: primera, zoom: 15)
        } else {
            var limites = GMSCoordinateBounds()
            for c in coordenadas { limites = limites.includingCoordinate(c) }
            mapa.moveCamera(GMSCameraUpdate.fit(limites, withPadding: 36))
        }
    }

    /// Círculo con el número del plan (verde si ya está hecho), como en el mapa de Apple.
    private static func icono(numero: Int, completada: Bool) -> UIImage {
        let lado: CGFloat = 28
        let relleno = completada ? UIColor.systemGreen : UIColor(Color.accentColor)
        return UIGraphicsImageRenderer(size: CGSize(width: lado, height: lado)).image { _ in
            let circulo = UIBezierPath(ovalIn: CGRect(x: 1.5, y: 1.5, width: lado - 3, height: lado - 3))
            relleno.setFill()
            circulo.fill()
            UIColor.white.setStroke()
            circulo.lineWidth = 2
            circulo.stroke()
            let texto = "\(numero)" as NSString
            let atributos: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 12, weight: .bold),
                .foregroundColor: UIColor.white
            ]
            let tamano = texto.size(withAttributes: atributos)
            texto.draw(at: CGPoint(x: (lado - tamano.width) / 2, y: (lado - tamano.height) / 2), withAttributes: atributos)
        }
    }
}

// ============================================================================
// AJUSTES › MAPA DE GOOGLE (dónde se pega la clave)
// ============================================================================

struct ClaveMapasView: View {
    @Environment(Almacen.self) var almacen

    @State private var clave = ""
    @State private var mensaje = ""

    var body: some View {
        Form {
            Section {
                Text("1. Abre Google Cloud con tu cuenta de Google y crea un proyecto nuevo (por ejemplo, «Escapadas mapas»). Mejor uno aparte del de Firebase: así Firebase sigue en el plan gratis.")
                Text("2. Activa la facturación en ese proyecto. Google pide una tarjeta, pero los mapas dentro del iPhone no se cobran: son gratis y sin límite.")
                Text("3. Activa «Maps SDK for iOS» en ese proyecto.")
                Text("4. En «Credenciales», crea una clave de API. En «Restricciones de aplicación» elige «Apps de iOS» y añade com.pareja.nuestrasescapadas. En «Restricciones de API» deja solo «Maps SDK for iOS».")
                Text("5. Copia la clave y pégala aquí.")
                if let url = URL(string: "https://console.cloud.google.com/google/maps-apis/start") {
                    Link(destination: url) {
                        Label("Abrir Google Cloud", systemImage: "safari")
                    }
                }
                if let url = URL(string: "https://console.cloud.google.com/apis/library/maps-ios-backend.googleapis.com") {
                    Link(destination: url) {
                        Label("Activar «Maps SDK for iOS»", systemImage: "map")
                    }
                }
            } header: {
                Text("Cómo conseguir la clave")
            } footer: {
                Text("Restringida así, la clave solo funciona en esta app y solo para enseñar mapas, que no se cobran. Para estar más tranquilos, en «Facturación › Presupuestos y alertas» podéis poner un aviso de 1 €.")
            }

            Section {
                SecureField("Pega aquí la clave", text: $clave)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Guardar") {
                    guardar()
                }
                .disabled(clave.recortado.isEmpty)

                if !mensaje.isEmpty {
                    Text(mensaje)
                        .font(.caption)
                        .foregroundStyle(Tema.salvia)
                }

                if !almacen.claveMapas.isEmpty {
                    Button(role: .destructive) {
                        almacen.guardarClaveMapas("")
                        clave = ""
                        mensaje = "Clave quitada: el mapa del día vuelve a ser el de Apple."
                    } label: {
                        Text("Quitar la clave")
                    }
                }
            } header: {
                Text("Tu clave")
            } footer: {
                Text("Se guarda en vuestro espacio, así sirve en los dos iPhones. Si el mapa sale gris, la clave no es válida o falta activar «Maps SDK for iOS».")
            }

            if !almacen.claveMapas.isEmpty {
                Section {
                    NavigationLink {
                        LicenciasGoogleMaps()
                    } label: {
                        Text("Licencias de Google Maps")
                    }
                }
            }

            // Para averiguar por qué el mapa sale gris (Diagnostico.swift).
            if !almacen.claveMapas.isEmpty {
                Section {
                    NavigationLink {
                        DiagnosticoView()
                    } label: {
                        Label("Diagnóstico", systemImage: "stethoscope")
                    }
                } footer: {
                    Text("Si el mapa sale gris, aquí se ve por qué.")
                }
            }
        }
        .fondoPapel()
        .navigationTitle("Mapa de Google")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if clave.isEmpty { clave = almacen.claveMapas }
        }
    }

    private func guardar() {
        almacen.guardarClaveMapas(clave)
        if MapasGoogle.hayQueReabrir(clave: clave) {
            mensaje = "✅ Clave guardada. Cierra y vuelve a abrir la app para usar la clave nueva."
        } else {
            mensaje = "✅ Clave guardada. El mapa del día del Plan ya sale con Google Maps."
        }
    }
}

/// Avisos legales de Google Maps (Google pide que se puedan ver dentro de la app).
struct LicenciasGoogleMaps: View {
    @Environment(Almacen.self) var almacen

    private var texto: String {
        // Primero se activa Google con la clave (solo se puede hacer una vez y antes que nada).
        _ = MapasGoogle.preparar(clave: almacen.claveMapas)
        return GMSServices.openSourceLicenseInfo()
    }

    var body: some View {
        ScrollView {
            Text(texto)
                .font(.caption2)
                .textSelection(.enabled)
                .padding()
        }
        .navigationTitle("Licencias de Google Maps")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Sección de Ajustes para ver el mapa del día con Google Maps.
struct SeccionClaveMapas: View {
    @Environment(Almacen.self) var almacen

    var body: some View {
        Section {
            NavigationLink {
                ClaveMapasView()
            } label: {
                HStack {
                    Label("Mapa de Google", systemImage: "map")
                    Spacer()
                    Text(almacen.claveMapas.isEmpty ? "Sin activar" : "Activado")
                        .foregroundStyle(Tema.tintaSuave)
                }
            }
        } footer: {
            Text("Con una clave de Google, el mapa del día del Plan se ve con Google Maps. Sin clave se ve el de Apple.")
        }
    }
}
