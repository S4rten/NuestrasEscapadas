import SwiftUI
import UIKit
import MapKit
import CoreLocation

// ============================================================================
// ¿Y AHORA QUÉ? (pestaña Plan, el día de hoy, y menú ⋯): sitios cerca de donde
// estáis que NO tenéis ni en la lista de ideas, ni en el plan de ningún día,
// ni en las entradas.
//  · Desde dónde: vuestra ubicación (o el alojamiento, o el centro).
//  · Qué: sitios de Apple Maps (restaurantes, cafés, museos, parques, bares…)
//    y lugares con artículo en Wikipedia (monumentos, plazas, iglesias…).
//    Si quedan regalos por comprar, también tiendas de recuerdos.
//  · Orden: según la hora (comer a mediodía, café por la mañana y la tarde,
//    bares por la noche, museos en horario normal), el tiempo (si llueve,
//    nada de parques), si es de noche y lo cerca que están.
//  · «Sorpréndeme» hace girar una ruleta con los mejores.
//  · Cada sitio se puede pasar al plan de hoy (a la hora de ahora, ya situado
//    en el mapa) o guardar en las ideas.
// ============================================================================

// MARK: - Ubicación actual (solo mientras se usa la app)

@MainActor
final class UbicacionActual: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let compartida = UbicacionActual()

    @Published private(set) var permiso: CLAuthorizationStatus = .notDetermined
    private let gestor = CLLocationManager()
    private var esperandoPermiso: [CheckedContinuation<Void, Never>] = []
    private var esperandoPosicion: [CheckedContinuation<CLLocation?, Never>] = []

    override init() {
        super.init()
        gestor.delegate = self
        gestor.desiredAccuracy = kCLLocationAccuracyHundredMeters
        permiso = gestor.authorizationStatus
    }

    var denegada: Bool { permiso == .denied || permiso == .restricted }

    /// Pide permiso si hace falta y devuelve dónde estáis (nil si no se puede saber).
    func posicion() async -> CLLocation? {
        if gestor.authorizationStatus == .notDetermined {
            await withCheckedContinuation { (continuacion: CheckedContinuation<Void, Never>) in
                esperandoPermiso.append(continuacion)
                gestor.requestWhenInUseAuthorization()
            }
        }
        permiso = gestor.authorizationStatus
        guard permiso == .authorizedWhenInUse || permiso == .authorizedAlways else { return nil }
        // Si hay una posición de hace menos de 2 minutos, vale.
        if let ultima = gestor.location, Date().timeIntervalSince(ultima.timestamp) < 120 {
            return ultima
        }
        return await withCheckedContinuation { (continuacion: CheckedContinuation<CLLocation?, Never>) in
            esperandoPosicion.append(continuacion)
            if esperandoPosicion.count == 1 {
                gestor.requestLocation()
                // Por si no contesta: a los 15 s se usa lo último que se sepa.
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 15_000_000_000)
                    self?.terminar(self?.gestor.location)
                }
            }
        }
    }

    private func terminar(_ posicion: CLLocation?) {
        let lista = esperandoPosicion
        esperandoPosicion = []
        for c in lista { c.resume(returning: posicion) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let estado = manager.authorizationStatus
        Task { @MainActor in
            self.permiso = estado
            guard estado != .notDetermined else { return }
            let lista = self.esperandoPermiso
            self.esperandoPermiso = []
            for c in lista { c.resume() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let ultima = locations.last
        Task { @MainActor in self.terminar(ultima) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.terminar(nil) }
    }
}

// MARK: - Sitios

enum TipoSitio: String, CaseIterable, Identifiable {
    case comer, cafe, ver, aireLibre, tomarAlgo, recuerdos

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .comer: return "Comer"
        case .cafe: return "Café y dulce"
        case .ver: return "Ver"
        case .aireLibre: return "Aire libre"
        case .tomarAlgo: return "Tomar algo"
        case .recuerdos: return "Recuerdos"
        }
    }

    var emoji: String {
        switch self {
        case .comer: return "🍽️"
        case .cafe: return "☕️"
        case .ver: return "🏛️"
        case .aireLibre: return "🌳"
        case .tomarAlgo: return "🍷"
        case .recuerdos: return "🎁"
        }
    }

    /// Categorías de Apple Maps de cada tipo (los recuerdos se buscan por texto).
    var categorias: [MKPointOfInterestCategory] {
        switch self {
        case .comer:
            return [.restaurant, .foodMarket]
        case .cafe:
            return [.cafe, .bakery]
        case .ver:
            // Monumentos, iglesias, plazas…: llegan de Wikipedia (con resumen y foto).
            return [.museum, .theater, .aquarium, .library]
        case .aireLibre:
            return [.park, .beach, .marina, .nationalPark, .zoo, .amusementPark]
        case .tomarAlgo:
            return [.nightlife, .winery, .brewery]
        case .recuerdos:
            return []
        }
    }

    /// Para el Plan B si llueve del plan nuevo: "interior", "exterior" o "" (se adivina).
    var ambiente: String {
        switch self {
        case .aireLibre: return Ambiente.exterior
        case .comer, .cafe, .tomarAlgo, .recuerdos: return Ambiente.interior
        case .ver: return ""
        }
    }

    static func emoji(_ categoria: MKPointOfInterestCategory?, tipo: TipoSitio) -> String {
        guard let c = categoria else { return tipo.emoji }
        switch c {
        case .restaurant: return "🍽️"
        case .foodMarket: return "🧺"
        case .cafe: return "☕️"
        case .bakery: return "🥐"
        case .museum: return "🖼️"
        case .theater: return "🎭"
        case .aquarium: return "🐠"
        case .library: return "📚"
        case .park, .nationalPark: return "🌳"
        case .beach: return "🏖️"
        case .marina: return "⛵️"
        case .zoo: return "🦁"
        case .amusementPark: return "🎢"
        case .nightlife: return "🍸"
        case .winery: return "🍷"
        case .brewery: return "🍺"
        default: return tipo.emoji
        }
    }
}

