import SwiftUI
import MapKit
import CoreLocation

// ============================================================================
// UBICACIÓN DE LOS PLANES Y MAPAS
//  · LugarMapa: "Cómo llegar" en Apple Maps o en Google Maps (con la posición
//    exacta si se conoce; si no, con el nombre).
//  · AppMapas: qué app de mapas se abre al tocar (Ajustes › Mapas). Por
//    defecto, Google Maps; manteniendo pulsado «Cómo llegar» se elige la otra.
//  · CampoUbicacionPlan: al añadir o editar un plan, se escribe la ubicación,
//    la app propone sitios del mapa (cerca del destino o, en los planes de un
//    día, de donde estáis) y se ve el punto en un mapa pequeño; tocando el mapa
//    se afina el punto exacto.
// ============================================================================

/// La app de mapas que se abre en «Cómo llegar», «Ir» y «Ver en el mapa».
/// Se guarda en cada iPhone (cada uno elige la suya); si no se toca, Google Maps.
enum AppMapas: String, CaseIterable, Identifiable {
    case google
    case apple

    static let clave = "mapas_preferidos"

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .google: return "Google Maps"
        case .apple: return "Apple Maps"
        }
    }

    var icono: String {
        switch self {
        case .google: return "globe"
        case .apple: return "map"
        }
    }

    static var preferida: AppMapas {
        AppMapas(rawValue: UserDefaults.standard.string(forKey: clave) ?? "") ?? .google
    }

    /// La elegida primero y luego la otra (para el menú de «Cómo llegar»).
    static func enOrden(preferida: AppMapas) -> [AppMapas] {
        [preferida] + allCases.filter { $0 != preferida }
    }
}

struct LugarMapa: Hashable {
    var nombre: String                      // texto para buscar ("Museo del Prado, Madrid")
    var latitud: Double? = nil
    var longitud: Double? = nil

    private var coordenadas: String? {
        guard let lat = latitud, let lon = longitud else { return nil }
        return String(format: "%.6f,%.6f", lat, lon)
    }

    /// Ruta en Apple Maps desde donde estés.
    var urlAppleMaps: URL? {
        var c = URLComponents(string: "https://maps.apple.com/")
        c?.queryItems = [URLQueryItem(name: "daddr", value: coordenadas ?? nombre)]
        return c?.url
    }

    /// Ruta en Google Maps (se abre la app si está instalada; si no, la web).
    var urlGoogleMaps: URL? {
        var c = URLComponents(string: "https://www.google.com/maps/dir/")
        c?.queryItems = [
            URLQueryItem(name: "api", value: "1"),
            URLQueryItem(name: "destination", value: coordenadas ?? nombre)
        ]
        return c?.url
    }

    /// Ruta en la app de mapas elegida en Ajustes (Google Maps si no se ha cambiado).
    var urlPreferida: URL? { url(en: AppMapas.preferida) }

    func url(en app: AppMapas) -> URL? {
        switch app {
        case .google: return urlGoogleMaps
        case .apple: return urlAppleMaps
        }
    }

    /// Ruta de varios puntos en orden (el mapa del día) en Google Maps, andando.
    static func urlRutaGoogle(_ puntos: [CLLocationCoordinate2D]) -> URL? {
        func texto(_ p: CLLocationCoordinate2D) -> String {
            String(format: "%.6f,%.6f", p.latitude, p.longitude)
        }
        guard let primero = puntos.first, let ultimo = puntos.last else { return nil }
        if puntos.count == 1 {
            var c = URLComponents(string: "https://www.google.com/maps/search/")
            c?.queryItems = [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "query", value: texto(primero))]
            return c?.url
        }
        var items = [
            URLQueryItem(name: "api", value: "1"),
            URLQueryItem(name: "origin", value: texto(primero)),
            URLQueryItem(name: "destination", value: texto(ultimo)),
            URLQueryItem(name: "travelmode", value: "walking")
        ]
        // Google Maps admite hasta 9 paradas intermedias.
        let intermedios = puntos.dropFirst().dropLast().prefix(9)
        if !intermedios.isEmpty {
            items.append(URLQueryItem(name: "waypoints", value: intermedios.map { texto($0) }.joined(separator: "|")))
        }
        var c = URLComponents(string: "https://www.google.com/maps/dir/")
        c?.queryItems = items
        return c?.url
    }
}

