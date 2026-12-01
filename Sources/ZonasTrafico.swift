import SwiftUI
import CoreLocation

// ============================================================================
// ZONAS PROHIBIDAS PARA EL COCHE (en la revisión del viaje, si vais en coche):
//  · ZTL de Italia (y de otros sitios): cascos históricos donde las cámaras
//    multan solas al entrar sin permiso, también a los coches de alquiler.
//  · Zonas de bajas emisiones: ZBE de España (según la etiqueta de la DGT de
//    vuestro coche, en Ajustes › Vuestro coche), Crit'Air de Francia, pegatina
//    verde de Alemania, registro previo en Bélgica…
//  · Viñetas y peajes electrónicos del país (Suiza, Austria, Portugal…).
// Las zonas salen de OpenStreetMap (servicio Overpass, gratis): se mira si el
// alojamiento, la oficina del coche o el centro del destino caen dentro de una
// zona marcada como «low_emission_zone» o «limited_traffic_zone». Se guarda en
// el iPhone 30 días.
// «Vais en coche» = hay un coche de alquiler o no hay ni vuelos ni trenes.
// ============================================================================

struct ZonaTrafico: Codable, Hashable {
    let nombre: String
    let esZTL: Bool                         // tráfico limitado (si no, bajas emisiones)
    let especialProteccion: Bool            // ZBE de especial protección (Centro de Madrid…)
}

/// Etiqueta medioambiental de la DGT del coche propio (para las ZBE de España).
enum EtiquetaDGT: String, CaseIterable, Identifiable {
    case desconocida, sinEtiqueta, b, c, eco, cero

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .desconocida: return "No lo sé"
        case .sinEtiqueta: return "Sin etiqueta"
        case .b: return "B (amarilla)"
        case .c: return "C (verde)"
        case .eco: return "ECO"
        case .cero: return "0 (azul)"
        }
    }

    static let claveAjuste = "escapadas_etiqueta_coche"

    static var actual: EtiquetaDGT {
        EtiquetaDGT(rawValue: UserDefaults.standard.string(forKey: claveAjuste) ?? "") ?? .desconocida
    }
}

@MainActor
final class ZonasTrafico: ObservableObject {
    static let compartido = ZonasTrafico()

    private struct Guardado: Codable {
        let zonas: [ZonaTrafico]
        let fecha: Date
    }

    /// Por punto ("lat,lon" con 4 decimales). Sin entrada = aún sin consultar.
    @Published private(set) var porPunto: [String: [ZonaTrafico]] = [:]
    @Published private(set) var consultando = false
    /// Posición de cada alojamiento (por su dirección), para no buscarla otra vez.
    @Published private(set) var coordenadasAlojamiento: [String: CLLocationCoordinate2D] = [:]
    private var fechas: [String: Date] = [:]
    private var direccionesProbadas: Set<String> = []
    private let claveCache = "escapadas_zonas_trafico_v1"

    init() {
        if let datos = UserDefaults.standard.data(forKey: claveCache),
           let guardado = try? JSONDecoder().decode([String: Guardado].self, from: datos) {
            let limite = Date().addingTimeInterval(-30 * 24 * 3600)
            for (clave, g) in guardado where g.fecha > limite {
                porPunto[clave] = g.zonas
                fechas[clave] = g.fecha
            }
        }
    }

    static func clave(_ c: CLLocationCoordinate2D) -> String {
        String(format: "%.4f,%.4f", c.latitude, c.longitude)
    }

    func zonas(_ c: CLLocationCoordinate2D) -> [ZonaTrafico]? {
        porPunto[Self.clave(c)]
    }

    // MARK: Qué puntos se miran