struct SitioCercano: Identifiable, Equatable {
    let id: String
    let nombre: String
    let tipo: TipoSitio
    let emoji: String
    let latitud: Double
    let longitud: Double
    var metros: Double = 0                  // desde donde se busca
    var direccion: String = ""
    var resumen: String = ""                // de Wikipedia
    var foto: URL? = nil                    // de Wikipedia
    var enlace: URL? = nil                  // web del sitio o artículo de Wikipedia
    var deWikipedia = false
    var puntos: Double = 0                  // para ordenar (hora, tiempo, distancia)
    var azar = Double.random(in: 0...8)     // un poco de variedad entre sitios parecidos

    var coordenada: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitud, longitude: longitud)
    }

    /// "🚶 7 min · 550 m" (andando; las calles alargan ~30 % la línea recta).
    var textoDistancia: String {
        let minutos = max(1, Int((metros * 1.3 / 80).rounded()))
        let distancia = metros >= 1000
            ? String(format: "%.1f km", metros / 1000).replacingOccurrences(of: ".", with: ",")
            : "\(Int((metros / 10).rounded() * 10)) m"
        return "🚶 \(minutos) min · \(distancia)"
    }
}

/// Lo que ya tenéis apuntado (para no proponerlo otra vez).
struct SitioConocido {
    let nombre: String
    let coordenada: CLLocationCoordinate2D?
}

extension Almacen {
    /// Planes de todos los días, ideas y entradas de la escapada.
    func sitiosConocidos(_ e: Escapada) -> [SitioConocido] {
        func punto(_ lat: Double?, _ lon: Double?) -> CLLocationCoordinate2D? {
            guard let lat = lat, let lon = lon else { return nil }
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        var lista: [SitioConocido] = []
        for a in actividadesDe(e.id) {
            lista.append(SitioConocido(nombre: a.nombreSitio, coordenada: punto(a.latitud, a.longitud)))
        }
        for i in ideasDe(e.id) {
            lista.append(SitioConocido(nombre: PlanDesdeTexto.nombreYEnlace(i.texto).nombre, coordenada: punto(i.latitud, i.longitud)))
        }
        for en in entradasDe(e.id) {
            lista.append(SitioConocido(nombre: en.nombreVisible, coordenada: punto(en.latitud, en.longitud)))
        }
        return lista
    }
}

enum CercaDeAqui {
    /// ¿Lo tenéis ya (por el nombre, o porque está justo en el mismo punto del mapa)?
    static func yaLoTeneis(_ s: SitioCercano, _ conocidos: [SitioConocido]) -> Bool {
        for k in conocidos {
            if Entrada.mismoSitio(k.nombre, s.nombre) { return true }
            if let c = k.coordenada, metrosEntre(c, s.coordenada) < 30 { return true }
        }
        return false
    }