/// Botón "Cómo llegar": al tocarlo se abre la app de mapas elegida en Ajustes (Google Maps
/// si no se ha cambiado); manteniéndolo pulsado se puede elegir la otra.
struct BotonComoLlegar: View {
    let lugar: LugarMapa
    var titulo: String = "Cómo llegar"
    @Environment(\.openURL) private var abrirURL
    @AppStorage(AppMapas.clave) private var preferida: AppMapas = .google

    var body: some View {
        Menu {
            ForEach(AppMapas.enOrden(preferida: preferida)) { app in
                Button {
                    abrir(en: app)
                } label: {
                    Label(app.nombre, systemImage: app.icono)
                }
            }
        } label: {
            Label(titulo, systemImage: "map.fill")
                .font(.caption.bold())
        } primaryAction: {
            abrir(en: preferida)
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .controlSize(.small)
        .accessibilityHint("Se abre en \(preferida.nombre). Mantén pulsado para elegir otra app de mapas.")
    }

    private func abrir(en app: AppMapas) {
        if let url = lugar.url(en: app) {
            abrirURL(url)
        }
    }
}

/// Ajustes › Mapas: qué app se abre al tocar «Cómo llegar» o «Ir».
struct SeccionMapasPreferidos: View {
    @AppStorage(AppMapas.clave) private var preferida: AppMapas = .google

    var body: some View {
        Section {
            Picker(selection: $preferida) {
                ForEach(AppMapas.allCases) { app in
                    Text(app.nombre).tag(app)
                }
            } label: {
                Label("Abrir los sitios en", systemImage: "map")
            }
        } header: {
            Text("Mapas")
        } footer: {
            Text("Es la app que se abre al tocar «Cómo llegar» o «Ir»; manteniendo pulsado el botón podéis elegir la otra. Google Maps se abre en su app si la tenéis instalada y, si no, en Safari. Cada iPhone guarda la suya.")
        }
    }
}

// ============================================================================
// BUSCAR LA UBICACIÓN EXACTA DE UN PLAN
// ============================================================================

struct LugarElegido: Equatable {
    var nombre: String
    var direccion: String
    var latitud: Double
    var longitud: Double

    var coordenada: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitud, longitude: longitud)
    }
}

/// Autocompletado de Apple Maps, centrado en el destino del viaje.
final class BuscadorLugares: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var sugerencias: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.pointOfInterest, .address]
    }

    /// Prioriza sitios cerca del destino (unos 50 km alrededor).
    func acotar(lat: Double?, lon: Double?) {
        guard let lat = lat, let lon = lon else { return }
        completer.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
            latitudinalMeters: 50_000, longitudinalMeters: 50_000
        )
    }

    func buscar(_ texto: String) {
        let t = texto.recortado
        if t.count < 2 {
            sugerencias = []
            return
        }
        completer.queryFragment = t
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let resultados = completer.results
        DispatchQueue.main.async {
            self.sugerencias = resultados
        }
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        // Sin sugerencias: se puede seguir escribiendo el plan sin ubicación.
    }

    /// Posición exacta y dirección de una sugerencia.
    static func resolver(_ sugerencia: MKLocalSearchCompletion) async -> LugarElegido? {
        let peticion = MKLocalSearch.Request(completion: sugerencia)
        guard let item = try? await MKLocalSearch(request: peticion).start().mapItems.first else { return nil }
        let c = item.placemark.coordinate
        let nombre = (item.name ?? "").recortado.isEmpty ? sugerencia.title : (item.name ?? sugerencia.title)
        let direccion = sugerencia.subtitle.recortado.isEmpty ? (item.placemark.title ?? "") : sugerencia.subtitle
        return LugarElegido(nombre: nombre, direccion: direccion, latitud: c.latitude, longitud: c.longitude)
    }
}