    /// Alojamientos, oficinas del coche y el centro del destino (solo si vais en coche).
    func cargar(para e: Escapada, almacen: Almacen) async {
        guard almacen.vaisEnCoche(e), !consultando else { return }
        consultando = true
        defer { consultando = false }

        var puntos: [CLLocationCoordinate2D] = []
        if let lat = e.latitud, let lon = e.longitud {
            puntos.append(CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }
        for h in almacen.alojamientosDe(e.id) {
            if let c = await coordenadas(de: h, destino: e.destino) { puntos.append(c) }
        }
        for c in almacen.cochesDe(e.id) {
            if let lat = c.latRecogida, let lon = c.lonRecogida {
                puntos.append(CLLocationCoordinate2D(latitude: lat, longitude: lon))
            }
            if !c.mismoSitio, let lat = c.latDevolucion, let lon = c.lonDevolucion {
                puntos.append(CLLocationCoordinate2D(latitude: lat, longitude: lon))
            }
        }
        for p in puntos where porPunto[Self.clave(p)] == nil {
            if let z = await consultar(p) {
                porPunto[Self.clave(p)] = z
                fechas[Self.clave(p)] = Date()
                guardar()
            }
        }
    }

    /// La posición del alojamiento: por su dirección (o su nombre y el destino).
    func coordenadas(de h: Alojamiento, destino: String) async -> CLLocationCoordinate2D? {
        let direccion = h.direccion.recortado
        let nombre = h.nombre.recortado
        guard !direccion.isEmpty || !nombre.isEmpty else { return nil }
        let texto = direccion.isEmpty ? "\(nombre), \(destino)" : direccion
        if let c = coordenadasAlojamiento[texto] { return c }
        guard !direccionesProbadas.contains(texto) else { return nil }
        direccionesProbadas.insert(texto)
        let marcas = try? await CLGeocoder().geocodeAddressString(texto)
        guard let c = marcas?.first?.location?.coordinate else { return nil }
        coordenadasAlojamiento[texto] = c
        return c
    }

    /// Las zonas de OpenStreetMap que contienen el punto. nil = no se pudo preguntar.
    private func consultar(_ c: CLLocationCoordinate2D) async -> [ZonaTrafico]? {
        let consulta = String(format: "[out:json][timeout:25];is_in(%.6f,%.6f)->.a;area.a[\"boundary\"~\"^(low_emission_zone|limited_traffic_zone)$\"];out tags;", c.latitude, c.longitude)
        for servidor in ["https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter"] {
            var comps = URLComponents(string: servidor)
            comps?.queryItems = [URLQueryItem(name: "data", value: consulta)]
            guard let url = comps?.url else { continue }
            var peticion = URLRequest(url: url)
            peticion.timeoutInterval = 40
            peticion.setValue("NuestrasEscapadas/1.0 (app privada para iOS)", forHTTPHeaderField: "User-Agent")
            guard let respuesta = try? await URLSession.shared.data(for: peticion),
                  (respuesta.1 as? HTTPURLResponse)?.statusCode == 200,
                  let json = (try? JSONSerialization.jsonObject(with: respuesta.0)) as? [String: Any],
                  let elementos = json["elements"] as? [[String: Any]] else { continue }
            var zonas: [ZonaTrafico] = []
            for el in elementos {
                guard let tags = el["tags"] as? [String: Any] else { continue }
                let tipo = (tags["boundary"] as? String) ?? ""
                let nombre = (tags["name:es"] as? String) ?? (tags["name"] as? String)
                    ?? (tags["short_name"] as? String) ?? (tags["alt_name"] as? String) ?? ""
                let n = HorarioOSM.normalizar(nombre)
                let zona = ZonaTrafico(
                    nombre: nombre.isEmpty ? (tipo == "limited_traffic_zone" ? "zona de tráfico limitado" : "zona de bajas emisiones") : nombre,
                    esZTL: tipo == "limited_traffic_zone",
                    especialProteccion: n.contains("especial proteccion")
                )
                if !zonas.contains(zona) { zonas.append(zona) }
            }
            return zonas
        }
        return nil
    }

    private func guardar() {
        var todo: [String: Guardado] = [:]
        for (clave, zonas) in porPunto {
            todo[clave] = Guardado(zonas: zonas, fecha: fechas[clave] ?? Date())
        }
        if let datos = try? JSONEncoder().encode(todo) {
            UserDefaults.standard.set(datos, forKey: claveCache)
        }
    }

    // MARK: Consejos por país

    static func consejoZTL(pais: String) -> String {
        switch pais {
        case "IT":
            return "En Italia las cámaras de las ZTL multan solas al entrar sin permiso, también a los coches de alquiler (que además cobran una comisión por pasaros la multa). Si el alojamiento está dentro, pedidle que comunique vuestra matrícula antes de llegar, o dejad el coche en un parking de fuera."
        default:
            return "Solo pueden entrar residentes y vehículos autorizados: entrar sin permiso suele acabar en multa. Preguntad al alojamiento cómo llegar o dejad el coche fuera."
        }
    }

    static func consejoBajasEmisiones(pais: String, especialProteccion: Bool) -> String {
        switch pais {
        case "ES":
            if especialProteccion {
                return "Es de especial protección: con etiqueta C o B solo se puede entrar para ir a un parking público o al alojamiento (si os registra). Con ECO o 0, sí."
            }
            switch EtiquetaDGT.actual {
            case .desconocida:
                return "Depende de la etiqueta de la DGT de vuestro coche: sin etiqueta, en la mayoría no se puede entrar. Ponedla en Ajustes › Vuestro coche y la revisión os dirá más."
            case .sinEtiqueta:
                return "Vuestro coche no tiene etiqueta de la DGT: en la mayoría de las ZBE no puede entrar y os pueden multar. Mirad las normas del ayuntamiento o dejadlo en un parking de fuera."
            case .b:
                return "Con etiqueta B (amarilla), cada vez más ZBE no dejan entrar o solo en algunos horarios. Mirad las normas del ayuntamiento antes de ir."
            case .c:
                return "Con etiqueta C (verde) podéis entrar en casi todas las ZBE, salvo en las de especial protección."
            case .eco, .cero:
                return "Con etiqueta \(EtiquetaDGT.actual == .eco ? "ECO" : "0") podéis entrar sin problema."
            }
        case "FR":
            return "Hace falta la pegatina Crit'Air en el parabrisas, también con coches extranjeros. Solo se pide en la web oficial (certificat-air.gouv.fr) y llega por correo: pedidla con tiempo."
        case "DE":
            return "Hace falta la pegatina verde (Umweltplakette), también con coches extranjeros. Se consigue en estaciones de ITV como TÜV o DEKRA, o por internet antes de ir."
        case "BE":
            return "Los coches con matrícula extranjera tienen que registrarse antes (gratis) en la web de la zona; si no, hay multa."
        case "NL":
            return "Los diésel más antiguos no pueden entrar (depende de la norma Euro del coche). Mirad la web de la ciudad."
        case "GB":
            return "Si el coche no cumple las normas de emisiones, hay que pagar un cargo diario. Con un coche extranjero, conviene registrarlo antes en la web oficial."
        case "IT":
            return "Zona con limitaciones o de pago para entrar en coche (como el Area C de Milán). Mirad las normas de la ciudad antes de entrar."
        default:
            return "Los coches que más contaminan no pueden entrar o tienen que pagar. Mirad las normas de la ciudad antes de ir."
        }
    }

    /// Viñetas, peajes y normas del país para ir en coche (nil = nada especial).
    static func conducirEn(pais: String) -> String? {
        switch pais {
        case "CH": return "Para las autopistas hace falta la viñeta (40 CHF, vale todo el año), en pegatina o digital (e-vignette, en la web oficial)."
        case "AT": return "Para las autopistas hace falta la viñeta (Vignette). La digital, comprada por internet, empieza a valer 18 días después; la de pegatina, en gasolineras cerca de la frontera, vale al momento."
        case "SI": return "Para las autopistas hace falta la e-viñeta (e-vinjeta), en la web oficial de DARS."
        case "CZ": return "Para las autopistas hace falta la e-viñeta (dálniční známka), en la web oficial edalnice.cz."
        case "SK": return "Para las autopistas hace falta la e-viñeta, en la web oficial eznamka.sk."
        case "HU": return "Para las autopistas hace falta la e-viñeta (e-matrica)."
        case "RO": return "Para las carreteras nacionales hace falta la rovinieta (viñeta electrónica)."
        case "BG": return "Para las carreteras hace falta la e-viñeta (en la web oficial de BG TOLL)."
        case "PT": return "Muchas autopistas solo tienen peaje electrónico: con coche de alquiler, pedid el dispositivo de peaje (Via Verde); con el vuestro, registrad la matrícula al entrar en el país (EasyToll) o comprad un TollCard."
        case "IT": return "Casi todos los cascos históricos son ZTL: las cámaras multan solas al entrar sin permiso. No entréis con el coche en el centro si el alojamiento no os ha registrado."
        case "FR": return "Las autopistas tienen peaje (se paga con tarjeta) y en algunas ciudades hace falta la pegatina Crit'Air."
        case "DE": return "Las autopistas son gratis, pero para entrar en el centro de muchas ciudades hace falta la pegatina verde (Umweltplakette)."
        default: return nil
        }
    }
}

extension Almacen {
    /// Vais en coche: hay un coche de alquiler, o el viaje no tiene ni vuelos ni trenes.
    func vaisEnCoche(_ e: Escapada) -> Bool {
        !cochesDe(e.id).isEmpty || (!e.tieneVuelos && !e.tieneTrenes && vuelosDe(e.id).isEmpty && trenesDe(e.id).isEmpty)
    }