    /// Puntos para ordenar: lo que pega a esta hora y con este tiempo, y lo que está más cerca.
    static func puntuar(_ s: SitioCercano, ahora: Date, llueve: Bool, deNoche: Bool, radio: Double) -> Double {
        let c = Calendar.current.dateComponents([.hour, .minute], from: ahora)
        let h = Double(c.hour ?? 12) + Double(c.minute ?? 0) / 60
        var p = 40 * (1 - min(1, s.metros / max(radio, 1)))
        switch s.tipo {
        case .comer:
            if (12.5...15.5).contains(h) || (19.5...22.5).contains(h) {
                p += 40
            } else if (11.5..<12.5).contains(h) || (18.5..<19.5).contains(h) {
                p += 12
            } else {
                p -= 15
            }
        case .cafe:
            if (7.5...11.5).contains(h) || (16.0...19.0).contains(h) {
                p += 32
            } else if h < 21 {
                p += 5
            } else {
                p -= 25
            }
        case .ver:
            p += (9.5...18.0).contains(h) ? 25 : -30
            if llueve { p += 15 }
        case .aireLibre:
            p += deNoche ? -40 : 18
            if llueve { p -= 50 }
        case .tomarAlgo:
            if h >= 19 || h < 2 {
                p += 35
            } else if h >= 12.5 {
                p += 5
            } else {
                p -= 25
            }
        case .recuerdos:
            p += (10.0...20.5).contains(h) ? 30 : -30
        }
        if !s.resumen.isEmpty { p += 8 }        // sitios con historia (Wikipedia)
        return p + s.azar
    }
}

// MARK: - Búsqueda

@MainActor
final class BuscadorCercano: ObservableObject {
    enum Origen: String, CaseIterable, Identifiable {
        case aqui, alojamiento, centro
        var id: String { rawValue }
    }

    @Published private(set) var sitios: [SitioCercano] = []
    @Published private(set) var cargando = false
    @Published private(set) var centro: CLLocationCoordinate2D? = nil
    @Published private(set) var explicacion = ""
    @Published private(set) var aviso: String? = nil
    /// Cada búsqueda tiene su número: si empieza otra (otra distancia…), la anterior ya no cambia nada.
    private var busquedaActual = 0

    func buscar(escapada e: Escapada, almacen: Almacen, origen: Origen, radio: Double, conRecuerdos: Bool) async {
        busquedaActual += 1
        let esta = busquedaActual
        cargando = true
        defer {
            if esta == busquedaActual { cargando = false }
        }
        aviso = nil

        // 1) Desde dónde se busca.
        var punto: CLLocationCoordinate2D? = nil
        switch origen {
        case .aqui:
            if let l = await UbicacionActual.compartida.posicion() {
                punto = l.coordinate
                explicacion = "Cerca de donde estáis"
                if let lat = e.latitud, let lon = e.longitud {
                    let lejos = l.distance(from: CLLocation(latitude: lat, longitude: lon))
                    if lejos > 60_000 {
                        aviso = "Estáis a \(Int(lejos / 1000)) km de \(e.destino): estas ideas son de donde estáis ahora. Para verlas allí, elegid «Centro»."
                    }
                }
            } else {
                aviso = UbicacionActual.compartida.denegada
                    ? "Sin permiso de ubicación: se busca desde el centro. Podéis darlo en Ajustes › Escapadas › Ubicación."
                    : "No se ha podido saber dónde estáis: se busca desde el centro."
            }
        case .alojamiento:
            if let c = await coordenadasAlojamiento(e, almacen: almacen) {
                punto = c
                explicacion = "Cerca del alojamiento"
            } else {
                aviso = "No se ha podido situar el alojamiento (falta la dirección): se busca desde el centro."
            }
        case .centro:
            break
        }
        guard esta == busquedaActual else { return }
        if punto == nil, let lat = e.latitud, let lon = e.longitud {
            punto = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            explicacion = "Cerca del centro de \(e.destino)"
        }
        guard let c = punto else {
            sitios = []
            aviso = "No sé dónde buscar: el destino no está situado en el mapa y no se sabe dónde estáis."
            return
        }
        centro = c

        // 2) Qué hay cerca (todo a la vez).
        async let comer = puntosDeInteres(.comer, c, radio)
        async let cafe = puntosDeInteres(.cafe, c, radio)
        async let ver = puntosDeInteres(.ver, c, radio)
        async let aire = puntosDeInteres(.aireLibre, c, radio)
        async let tomar = puntosDeInteres(.tomarAlgo, c, radio)
        async let wiki = wikipedia(c, radio: radio, escapada: e)
        async let tiendas = recuerdos(c, radio, activo: conRecuerdos)

        var todos: [SitioCercano] = []
        todos += await comer
        todos += await cafe
        todos += await ver
        todos += await aire
        todos += await tomar
        todos += await tiendas
        todos += await wiki

        // 3) Sin repetir: Apple Maps y Wikipedia suelen tener los mismos sitios famosos.
        //    Se queda el de Apple Maps, con el resumen y la foto de Wikipedia.
        var unicos: [SitioCercano] = []
        for s in todos.sorted(by: { !$0.deWikipedia && $1.deWikipedia }) {
            if let i = unicos.firstIndex(where: { mismo($0, s) }) {
                if unicos[i].resumen.isEmpty { unicos[i].resumen = s.resumen }
                if unicos[i].foto == nil { unicos[i].foto = s.foto }
                if unicos[i].enlace == nil { unicos[i].enlace = s.enlace }
                continue
            }
            unicos.append(s)
        }
        guard esta == busquedaActual else { return }
        sitios = unicos
    }

