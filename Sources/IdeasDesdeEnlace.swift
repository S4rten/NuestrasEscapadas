import SwiftUI
import UIKit
import MapKit
import CoreLocation
import LinkPresentation
import NaturalLanguage

// ============================================================================
// IDEAS DESDE UN ENLACE (pestaña Lista › Ideas): pegáis un enlace de TikTok,
// Instagram, YouTube, Google Maps o Apple Maps y la app:
//  · Lee el texto y la portada del vídeo o la foto (TikTok y YouTube los dan
//    sin clave; Instagram y el resto, con la vista previa de enlaces de Apple).
//  · Averigua qué sitio es: el que trae el propio enlace de mapas, o el que se
//    menciona en el texto ("📍 Café X", y nombres de sitios y negocios que el
//    iPhone detecta solo, sin conexión), buscándolo cerca del destino.
//  · Lo guarda como idea con su ubicación, el enlace y una portada pequeña.
//    Al pasarla al Plan, el plan ya sale en su sitio del mapa.
// ============================================================================

enum FuenteEnlace: String {
    case tiktok = "TikTok"
    case instagram = "Instagram"
    case youtube = "YouTube"
    case googleMaps = "Google Maps"
    case appleMaps = "Apple Maps"
    case web = "Web"

    static func de(_ url: URL) -> FuenteEnlace {
        let host = (url.host ?? "").lowercased()
        let ruta = url.path.lowercased()
        if host == "tiktok.com" || host.hasSuffix(".tiktok.com") { return .tiktok }
        if host == "instagram.com" || host.hasSuffix(".instagram.com") || host == "instagr.am" { return .instagram }
        if host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtu.be" { return .youtube }
        if host == "maps.app.goo.gl" || (host == "goo.gl" && ruta.hasPrefix("/maps")) { return .googleMaps }
        if host.hasPrefix("maps.google.") || (host.contains("google.") && ruta.hasPrefix("/maps")) { return .googleMaps }
        if host == "maps.apple.com" || host == "maps.apple" || host.hasSuffix(".maps.apple.com") { return .appleMaps }
        return .web
    }

    /// Las que se analizan al pegarlas (un enlace normal se guarda como siempre).
    var esEspecial: Bool { self != .web }

    var esMapa: Bool { self == .googleMaps || self == .appleMaps }

    var emoji: String {
        switch self {
        case .tiktok: return "🎵"
        case .instagram: return "📸"
        case .youtube: return "▶️"
        case .googleMaps, .appleMaps: return "🗺️"
        case .web: return "🔗"
        }
    }

    var icono: String {
        switch self {
        case .tiktok, .youtube: return "play.circle"
        case .instagram: return "camera"
        case .googleMaps, .appleMaps: return "map"
        case .web: return "safari"
        }
    }

    /// Texto del botón para volver a abrir el enlace.
    var textoAbrir: String {
        switch self {
        case .web: return "Abrir"
        default: return rawValue
        }
    }
}

/// Lo que se ha sacado de un enlace.
struct DatosEnlace {
    var enlace: URL                             // el enlace tal cual se pegó
    var fuente: FuenteEnlace
    var titulo: String = ""                     // texto del vídeo o de la foto (o nombre del sitio)
    var autor: String = ""
    var miniatura: UIImage? = nil
    var lugarDelEnlace: LugarElegido? = nil     // el sitio que trae el propio enlace (mapas)
    var nombres: [String] = []                  // sitios que se mencionan en el texto
    var video: DatosVideoTikTok? = nil          // lo que la app ha «visto» del vídeo de TikTok (VideoTikTok.swift)
    var pistas: [PistaSitio] = []               // pistas del vídeo para buscar el sitio
}

enum LectorEnlaces {

    // MARK: Texto pegado