/// Filas para escribir la ubicación de un plan y elegir el sitio exacto del mapa.
struct CampoUbicacionPlan: View {
    @Binding var texto: String
    @Binding var elegida: LugarElegido?
    /// El viaje: primero salen los sitios cerca de su destino.
    var escapada: Escapada? = nil
    /// Se llama al elegir un sitio (por ejemplo, para poner el nombre del plan si está vacío).
    var alElegir: ((LugarElegido) -> Void)? = nil
    /// Sin viaje (planes de un día): primero salen los sitios cerca de este punto.
    var cerca: CLLocationCoordinate2D? = nil
    var marcador: String = "Ubicación exacta (opcional): busca el sitio"

    @StateObject private var buscador = BuscadorLugares()
    @State private var mostrarSugerencias = false
    @State private var resolviendo = false

    var body: some View {
        TextField(marcador, text: $texto)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .onAppear {
                if let escapada {
                    buscador.acotar(lat: escapada.latitud, lon: escapada.longitud)
                }
            }
            .onChange(of: texto) { _, nuevo in
                if let e = elegida, nuevo == e.nombre {
                    mostrarSugerencias = false
                    return
                }
                if elegida != nil { elegida = nil }     // ha escrito otra cosa: hay que elegir otra vez
                mostrarSugerencias = !nuevo.recortado.isEmpty
                if escapada == nil, let c = cerca {
                    buscador.acotar(lat: c.latitude, lon: c.longitude)
                }
                buscador.buscar(nuevo)
            }

        if mostrarSugerencias && !buscador.sugerencias.isEmpty {
            ForEach(Array(buscador.sugerencias.prefix(5)), id: \.self) { sugerencia in
                Button {
                    elegir(sugerencia)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.circle.fill")
                            .foregroundStyle(.red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sugerencia.title)
                                .foregroundStyle(.primary)
                            if !sugerencia.subtitle.isEmpty {
                                Text(sugerencia.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(Tema.tintaSuave)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
        }

        if resolviendo {
            HStack(spacing: 8) {
                ProgressView()
                Text("Buscando el sitio en el mapa…")
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
            }
        }

        if let lugar = elegida {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(lugar.nombre, systemImage: "mappin.and.ellipse")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Tema.salvia)
                        if !lugar.direccion.isEmpty {
                            Text(lugar.direccion)
                                .font(.caption)
                                .foregroundStyle(Tema.tintaSuave)
                        }
                    }
                    Spacer()
                    Button {
                        elegida = nil
                        texto = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Tema.tintaSuave)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Quitar la ubicación")
                }
                MiniMapaLugar(lugar: $elegida)
                Text("Toca el mapa para afinar el punto exacto.")
                    .font(.caption2)
                    .foregroundStyle(Tema.tintaSuave)
            }
            .padding(.vertical, 2)
        }
    }

    private func elegir(_ sugerencia: MKLocalSearchCompletion) {
        mostrarSugerencias = false
        resolviendo = true
        Task {
            let lugar = await BuscadorLugares.resolver(sugerencia)
            resolviendo = false
            guard let lugar = lugar else { return }
            elegida = lugar
            texto = lugar.nombre
            alElegir?(lugar)
        }
    }
}

/// Mapa pequeño con el punto del plan; tocándolo se mueve el punto.
private struct MiniMapaLugar: View {
    @Binding var lugar: LugarElegido?

    var body: some View {
        if let l = lugar {
            MapReader { proxy in
                Map(initialPosition: .region(MKCoordinateRegion(center: l.coordenada, latitudinalMeters: 700, longitudinalMeters: 700))) {
                    Marker(l.nombre, coordinate: l.coordenada)
                }
                .onTapGesture { punto in
                    if let c = proxy.convert(punto, from: .local) {
                        lugar?.latitud = c.latitude
                        lugar?.longitud = c.longitude
                    }
                }
            }
            .id(l.nombre)                       // otro sitio elegido: el mapa se recoloca
            .frame(height: 170)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

extension LugarElegido {
    /// La ubicación que ya tiene un plan (si está en el mapa).
    init?(actividad a: Actividad) {
        guard let lat = a.latitud, let lon = a.longitud else { return nil }
        self.init(nombre: a.nombreSitio, direccion: a.direccion, latitud: lat, longitud: lon)
    }
}