    private func mismo(_ a: SitioCercano, _ b: SitioCercano) -> Bool {
        if a.id == b.id { return true }
        guard metrosEntre(a.coordenada, b.coordenada) < 200 else { return false }
        return Entrada.mismoSitio(a.nombre, b.nombre) || HorarioOSM.normalizar(a.nombre) == HorarioOSM.normalizar(b.nombre)
    }

    // MARK: Apple Maps

    private func puntosDeInteres(_ tipo: TipoSitio, _ c: CLLocationCoordinate2D, _ radio: Double) async -> [SitioCercano] {
        let categorias = tipo.categorias
        guard !categorias.isEmpty else { return [] }
        let peticion = MKLocalPointsOfInterestRequest(center: c, radius: radio)
        peticion.pointOfInterestFilter = MKPointOfInterestFilter(including: categorias)
        guard let items = try? await MKLocalSearch(request: peticion).start().mapItems else { return [] }
        return items.compactMap { sitio(de: $0, tipo: tipo, desde: c) }
    }

    /// Tiendas de recuerdos (solo si quedan regalos por comprar).
    private func recuerdos(_ c: CLLocationCoordinate2D, _ radio: Double, activo: Bool) async -> [SitioCercano] {
        guard activo else { return [] }
        var resultado: [SitioCercano] = []
        for consulta in ["souvenirs", "tienda de recuerdos"] {
            let peticion = MKLocalSearch.Request()
            peticion.naturalLanguageQuery = consulta
            peticion.region = MKCoordinateRegion(center: c, latitudinalMeters: radio * 2, longitudinalMeters: radio * 2)
            peticion.resultTypes = .pointOfInterest
            guard let items = try? await MKLocalSearch(request: peticion).start().mapItems else { continue }
            for item in items {
                guard let s = sitio(de: item, tipo: .recuerdos, desde: c), s.metros <= radio * 1.3 else { continue }
                if !resultado.contains(where: { $0.id == s.id }) {
                    resultado.append(s)
                }
            }
        }
        return resultado
    }

    private func sitio(de item: MKMapItem, tipo: TipoSitio, desde c: CLLocationCoordinate2D) -> SitioCercano? {
        guard let nombre = item.name?.recortado, !nombre.isEmpty else { return nil }
        let p = item.placemark.coordinate
        var s = SitioCercano(
            id: "mk-\(nombre)-\(String(format: "%.5f,%.5f", p.latitude, p.longitude))",
            nombre: nombre,
            tipo: tipo,
            emoji: TipoSitio.emoji(item.pointOfInterestCategory, tipo: tipo),
            latitud: p.latitude,
            longitud: p.longitude
        )
        s.metros = metrosEntre(c, p)
        s.direccion = LectorEnlaces.direccionCorta(item)
        s.enlace = item.url
        return s
    }

    // MARK: Wikipedia (sitios con historia, con resumen y foto)

    private func wikipedia(_ c: CLLocationCoordinate2D, radio: Double, escapada e: Escapada) async -> [SitioCercano] {
        var lista = await wikipedia(c, radio: radio, idioma: "es", escapada: e)
        if lista.count < 4 {
            for s in await wikipedia(c, radio: radio, idioma: "en", escapada: e) {
                let n = HorarioOSM.normalizar(s.nombre)
                if !lista.contains(where: { HorarioOSM.normalizar($0.nombre) == n }) {
                    lista.append(s)
                }
            }
        }
        return lista
    }

    private static let noVisitables = [
        "estacion", "station", "metro", "apeadero", "parada", "linea ", "autovia", "autopista", "carretera",
        "distrito", "municipio", "provincia", "barrio", "freguesia", "hospital", "colegio", "instituto",
        "escuela", "school", "universidad", "university", "embajada", "embassy", "consulado", "hotel",
        "edificio de oficinas", "sede ", "empresa", "anexo", "elecciones", "batalla", "historia de", "lista de"
    ]