    /// El primer enlace de un texto (lo que se copia de Google Maps a veces lleva más texto).
    static func primerEnlace(en texto: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let rango = NSRange(texto.startIndex..., in: texto)
        for m in detector.matches(in: texto, range: rango) {
            guard let url = m.url, let esquema = url.scheme?.lowercased() else { continue }
            if esquema == "https" { return url }
            // Sin "https" (por ejemplo "maps.app.goo.gl/…"): iOS solo deja abrir conexiones seguras.
            if esquema == "http", var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                c.scheme = "https"
                return c.url ?? url
            }
        }
        return nil
    }

    /// ¿Es un enlace de TikTok, Instagram, YouTube o mapas? (Los demás se guardan como siempre.)
    static func esEnlaceEspecial(_ texto: String) -> Bool {
        guard let url = primerEnlace(en: texto) else { return false }
        return FuenteEnlace.de(url).esEspecial
    }

    /// El texto que acompaña al enlace (sin el enlace).
    static func textoSinEnlace(_ texto: String) -> String {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return texto.recortado
        }
        var limpio = texto
        let coincidencias = detector.matches(in: texto, range: NSRange(texto.startIndex..., in: texto))
        // De atrás hacia delante: así las posiciones de los anteriores no cambian.
        for m in coincidencias.reversed() {
            if let r = Range(m.range, in: limpio) {
                limpio.replaceSubrange(r, with: " ")
            }
        }
        return limpio.recortado
    }

    // MARK: Leer el enlace

    /// Lee el enlace: texto, autor, portada y el sitio (si lo trae o lo menciona).
    static func analizar(_ texto: String, escapada: Escapada) async -> DatosEnlace? {
        guard let original = primerEnlace(en: texto) else { return nil }
        let fuente = FuenteEnlace.de(original)
        var datos = DatosEnlace(enlace: original, fuente: fuente)
        let acompanante = textoSinEnlace(texto)

        // 1) Enlaces cortos (maps.app.goo.gl, vm.tiktok.com…): a dónde llevan de verdad.
        var enlaces: [URL] = [original]
        if esCorto(original) {
            enlaces += await seguirRedirecciones(original)
        }
        let completo = enlaces.last ?? original

        // 2) Mapas: el sitio viene en el propio enlace.
        if fuente.esMapa {
            var nombre = ""
            var coordenada: CLLocationCoordinate2D? = nil
            for u in enlaces {
                guard let s = sitioEnMapa(u) else { continue }
                if nombre.isEmpty { nombre = s.nombre }
                if coordenada == nil { coordenada = s.coordenada }
            }
            // Lo que se copia de Google Maps a veces lleva el nombre del sitio antes del enlace.
            if nombre.isEmpty, let primera = acompanante.split(separator: "\n").first {
                nombre = String(primera).recortado
            }
            datos.titulo = nombre
            datos.lugarDelEnlace = await lugarDelMapa(nombre: nombre, coordenada: coordenada)
            if datos.lugarDelEnlace == nil && !nombre.isEmpty {
                datos.nombres = [nombre]
            }
            return datos
        }

        // 3) Vídeos y fotos: texto, autor y portada.
        if fuente == .tiktok || fuente == .youtube, let o = await oEmbed(completo, fuente: fuente) {
            datos.titulo = o.titulo
            datos.autor = o.autor
            if let portada = o.portada {
                datos.miniatura = await descargarImagen(portada)
            }
        }
        // TikTok: lo que la página del vídeo cuenta de él (etiqueta de ubicación, texto en
        // pantalla y lo que se dice), sin descargar el vídeo (VideoTikTok.swift).
        if fuente == .tiktok, let v = await LectorTikTok.leer(completo) {
            datos.video = v
            if datos.titulo.isEmpty { datos.titulo = v.descripcion }
            if datos.miniatura == nil, let portada = v.portada {
                datos.miniatura = await descargarImagen(portada)
            }
        }
        if datos.titulo.isEmpty || datos.miniatura == nil, let vista = await vistaPrevia(completo) {
            if datos.titulo.isEmpty { datos.titulo = vista.titulo }
            if datos.miniatura == nil { datos.miniatura = vista.imagen }
        }

        // 4) Qué sitios se mencionan.
        let todoElTexto = [acompanante, datos.titulo].filter { !$0.isEmpty }.joined(separator: "\n")
        datos.nombres = nombresMencionados(en: todoElTexto, escapada: escapada)
        if let v = datos.video {
            datos.pistas = DetectiveVideo.pistas(v, textoPegado: acompanante, nombresDelTexto: datos.nombres, escapada: escapada)
        }
        return datos
    }

    /// Título corto para la idea si no se encuentra el sitio (sin hashtags ni emojis).
    static func tituloCorto(_ datos: DatosEnlace) -> String {
        let primera = datos.titulo.split(separator: "\n").first.map(String.init) ?? ""
        let palabras = primera.split(separator: " ").filter { !$0.hasPrefix("#") && !$0.hasPrefix("@") }
        var t = quitarEmojis(palabras.joined(separator: " ")).recortado
        if t.count > 60 { t = String(t.prefix(60)).recortado + "…" }
        if t.isEmpty { return "Idea de \(datos.fuente.rawValue)" }
        return t
    }

    // MARK: Redirecciones

    /// Enlaces cortos que llevan a otro sitio.
    private static func esCorto(_ u: URL) -> Bool {
        let host = (u.host ?? "").lowercased()
        let ruta = u.path.lowercased()
        return host == "maps.app.goo.gl" || host == "goo.gl" || host == "vm.tiktok.com" || host == "vt.tiktok.com"
            || (host.hasSuffix("tiktok.com") && ruta.hasPrefix("/t/")) || host == "maps.apple" || host == "instagr.am"
    }

    /// Ya se sabe todo lo necesario: no hace falta seguir (ni descargar la página entera).
    fileprivate static func esDestinoFinal(_ u: URL) -> Bool {
        let host = (u.host ?? "").lowercased()
        let ruta = u.path.lowercased()
        if host.contains("consent.") { return true }
        if host.hasSuffix("tiktok.com") && (ruta.contains("/video/") || ruta.contains("/photo/")) { return true }
        if host.contains("google.") && ruta.hasPrefix("/maps") { return true }
        if host == "maps.apple.com" { return true }
        return false
    }

    /// Las direcciones por las que pasa un enlace corto hasta llegar a su destino.
    private static func seguirRedirecciones(_ url: URL) async -> [URL] {
        var peticion = URLRequest(url: url)
        peticion.timeoutInterval = 10
        peticion.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
                          forHTTPHeaderField: "User-Agent")
        let seguidor = SeguidorRedirecciones()
        let respuesta = try? await URLSession.shared.data(for: peticion, delegate: seguidor)
        var lista = seguidor.urls
        if let final = respuesta?.1.url, lista.last != final, final != url {
            lista.append(final)
        }
        return lista
    }

    // MARK: Enlaces de mapas

    /// Nombre y coordenadas que trae un enlace de Google Maps o Apple Maps.
    static func sitioEnMapa(_ url: URL) -> (nombre: String, coordenada: CLLocationCoordinate2D?)? {
        let host = (url.host ?? "").lowercased()
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func parametro(_ nombre: String) -> String? {
            items.first { $0.name.lowercased() == nombre }?.value?.recortado
        }
        // Página de consentimiento de Google: el mapa va dentro, en "continue".
        if host.contains("consent."), let seguir = parametro("continue"), let dentro = URL(string: seguir) {
            return sitioEnMapa(dentro)
        }
        let completo = url.absoluteString.removingPercentEncoding ?? url.absoluteString

        var nombre = ""
        var coordenada: CLLocationCoordinate2D? = nil

        // Google: ".../maps/place/Nombre+del+sitio/@40.41,-3.70,17z/data=...!3d40.4153!4d-3.7074..."
        let partes = url.pathComponents
        if let i = partes.firstIndex(where: { $0 == "place" || $0 == "search" }), i + 1 < partes.count {
            let candidato = partes[i + 1].replacingOccurrences(of: "+", with: " ").recortado
            if !candidato.hasPrefix("@") { nombre = candidato }
        }
        coordenada = coordenadas(en: completo, patron: "!3d(-?[0-9]+\\.[0-9]+)!4d(-?[0-9]+\\.[0-9]+)")
            ?? coordenadas(en: completo, patron: "@(-?[0-9]+\\.[0-9]+),(-?[0-9]+\\.[0-9]+)")

        // Parámetros de Google (?q=, ?query=, ?destination=) y de Apple (?ll=, ?coordinate=, ?q=, ?name=, ?address=).
        if coordenada == nil {
            for clave in ["ll", "coordinate", "sll", "center"] {
                if let v = parametro(clave), let c = coordenadas(v) {
                    coordenada = c
                    break
                }
            }
        }
        for clave in ["q", "query", "destination", "daddr", "name"] {
            guard let v = parametro(clave), !v.isEmpty else { continue }
            if let c = coordenadas(v) {
                if coordenada == nil { coordenada = c }
            } else if nombre.isEmpty {
                nombre = v.replacingOccurrences(of: "+", with: " ")
            }
        }
        if nombre.isEmpty, let direccion = parametro("address") {
            nombre = direccion
        }
        guard !nombre.isEmpty || coordenada != nil else { return nil }
        return (nombre, coordenada)
    }

    /// "40.4153,-3.7074" -> coordenada.
    private static func coordenadas(_ texto: String) -> CLLocationCoordinate2D? {
        let partes = texto.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard partes.count == 2, let lat = Double(partes[0]), let lon = Double(partes[1]),
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    /// Coordenada con una expresión de dos números (latitud y longitud).
    private static func coordenadas(en texto: String, patron: String) -> CLLocationCoordinate2D? {
        guard let regex = try? NSRegularExpression(pattern: patron) else { return nil }
        let ns = texto as NSString
        guard let m = regex.firstMatch(in: texto, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 3,
              let lat = Double(ns.substring(with: m.range(at: 1))),
              let lon = Double(ns.substring(with: m.range(at: 2))),
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    /// El sitio exacto de un enlace de mapas: el negocio con ese nombre en ese punto
    /// o, si no aparece, el punto con su dirección.
    private static func lugarDelMapa(nombre: String, coordenada: CLLocationCoordinate2D?) async -> LugarElegido? {
        guard let c = coordenada else { return nil }       // sin coordenadas: se busca por el nombre
        if !nombre.isEmpty {
            let peticion = MKLocalSearch.Request()
            peticion.naturalLanguageQuery = nombre
            peticion.region = MKCoordinateRegion(center: c, latitudinalMeters: 600, longitudinalMeters: 600)
            if let item = try? await MKLocalSearch(request: peticion).start().mapItems.first {
                let ci = item.placemark.coordinate
                if metrosEntre(ci, c) < 300 {
                    return LugarElegido(nombre: item.name ?? nombre, direccion: direccionCorta(item),
                                        latitud: ci.latitude, longitud: ci.longitude)
                }
            }
        }
        let marcas = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude))
        let p = marcas?.first
        let calle = [p?.thoroughfare, p?.subThoroughfare].compactMap { $0 }.joined(separator: " ")
        let direccion = [calle, p?.locality ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        let titulo = nombre.isEmpty ? (p?.name ?? "Sitio del mapa") : nombre
        return LugarElegido(nombre: titulo, direccion: direccion, latitud: c.latitude, longitud: c.longitude)
    }

    // MARK: Vídeos y fotos

    /// Datos públicos de TikTok y YouTube (oEmbed: sin clave).
    private static func oEmbed(_ url: URL, fuente: FuenteEnlace) async -> (titulo: String, autor: String, portada: URL?)? {
        let base: String
        switch fuente {
        case .tiktok: base = "https://www.tiktok.com/oembed"
        case .youtube: base = "https://www.youtube.com/oembed"
        default: return nil
        }
        var c = URLComponents(string: base)
        c?.queryItems = [
            URLQueryItem(name: "url", value: url.absoluteString),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let direccion = c?.url else { return nil }
        var peticion = URLRequest(url: direccion)
        peticion.timeoutInterval = 10
        guard let resultado = try? await URLSession.shared.data(for: peticion),
              (resultado.1 as? HTTPURLResponse)?.statusCode == 200,
              let json = (try? JSONSerialization.jsonObject(with: resultado.0)) as? [String: Any] else { return nil }
        let titulo = (json["title"] as? String) ?? ""
        let autor = (json["author_name"] as? String) ?? ""
        let portada = (json["thumbnail_url"] as? String).flatMap { URL(string: $0) }
        return (titulo, autor, portada)
    }

    /// Vista previa de Apple (la misma de Mensajes): sirve para Instagram y cualquier web.
    @MainActor
    private static func vistaPrevia(_ url: URL) async -> (titulo: String, imagen: UIImage?)? {
        let proveedor = LPMetadataProvider()
        proveedor.timeout = 12
        guard let meta = try? await proveedor.startFetchingMetadata(for: url) else { return nil }
        var imagen: UIImage? = nil
        if let proveedorImagen = meta.imageProvider {
            imagen = await cargarImagen(proveedorImagen)
        }
        return (meta.title ?? "", imagen)
    }

    private static func cargarImagen(_ proveedor: NSItemProvider) async -> UIImage? {
        await withCheckedContinuation { continuacion in
            proveedor.loadObject(ofClass: UIImage.self) { objeto, _ in
                continuacion.resume(returning: objeto as? UIImage)
            }
        }
    }

    private static func descargarImagen(_ url: URL) async -> UIImage? {
        var peticion = URLRequest(url: url)
        peticion.timeoutInterval = 10
        guard let resultado = try? await URLSession.shared.data(for: peticion) else { return nil }
        return UIImage(data: resultado.0)
    }

    /// Portada pequeña en JPEG (base64) para guardarla con la idea: unos pocos KB.
    static func miniaturaBase64(_ imagen: UIImage) -> String {
        let anchoMaximo: CGFloat = 180
        let escala = min(1, anchoMaximo / max(imagen.size.width, 1))
        let tamano = CGSize(width: max(1, (imagen.size.width * escala).rounded()),
                            height: max(1, (imagen.size.height * escala).rounded()))
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        let pequena = UIGraphicsImageRenderer(size: tamano, format: formato).image { _ in
            imagen.draw(in: CGRect(origin: .zero, size: tamano))
        }
        for calidad in [0.6, 0.4, 0.25] as [CGFloat] {
            if let datos = pequena.jpegData(compressionQuality: calidad), datos.count <= 20_000 {
                return datos.base64EncodedString()
            }
        }
        return ""
    }

    // MARK: Sitios mencionados en el texto

    private static let marcas = [
        "📍", "📌", "ubicación:", "ubicacion:", "location:", "dónde:", "donde:", "dirección:", "direccion:",
        "address:", "sitio:", "lugar:", "restaurante:", "restaurant:", "where:", "spot:"
    ]

    /// Lo que va detrás de "📍" (o de "Ubicación:", "Location:"…) y los nombres de sitios y negocios
    /// que reconoce el iPhone (lenguaje natural, sin conexión). Sin la ciudad ni el país del viaje.
    static func nombresMencionados(en texto: String, escapada: Escapada) -> [String] {
        var lista: [String] = []
        let ciudad = HorarioOSM.normalizar(escapada.destino)
        let titulo = HorarioOSM.normalizar(escapada.titulo)
        let pais = escapada.paisCodigo.isEmpty ? "" : HorarioOSM.normalizar(Paises.nombre(escapada.paisCodigo))

        func anadir(_ bruto: String) {
            var t = bruto
            // Fuera hashtags, enlaces y lo que va detrás de un separador.
            for corte in ["#", "|", "•", "\n", " - ", " – ", "http"] {
                if let r = t.range(of: corte) { t = String(t[..<r.lowerBound]) }
            }
            t = t.replacingOccurrences(of: "@", with: "").replacingOccurrences(of: "_", with: " ")
            t = quitarEmojis(t).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard t.count >= 3, t.count <= 70 else { return }
            let n = HorarioOSM.normalizar(t)
            guard !n.isEmpty, n != ciudad, n != titulo, n != pais else { return }
            if !lista.contains(where: { HorarioOSM.normalizar($0) == n }) {
                lista.append(t)
            }
        }

        // 1) Lo que va detrás de 📍, "Ubicación:"…
        for marca in marcas {
            var desde = texto.startIndex
            while desde < texto.endIndex,
                  let r = texto.range(of: marca, options: [.caseInsensitive, .diacriticInsensitive], range: desde..<texto.endIndex) {
                let linea = texto[r.upperBound...].prefix { $0 != "\n" }
                anadir(String(linea.prefix(90)))
                desde = r.upperBound
            }
        }

        // 2) Nombres propios de negocios y sitios (primero los negocios: suelen ser el sitio del vídeo).
        let palabras = texto.split(whereSeparator: { $0 == " " || $0 == "\n" })
            .filter { !$0.hasPrefix("#") && !$0.hasPrefix("@") && !$0.lowercased().hasPrefix("http") }
        let limpio = palabras.joined(separator: " ")
        if !limpio.isEmpty {
            let etiquetador = NLTagger(tagSchemes: [.nameType])
            etiquetador.string = limpio
            let opciones: NLTagger.Options = [.omitPunctuation, .omitWhitespace, .joinNames]
            var lugares: [String] = []
            etiquetador.enumerateTags(in: limpio.startIndex..<limpio.endIndex, unit: .word, scheme: .nameType, options: opciones) { etiqueta, rango in
                if etiqueta == .organizationName {
                    anadir(String(limpio[rango]))
                } else if etiqueta == .placeName {
                    lugares.append(String(limpio[rango]))
                }
                return true
            }
            for l in lugares { anadir(l) }
        }
        return Array(lista.prefix(5))
    }

    /// Quita emojis (y sus modificadores) de un texto.
    static func quitarEmojis(_ texto: String) -> String {
        var escalares = String.UnicodeScalarView()
        for s in texto.unicodeScalars {
            if s.properties.isEmojiPresentation { continue }
            if s.value == 0xFE0F || s.value == 0x200D { continue }
            if s.properties.isEmoji && s.value >= 0x2100 { continue }
            escalares.append(s)
        }
        return String(escalares)
    }

    // MARK: Buscar los sitios en el mapa

    /// Busca cada nombre cerca del destino (Apple Maps) y devuelve los sitios encontrados, sin repetir.
    static func buscarSitios(_ nombres: [String], escapada: Escapada) async -> [LugarElegido] {
        let centro: CLLocationCoordinate2D? = {
            guard let lat = escapada.latitud, let lon = escapada.longitud else { return nil }
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }()
        var encontrados: [LugarElegido] = []
        for nombre in nombres.prefix(4) {
            let peticion = MKLocalSearch.Request()
            peticion.resultTypes = [.pointOfInterest, .address]
            if let c = centro {
                peticion.naturalLanguageQuery = nombre
                peticion.region = MKCoordinateRegion(center: c, latitudinalMeters: 40_000, longitudinalMeters: 40_000)
            } else {
                peticion.naturalLanguageQuery = escapada.destino.isEmpty ? nombre : "\(nombre), \(escapada.destino)"
            }
            guard let items = try? await MKLocalSearch(request: peticion).start().mapItems else { continue }
            for item in items.prefix(2) {
                let c = item.placemark.coordinate
                // Muy lejos del destino: otro sitio con el mismo nombre.
                if let centro = centro, metrosEntre(c, centro) > 80_000 { continue }
                let lugar = LugarElegido(nombre: item.name ?? nombre, direccion: direccionCorta(item),
                                         latitud: c.latitude, longitud: c.longitude)
                let repetido = encontrados.contains {
                    $0.nombre == lugar.nombre && metrosEntre($0.coordenada, lugar.coordenada) < 60
                }
                if !repetido { encontrados.append(lugar) }
            }
        }
        return encontrados
    }

    /// "Rua Augusta 24, Lisboa"
    static func direccionCorta(_ item: MKMapItem) -> String {
        let p = item.placemark
        let calle = [p.thoroughfare, p.subThoroughfare].compactMap { $0 }.joined(separator: " ")
        let partes = [calle, p.locality ?? ""].filter { !$0.isEmpty }
        if !partes.isEmpty { return partes.joined(separator: ", ") }
        return p.title ?? ""
    }
}

/// Distancia en metros entre dos puntos.
func metrosEntre(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
    CLLocation(latitude: a.latitude, longitude: a.longitude)
        .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
}

/// Apunta las direcciones por las que pasa un enlace corto y para al llegar a la buena.
private final class SeguidorRedirecciones: NSObject, URLSessionTaskDelegate {
    var urls: [URL] = []

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let u = request.url else {
            completionHandler(nil)
            return
        }
        urls.append(u)
        if LectorEnlaces.esDestinoFinal(u) || urls.count >= 6 {
            completionHandler(nil)
        } else {
            completionHandler(request)
        }
    }
}

extension Idea {
    /// La portada guardada (nil si no tiene). Se descodifica una sola vez.
    var imagenMiniatura: UIImage? {
        guard !miniatura.isEmpty, let datos = Data(base64Encoded: miniatura) else { return nil }
        return CacheImagenes.miniatura(datos, clave: "idea-\(id)-\(miniatura.count)", ladoPixeles: 132)
    }

    /// El sitio de la idea en el mapa (si se encontró).
    var lugarMapa: LugarMapa? {
        guard let lat = latitud, let lon = longitud else { return nil }
        return LugarMapa(nombre: PlanDesdeTexto.nombreYEnlace(texto).nombre, latitud: lat, longitud: lon)
    }
}

// ============================================================================
// VENTANA: IDEA DESDE UN ENLACE
// ============================================================================

struct IdeaDesdeEnlaceView: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var dismiss

    let escapada: Escapada
    let textoPegado: String

    @State private var datos: DatosEnlace? = nil
    @State private var leyendo = true
    @State private var buscandoSitios = false
    @State private var sitios: [SitioDelVideo] = []      // sitios encontrados en el mapa (con el porqué)
    @State private var elegido: LugarElegido? = nil
    @State private var busqueda = ""                      // buscar otro sitio a mano
    @State private var elegidoAMano: LugarElegido? = nil
    @State private var nombre = ""
    @State private var nombreTocado = false               // cambiado a mano: no se pisa

    private var lugarFinal: LugarElegido? { elegidoAMano ?? elegido }

    private var fuente: FuenteEnlace {
        datos?.fuente ?? LectorEnlaces.primerEnlace(en: textoPegado).map { FuenteEnlace.de($0) } ?? .web
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    cabecera
                }

                // TikTok: la etiqueta, el texto en pantalla y lo que se dice (VideoTikTok.swift).
                if let video = datos?.video {
                    Section {
                        FilasVistoEnVideo(video: video)
                    } header: {
                        Text("Lo que ha visto la app en el vídeo")
                    }
                }

                Section {
                    sitiosEncontrados
                    CampoUbicacionPlan(texto: $busqueda, elegida: $elegidoAMano, escapada: escapada) { lugar in
                        if !nombreTocado { nombre = lugar.nombre }
                    }
                } header: {
                    Text("¿Qué sitio es?")
                } footer: {
                    Text("Con el sitio, la idea sale en el mapa y, al pasarla al Plan, «Cómo llegar» os lleva a la puerta.")
                }

                Section("Nombre de la idea") {
                    TextField("Nombre", text: Binding(
                        get: { nombre },
                        set: { nombre = $0; nombreTocado = true }
                    ))
                }
            }
            .fondoPapel()
            .navigationTitle("Idea desde un enlace")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { guardar() }
                        .disabled(datos == nil || nombre.recortado.isEmpty)
                }
            }
            .task { await leer() }
        }
    }

    // MARK: Partes

    @ViewBuilder
    private var cabecera: some View {
        HStack(alignment: .top, spacing: 12) {
            if let imagen = datos?.miniatura {
                Image(uiImage: imagen)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 70, height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Text(fuente.emoji)
                    .font(.largeTitle)
                    .frame(width: 70, height: 92)
                    .background(Color(uiColor: .tertiarySystemFill))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(fuente.rawValue)
                    .font(.caption.bold())
                    .foregroundStyle(Color.accentColor)
                if leyendo {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Leyendo el enlace…")
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                } else if let d = datos {
                    if d.titulo.isEmpty {
                        Text("No se ha podido leer el texto (puede que sea privado). Buscad el sitio abajo.")
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                    } else {
                        Text(d.titulo)
                            .font(.subheadline)
                            .lineLimit(5)
                    }
                    if !d.autor.isEmpty {
                        Text("de \(d.autor)")
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                    BotonEnlace(titulo: "Ver", url: d.enlace, icono: d.fuente.icono)
                } else {
                    Text("No hay ningún enlace en lo que habéis pegado.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var sitiosEncontrados: some View {
        if buscandoSitios {
            HStack(spacing: 8) {
                ProgressView()
                Text("Buscando el sitio en el mapa…")
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
            }
        }
        ForEach(Array(sitios.enumerated()), id: \.offset) { _, s in
            let marcado = elegidoAMano == nil && elegido == s.lugar
            Button {
                elegido = s.lugar
                elegidoAMano = nil
                busqueda = ""
                if !nombreTocado { nombre = s.lugar.nombre }
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: marcado ? "checkmark.circle.fill" : "mappin.circle")
                        .foregroundStyle(marcado ? Tema.salvia : Tema.coral)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.lugar.nombre)
                            .foregroundStyle(.primary)
                        if !s.lugar.direccion.isEmpty {
                            Text(s.lugar.direccion)
                                .font(.caption)
                                .foregroundStyle(Tema.tintaSuave)
                        }
                        // Por qué cree la app que es este sitio.
                        if !s.motivos.isEmpty {
                            Text(s.motivos.joined(separator: " · "))
                                .font(.caption2)
                                .foregroundStyle(Tema.salvia)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        if elegidoAMano == nil, let l = elegido {
            Map(initialPosition: .region(MKCoordinateRegion(center: l.coordenada, latitudinalMeters: 800, longitudinalMeters: 800))) {
                Marker(l.nombre, coordinate: l.coordenada)
            }
            .id("\(l.latitud),\(l.longitud)")
            .frame(height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .allowsHitTesting(false)

            Button {
                elegido = nil
            } label: {
                Label("No es este sitio", systemImage: "xmark.circle")
                    .font(.caption)
            }
        } else if !leyendo && !buscandoSitios && sitios.isEmpty && elegidoAMano == nil {
            Text("No se ha encontrado el sitio en el texto. Buscadlo aquí debajo o guardad la idea sin ubicación.")
                .font(.caption)
                .foregroundStyle(Tema.tintaSuave)
        }
    }

    // MARK: Lógica

    private func leer() async {
        guard datos == nil else { return }
        leyendo = true
        let resultado = await LectorEnlaces.analizar(textoPegado, escapada: escapada)
        datos = resultado
        leyendo = false
        guard let d = resultado else { return }
        if let l = d.lugarDelEnlace {
            sitios = [SitioDelVideo(lugar: l, motivos: ["🗺️ Viene en el enlace del mapa"], puntos: 100)]
            elegido = l
        } else if d.video != nil || !d.nombres.isEmpty {
            buscandoSitios = true
            var encontrados: [SitioDelVideo] = []
            // TikTok: con todo lo que ha visto la app (etiqueta, pantalla, descripción, lo que se dice).
            if let v = d.video {
                encontrados = await DetectiveVideo.buscar(v, pistas: d.pistas, escapada: escapada)
            }
            // Lo de siempre: los nombres que se mencionan en el texto.
            if encontrados.isEmpty && !d.nombres.isEmpty {
                encontrados = await LectorEnlaces.buscarSitios(d.nombres, escapada: escapada).map {
                    SitioDelVideo(lugar: $0, motivos: ["📝 Se menciona en el texto"], puntos: 40)
                }
            }
            sitios = encontrados
            buscandoSitios = false
            // El primero es el más seguro; se puede cambiar o quitar.
            if elegidoAMano == nil { elegido = sitios.first?.lugar }
        }
        if !nombreTocado {
            nombre = lugarFinal?.nombre ?? LectorEnlaces.tituloCorto(d)
        }
    }

    private func guardar() {
        guard let d = datos else { return }
        let n = nombre.recortado.isEmpty ? LectorEnlaces.tituloCorto(d) : nombre.recortado
        var idea = Idea()
        idea.escapadaId = escapada.id
        idea.texto = lugarFinal != nil ? "📍 \(n)" : n
        idea.autorId = sesion.miId
        idea.creadaEn = Date()
        idea.enlace = d.enlace.absoluteString
        idea.fuente = d.fuente.rawValue
        if let l = lugarFinal {
            idea.latitud = l.latitud
            idea.longitud = l.longitud
            idea.direccion = l.direccion
        }
        if let imagen = d.miniatura {
            idea.miniatura = LectorEnlaces.miniaturaBase64(imagen)
        }
        almacen.guardar(idea, en: .ideas)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }
}