    /// Puntos de la revisión del viaje (se suman a los de RevisionViaje.swift).
    func revisarZonasTrafico(_ e: Escapada) -> ResultadoRevision {
        var r = ResultadoRevision()
        guard vaisEnCoche(e), !e.yaVivida else { return r }
        let servicio = ZonasTrafico.compartido
        let pais = e.paisCodigo.uppercased()
        var yaDichas: Set<String> = []

        // Alojamientos dentro de una zona.
        for h in alojamientosDe(e.id) {
            let direccion = h.direccion.recortado.isEmpty ? "\(h.nombre.recortado), \(e.destino)" : h.direccion.recortado
            guard let c = servicio.coordenadasAlojamiento[direccion], let zonas = servicio.zonas(c) else { continue }
            let nombreAloj = h.nombre.recortado.isEmpty ? "El alojamiento" : h.nombre
            for z in zonas {
                yaDichas.insert(z.nombre)
                if z.esZTL {
                    r.puntos.append(PuntoRevision(
                        id: "ztl-\(h.id)-\(HorarioOSM.normalizar(z.nombre))", nivel: .importante, icono: "🚫",
                        titulo: "\(nombreAloj) está dentro de una ZTL",
                        detalle: "«\(z.nombre)». \(ZonasTrafico.consejoZTL(pais: pais))",
                        accion: AccionRevision(titulo: "Ver el alojamiento", hoja: .alojamiento(h))))
                } else {
                    r.puntos.append(PuntoRevision(
                        id: "zbe-\(h.id)-\(HorarioOSM.normalizar(z.nombre))", nivel: .revisar, icono: "🌿",
                        titulo: "\(nombreAloj) está en una zona de bajas emisiones",
                        detalle: "«\(z.nombre)». \(ZonasTrafico.consejoBajasEmisiones(pais: pais, especialProteccion: z.especialProteccion))"))
                }
            }
        }

        // Oficinas del coche de alquiler dentro de una ZTL.
        for c in cochesDe(e.id) {
            guard let lat = c.latRecogida, let lon = c.lonRecogida,
                  let zonas = servicio.zonas(CLLocationCoordinate2D(latitude: lat, longitude: lon)) else { continue }
            for z in zonas where z.esZTL {
                yaDichas.insert(z.nombre)
                r.puntos.append(PuntoRevision(
                    id: "ztl-coche-\(c.id)", nivel: .revisar, icono: "🚫",
                    titulo: "La oficina del coche está dentro de una ZTL",
                    detalle: "«\(z.nombre)». Preguntad a la empresa por dónde salir sin entrar en la zona restringida."))
            }
        }

        // El centro del destino (lo que no se haya dicho ya).
        if let lat = e.latitud, let lon = e.longitud,
           let zonas = servicio.zonas(CLLocationCoordinate2D(latitude: lat, longitude: lon)) {
            let nuevas = zonas.filter { !yaDichas.contains($0.nombre) }
            if !nuevas.isEmpty {
                let hayZTL = nuevas.contains { $0.esZTL }
                let nombres = nuevas.map { "«\($0.nombre)»" }.joined(separator: ", ")
                let consejo = hayZTL
                    ? ZonasTrafico.consejoZTL(pais: pais)
                    : ZonasTrafico.consejoBajasEmisiones(pais: pais, especialProteccion: nuevas.contains { $0.especialProteccion })
                r.puntos.append(PuntoRevision(
                    id: "zonas-centro-\(e.id)", nivel: .info, icono: hayZTL ? "🚫" : "🌿",
                    titulo: hayZTL ? "El centro de \(RegalosTipicos.lugar(e)) tiene zona de tráfico limitado" : "\(RegalosTipicos.lugar(e)) tiene zona de bajas emisiones",
                    detalle: "\(nombres). \(consejo)"))
            } else if zonas.isEmpty && yaDichas.isEmpty && !servicio.consultando {
                r.correctos.append("Sin zonas restringidas para el coche en el centro (según OpenStreetMap)")
            }
        }

        // Viñetas, peajes y normas del país.
        if let texto = ZonasTrafico.conducirEn(pais: pais) {
            r.puntos.append(PuntoRevision(
                id: "conducir-\(pais)", nivel: .info, icono: "🛣️",
                titulo: "Conducir en \(Paises.nombre(pais))", detalle: texto))
        }
        return r
    }
}

// ============================================================================
// AJUSTES › VUESTRO COCHE (la etiqueta de la DGT, para las ZBE de España)
// ============================================================================

struct SeccionVuestroCoche: View {
    @AppStorage(EtiquetaDGT.claveAjuste) private var etiqueta = EtiquetaDGT.desconocida.rawValue

    var body: some View {
        Section {
            Picker("Etiqueta de la DGT", selection: $etiqueta) {
                ForEach(EtiquetaDGT.allCases) { e in
                    Text(e.nombre).tag(e.rawValue)
                }
            }
        } header: {
            Text("Vuestro coche")
        } footer: {
            Text("Para avisaros de las zonas de bajas emisiones (ZBE) cuando vais en vuestro coche. Está en la pegatina del parabrisas o en la web de la DGT con la matrícula. Se guarda solo en este iPhone.")
        }
    }
}