    private func wikipedia(_ c: CLLocationCoordinate2D, radio: Double, idioma: String, escapada e: Escapada) async -> [SitioCercano] {
        var comps = URLComponents(string: "https://\(idioma).wikipedia.org/w/api.php")
        comps?.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "formatversion", value: "2"),
            URLQueryItem(name: "generator", value: "geosearch"),
            URLQueryItem(name: "ggscoord", value: String(format: "%.6f|%.6f", c.latitude, c.longitude)),
            URLQueryItem(name: "ggsradius", value: "\(Int(min(10_000, max(100, radio))))"),
            URLQueryItem(name: "ggslimit", value: "30"),
            URLQueryItem(name: "prop", value: "coordinates|pageimages|description|extracts"),
            URLQueryItem(name: "exintro", value: "1"),
            URLQueryItem(name: "explaintext", value: "1"),
            URLQueryItem(name: "exsentences", value: "2"),
            URLQueryItem(name: "exlimit", value: "20"),
            URLQueryItem(name: "piprop", value: "thumbnail"),
            URLQueryItem(name: "pithumbsize", value: "240"),
            URLQueryItem(name: "pilimit", value: "30"),
            URLQueryItem(name: "colimit", value: "30")
        ]
        guard let url = comps?.url else { return [] }
        var peticion = URLRequest(url: url)
        peticion.timeoutInterval = 10
        peticion.setValue("NuestrasEscapadas/1.0 (app privada para iOS)", forHTTPHeaderField: "User-Agent")
        guard let respuesta = try? await URLSession.shared.data(for: peticion),
              let json = (try? JSONSerialization.jsonObject(with: respuesta.0)) as? [String: Any],
              let consulta = json["query"] as? [String: Any],
              let paginas = consulta["pages"] as? [[String: Any]] else { return [] }

        let ciudad = HorarioOSM.normalizar(e.destino)
        var lista: [SitioCercano] = []
        for pagina in paginas {
            guard let titulo = pagina["title"] as? String,
                  let coordenadas = (pagina["coordinates"] as? [[String: Any]])?.first,
                  let lat = coordenadas["lat"] as? Double,
                  let lon = coordenadas["lon"] as? Double else { continue }
            let descripcion = (pagina["description"] as? String) ?? ""
            let texto = " \(HorarioOSM.normalizar(titulo)) \(HorarioOSM.normalizar(descripcion)) "
            if HorarioOSM.normalizar(titulo) == ciudad { continue }
            if Self.noVisitables.contains(where: { texto.contains($0) }) { continue }

            let idPagina = (pagina["pageid"] as? Int) ?? 0
            let tipo = Self.tipoWikipedia(texto)
            var s = SitioCercano(
                id: "wiki-\(idioma)-\(idPagina)",
                nombre: titulo,
                tipo: tipo,
                emoji: Self.emojiWikipedia(texto, tipo: tipo),
                latitud: lat,
                longitud: lon
            )
            s.metros = metrosEntre(c, CLLocationCoordinate2D(latitude: lat, longitude: lon))
            let resumen = ((pagina["extract"] as? String) ?? "").recortado
            s.resumen = resumen.isEmpty ? descripcion : resumen
            if let miniatura = pagina["thumbnail"] as? [String: Any], let fuente = miniatura["source"] as? String {
                s.foto = URL(string: fuente)
            }
            s.enlace = URL(string: "https://\(idioma).m.wikipedia.org/?curid=\(idPagina)")
            s.deWikipedia = true
            lista.append(s)
        }
        return lista
    }

    private static func tipoWikipedia(_ texto: String) -> TipoSitio {
        let aireLibre = ["parque", "jardin", "playa", "mirador", "lago", "bosque", " park", "garden", "beach", "viewpoint"]
        if aireLibre.contains(where: { texto.contains($0) }) { return .aireLibre }
        if texto.contains("mercado") || texto.contains("market") { return .comer }
        return .ver
    }

    private static func emojiWikipedia(_ texto: String, tipo: TipoSitio) -> String {
        let tabla: [(palabras: [String], emoji: String)] = [
            (["museo", "museum", "galeria", "gallery"], "🖼️"),
            (["iglesia", "catedral", "basilica", "capilla", "ermita", "monasterio", "convento", "church", "cathedral", "abbey"], "⛪️"),
            (["castillo", "fortaleza", "alcazar", "palacio", "castle", "fortress", "palace"], "🏰"),
            (["puente", "bridge"], "🌉"),
            (["torre", "tower"], "🗼"),
            (["teatro", "opera", "theatre", "theater"], "🎭"),
            (["fuente", "fountain"], "⛲️"),
            (["playa", "beach"], "🏖️"),
            (["mirador", "viewpoint"], "🌄"),
            (["parque", "jardin", "park", "garden"], "🌳"),
            (["mercado", "market"], "🧺"),
            (["estatua", "monumento", "statue", "monument"], "🗿")
        ]
        for fila in tabla where fila.palabras.contains(where: { texto.contains($0) }) {
            return fila.emoji
        }
        return tipo.emoji
    }

    // MARK: Alojamiento

    private func coordenadasAlojamiento(_ e: Escapada, almacen: Almacen) async -> CLLocationCoordinate2D? {
        let ahora = Date()
        let lista = almacen.alojamientosDe(e.id)
        guard let h = lista.first(where: { $0.entrada <= ahora && $0.salida >= ahora }) ?? lista.first else { return nil }
        let direccion = h.direccion.recortado
        let nombre = h.nombre.recortado
        guard !direccion.isEmpty || !nombre.isEmpty else { return nil }
        let texto = direccion.isEmpty ? "\(nombre), \(e.destino)" : direccion
        let marcas = try? await CLGeocoder().geocodeAddressString(texto)
        return marcas?.first?.location?.coordinate
    }
}

// MARK: - Botón en el Plan de hoy

struct SeccionBotonYAhoraQue: View {
    @Binding var hoja: HojaDetalle?

    var body: some View {
        Section {
            Button {
                hoja = .yAhoraQue
            } label: {
                HStack(spacing: 12) {
                    Text("🎲")
                        .font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("¿Y ahora qué?")
                            .font(.subheadline.bold())
                            .foregroundStyle(.primary)
                        Text("Sitios cerca de vosotros que no tenéis ni en la lista ni en el plan")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}

// MARK: - Ventana

struct YAhoraQueView: View {
    @Environment(Almacen.self) var almacen
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var tiempo = ServicioTiempo.compartido
    @StateObject private var buscador = BuscadorCercano()

    let escapada: Escapada

    @AppStorage("escapadas_yahoraque_radio") private var radio: Double = 1200
    @State private var origen: BuscadorCercano.Origen = .aqui
    @State private var filtro: TipoSitio? = nil
    @State private var elegido: SitioCercano? = nil
    @State private var girando = false
    @State private var descartados: Set<String> = []
    @State private var intento = 0

    /// Quedan regalos por comprar: también se buscan tiendas de recuerdos.
    private var conRecuerdos: Bool {
        almacen.regalosDe(escapada.id).contains { !$0.comprado }
    }

    private var claveBusqueda: String {
        "\(origen.rawValue)|\(Int(radio))|\(conRecuerdos)|\(intento)"
    }

    private var llueve: Bool {
        guard let lat = escapada.latitud, let lon = escapada.longitud else { return false }
        return Ambiente.lluvioso(tiempo.prevision(lat: lat, lon: lon, fecha: Date()))
    }

    private var deNoche: Bool {
        guard let c = buscador.centro, let sol = Sol.delDia(Date(), lat: c.latitude, lon: c.longitude) else { return false }
        let ahora = Date()
        return ahora < sol.salida || ahora > sol.puesta
    }

    var body: some View {
        let conocidos = almacen.sitiosConocidos(escapada)
        let ahora = Date()
        let llueveAhora = llueve
        let esDeNoche = deNoche
        let candidatos: [SitioCercano] = buscador.sitios
            .filter { !descartados.contains($0.id) && (filtro == nil || $0.tipo == filtro) }
            .filter { !CercaDeAqui.yaLoTeneis($0, conocidos) }
            .map { s -> SitioCercano in
                var x = s
                x.puntos = CercaDeAqui.puntuar(s, ahora: ahora, llueve: llueveAhora, deNoche: esDeNoche, radio: radio)
                return x
            }
            .sorted { $0.puntos > $1.puntos }

        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    Section {
                        cabecera(llueve: llueveAhora, deNoche: esDeNoche)
                        controles
                        Button {
                            sorprender(candidatos)
                        } label: {
                            Label(girando ? "Girando…" : "Sorpréndeme", systemImage: "die.face.5.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(candidatos.isEmpty || girando)
                    }

                    if let s = elegido {
                        Section {
                            TarjetaSitioCercano(sitio: s, escapada: escapada, desde: buscador.centro, girando: girando) {
                                descartados.insert(s.id)
                                sorprender(candidatos.filter { $0.id != s.id })
                            }
                            .id("elegido")
                        }
                    }

                    Section {
                        if buscador.cargando && buscador.sitios.isEmpty {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("Buscando sitios cerca…")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } else if candidatos.isEmpty {
                            Text(buscador.sitios.isEmpty
                                 ? "No se ha encontrado nada. Probad con más distancia o tocad ↻."
                                 : "Todo lo de cerca ya lo tenéis en la lista o en el plan. Probad con más distancia.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(candidatos.prefix(30)) { s in
                            fila(s)
                        }
                    } header: {
                        if !candidatos.isEmpty {
                            Text("\(candidatos.count) \(candidatos.count == 1 ? "sitio nuevo" : "sitios nuevos") · lo que mejor pega ahora, arriba")
                        }
                    } footer: {
                        Text("Solo salen sitios que no tenéis ni en la lista de ideas, ni en el plan de ningún día, ni en las entradas. Desliza uno para descartarlo. Datos de Apple Maps y Wikipedia.")
                    }
                }
                .onChange(of: elegido?.id) { _, nuevo in
                    guard nuevo != nil else { return }
                    withAnimation { proxy.scrollTo("elegido", anchor: .top) }
                }
            }
            .navigationTitle("¿Y ahora qué?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        intento += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(buscador.cargando)
                    .accessibilityLabel("Buscar otra vez")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .task(id: claveBusqueda) {
                await buscador.buscar(escapada: escapada, almacen: almacen, origen: origen, radio: radio, conRecuerdos: conRecuerdos)
            }
            .task(id: escapada.id) {
                if let lat = escapada.latitud, let lon = escapada.longitud {
                    await tiempo.cargar(lat: lat, lon: lon)
                }
            }
        }
    }

    // MARK: Partes

    private func cabecera(llueve: Bool, deNoche: Bool) -> some View {
        var contexto = [buscador.explicacion.isEmpty ? "Buscando dónde estáis…" : buscador.explicacion,
                        Date().formatted(date: .omitted, time: .shortened)]
        if llueve { contexto.append("🌧️ hoy llueve") }
        if deNoche { contexto.append("🌙 ya es de noche") }
        return VStack(alignment: .leading, spacing: 4) {
            Text(contexto.joined(separator: " · "))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if let aviso = buscador.aviso {
                Text(aviso)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder
    private var controles: some View {
        let hayAlojamiento = !almacen.alojamientosDe(escapada.id).isEmpty
        Picker("Desde", selection: $origen) {
            Text("📍 Aquí").tag(BuscadorCercano.Origen.aqui)
            if hayAlojamiento {
                Text("🏨 Hotel").tag(BuscadorCercano.Origen.alojamiento)
            }
            if escapada.latitud != nil {
                Text("🏙️ Centro").tag(BuscadorCercano.Origen.centro)
            }
        }
        .pickerStyle(.segmented)

        Picker("Distancia", selection: $radio) {
            Text("🚶 5 min").tag(400.0)
            Text("🚶 15 min").tag(1200.0)
            Text("🚶 30 min").tag(2500.0)
        }
        .pickerStyle(.segmented)

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip("Todo", activo: filtro == nil) { filtro = nil }
                ForEach(TipoSitio.allCases.filter { $0 != .recuerdos || conRecuerdos }) { t in
                    chip("\(t.emoji) \(t.nombre)", activo: filtro == t) {
                        filtro = (filtro == t) ? nil : t
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(_ texto: String, activo: Bool, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Text(texto)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(activo ? Color.accentColor : Color(uiColor: .tertiarySystemFill))
                .foregroundStyle(activo ? Color.white : Color.primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func fila(_ s: SitioCercano) -> some View {
        Button {
            withAnimation { elegido = s }
        } label: {
            HStack(spacing: 10) {
                Text(s.emoji)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.nombre)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(s.resumen.isEmpty ? s.textoDistancia : "\(s.textoDistancia) · \(s.resumen)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if elegido?.id == s.id {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .swipeActions(edge: .trailing) {
            Button {
                descartados.insert(s.id)
                if elegido?.id == s.id { elegido = nil }
            } label: {
                Label("No me interesa", systemImage: "hand.thumbsdown")
            }
            .tint(.gray)
        }
    }

    // MARK: Ruleta

    private func sorprender(_ candidatos: [SitioCercano]) {
        let mejores = Array(candidatos.prefix(12))
        guard !mejores.isEmpty, !girando else { return }
        girando = true
        let golpe = UISelectionFeedbackGenerator()
        Task {
            for paso in 0..<14 {
                withAnimation(.easeInOut(duration: 0.08)) { elegido = mejores.randomElement() }
                golpe.selectionChanged()
                try? await Task.sleep(nanoseconds: UInt64(50_000_000 + paso * 18_000_000))
            }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
                elegido = sorteo(mejores)
                girando = false
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    /// Más puntos, más papeletas: los mejores salen más, pero no siempre.
    private func sorteo(_ lista: [SitioCercano]) -> SitioCercano? {
        let minimo = lista.map { $0.puntos }.min() ?? 0
        let pesos = lista.map { max(1, $0.puntos - minimo + 5) }
        let total = pesos.reduce(0, +)
        guard total > 0 else { return lista.randomElement() }
        var tirada = Double.random(in: 0..<total)
        for (i, peso) in pesos.enumerated() {
            if tirada < peso { return lista[i] }
            tirada -= peso
        }
        return lista.last
    }
}

// MARK: - Tarjeta del sitio elegido

struct TarjetaSitioCercano: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @ObservedObject private var trayectos = Trayectos.compartido

    let sitio: SitioCercano
    let escapada: Escapada
    let desde: CLLocationCoordinate2D?
    let girando: Bool
    let otra: () -> Void

    @State private var hecho: String? = nil

    private var textoTrayecto: String {
        guard let d = desde, let r = trayectos.resultado(d, sitio.coordenada) else { return sitio.textoDistancia }
        return "\(r.enCoche ? "🚗" : "🚶") \(r.aproximado ? "≈ " : "")\(r.minutos) min · \(r.textoDistancia)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                if let foto = sitio.foto, !girando {
                    AsyncImage(url: foto) { fase in
                        if let imagen = fase.image {
                            imagen.resizable().scaledToFill()
                        } else {
                            Color(uiColor: .tertiarySystemFill)
                        }
                    }
                    .frame(width: 76, height: 76)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    Text(sitio.emoji)
                        .font(.system(size: 42))
                        .frame(width: 76, height: 76)
                        .background(Color.accentColor.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(sitio.nombre)
                        .font(.title3.bold())
                        .lineLimit(2)
                    Text("\(sitio.tipo.emoji) \(sitio.tipo.nombre)")
                        .font(.caption.bold())
                        .foregroundStyle(Color.accentColor)
                    Text(textoTrayecto)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !girando {
                if !sitio.resumen.isEmpty {
                    Text(sitio.resumen)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                }
                if !sitio.direccion.isEmpty {
                    Text("📍 \(sitio.direccion)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    BotonComoLlegar(
                        lugar: LugarMapa(nombre: "\(sitio.nombre), \(escapada.destino)", latitud: sitio.latitud, longitud: sitio.longitud),
                        titulo: "Vamos"
                    )
                    if let enlace = sitio.enlace {
                        BotonEnlace(titulo: sitio.deWikipedia ? "Wikipedia" : "Web", url: enlace)
                    }
                }
                HStack(spacing: 8) {
                    if escapada.diaDeHoy != nil {
                        Button {
                            alPlanDeHoy()
                        } label: {
                            Label("Al plan de hoy", systemImage: "calendar.badge.plus")
                                .font(.caption.bold())
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    Button {
                        guardarIdea()
                    } label: {
                        Label("A ideas", systemImage: "lightbulb")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button(action: otra) {
                        Label("Otra", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                if let hecho = hecho {
                    Text(hecho)
                        .font(.caption.bold())
                        .foregroundStyle(.green)
                }
            }
        }
        .padding(.vertical, 4)
        .onChange(of: sitio.id) { _, _ in hecho = nil }
        // Al parar la ruleta (o al tocar otro sitio): cuánto se tarda de verdad (Apple Maps).
        .task(id: "\(sitio.id)|\(girando)") {
            guard !girando, let d = desde else { return }
            await trayectos.calcular(d, sitio.coordenada)
        }
    }

    /// Al plan de hoy, a la hora de ahora (redondeada a los 5 minutos) y ya situado en el mapa.
    private func alPlanDeHoy() {
        guard let dia = escapada.diaDeHoy else { return }
        let ahora = Date()
        let minuto = Calendar.current.component(.minute, from: ahora)
        let redondeo = (5 - minuto % 5) % 5
        var a = Actividad()
        a.escapadaId = escapada.id
        a.dia = dia
        a.nombreSitio = sitio.nombre
        a.urlSitio = sitio.enlace?.absoluteString ?? ""
        a.hora = escapada.fechaParaDia(dia).combinando(horaDe: ahora.addingTimeInterval(Double(redondeo) * 60))
        a.latitud = sitio.latitud
        a.longitud = sitio.longitud
        a.ubicacionBuscada = true
        a.direccion = sitio.direccion
        a.ambiente = sitio.tipo.ambiente
        a.creadaEn = ahora
        almacen.guardar(a, en: .actividades)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        hecho = "✓ En el plan de hoy a las \(a.hora?.formatted(date: .omitted, time: .shortened) ?? "")"
    }

    private func guardarIdea() {
        var idea = Idea()
        idea.escapadaId = escapada.id
        idea.texto = "📍 \(sitio.nombre)"
        idea.autorId = sesion.miId
        idea.creadaEn = Date()
        idea.enlace = sitio.enlace?.absoluteString ?? ""
        idea.fuente = sitio.deWikipedia ? "Wikipedia" : ""
        idea.latitud = sitio.latitud
        idea.longitud = sitio.longitud
        idea.direccion = sitio.direccion
        almacen.guardar(idea, en: .ideas)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        hecho = "✓ Guardado en las ideas (pestaña Lista)"
    }
}
