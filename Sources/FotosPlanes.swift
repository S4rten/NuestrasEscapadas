import SwiftUI
import UIKit

// ============================================================================
// FOTOS DE LOS PLANES DE UN DÍA
// Cada plan lleva una foto según su emoji (🍽️ un restaurante o un plato bien
// emplatado, 🎭 un teatro, 🎬 un cine…). Son fotos de Wikimedia Commons elegidas
// a mano (licencias libres, sin clave), las MISMAS que usa la web
// (Escapadas-web/public/js/vistas/planes.js, FOTOS_PLAN): con el mismo orden y el
// mismo cálculo, cada plan sale con la misma foto en el iPhone y en la web.
// Si la foto no carga, queda el degradado con el emoji.
// ============================================================================

enum FotosPlan {
    /// Mismo orden que en la web: si se cambia aquí, hay que cambiarlo también allí.
    static let lista: [String: [String]] = [
        "🍽️": [
            "Homard bleu rôti à la coriandre et tomate émulsionnée.jpg",
            "The Peninsula Paris' Chinese restaurant LiLi, 12 August 2014.jpg",
            "Filet de veau façon Rossini et truffe 2.JPG",
            "Restaurant room of Amantaka luxury Resort & Hotel in Luang Prabang Laos.jpg",
            "Monteux Noix de Saint-Jacques de la Côte d'Armor et ses perles de ciboulette.JPG",
            "Inside of The Greenhouse Restaurant with vertical symmetry impression at the hotel The Ritz-Carlton Millenia Singapore.jpg",
            "Pavé de veau aux morilles.jpg",
            "La Ruche, crème glacée au miel de lavande.jpg",
        ],
        "🎭": [
            "Grand Théâtre Tours - Scène et parterre.jpg",
            "London Coliseum Auditorium 2018-09-23 9.jpg",
            "Teatro de Santa Isabel, Recife, Pernambuco, Brasil.jpg",
            "Театр оперы и балета. Зал.jpg",
        ],
        "🎬": [
            "Lichtburg-Essen-Kinosaal-2025.jpg",
            "JAPANNUAL 2024 in the Filmcasino in Vienna, Austria-cinema hall ar 16to9 PNr°1226.jpg",
            "Castro Theatre, San Francisco.jpg",
        ],
        "🎵": [
            "Deichbrand Cuxhaven 2015 (60).jpg",
            "Tianjin Grand Theater Concert Hall.jpg",
            "Dülmen, Dülmener Sommer, Open-Air-Konzert, \"Look Sharp!\" -- 2018 -- 9970.jpg",
            "Rock’s Cool on stage (DSC01466).jpg",
        ],
        "🍻": [
            "Leffe blonde verre et bouteille.jpg",
            "2 Manhattan cocktails, bird's eye view.jpg",
            "Pivo Laško icecold.jpg",
            "Kaiser Bier in Österreich -01.JPG",
        ],
        "⚽": [
            "Allianz arena daylight Richard Bartz.jpg",
            "Olympiastadion at dusk.JPG",
            "Petrovskiy football stadium in SPB.jpg",
        ],
        "🎨": [
            "Galería Nacional, Londres, Inglaterra, 2014-08-11, DD 178.JPG",
            "Interior of the National Gallery Singapore.jpg",
            "Galería Nacional, Londres, Inglaterra, 2022-11-24, DD 10-12 HDR.jpg",
        ],
        "🎉": [
            "Fireworks over Ponte Vecchio.JPG",
            "Fireworks lugano 2011-2.jpg",
            "- A New Year's fireworks in central Stockholm, Sweden.jpg",
        ],
        "🏛️": [
            "Ópera, París, Francia, 2022-10-31, DD 54-56 HDR.jpg",
            "Long Room Interior, Trinity College Dublin, Ireland - Diliff.jpg",
            "Sheldonian Theatre Interior, Oxford, UK - Diliff.jpg",
            "Bóveda de la sala de entrada, Galería Nacional, Londres, Inglaterra, 2014-08-11, DD 170-172 HDR.JPG",
        ],
        "🧘": ["Paddleboard yoga.jpg"],
        "🎳": ["Bowling Alley at Manor Resort.jpg", "20251013 Cosmic bowling.jpg"],
        "📍": [
            "Toruń - Old Town by night 01.jpg",
            "Piwna Street in Warsaw - christmas lights.jpg",
            "Cologne - Panoramic Image of the old town at dusk.jpg",
        ],
    ]

    /// Como en la web: h = h * 31 + código de cada carácter, sin signo de 32 bits.
    /// (La web recorre el id por caracteres y toma el primer código UTF-16 de cada uno.)
    static func hash(_ id: String) -> UInt32 {
        var h: UInt32 = 0
        for escalar in id.unicodeScalars {
            let codigo = String(escalar).utf16.first ?? 0
            h = h &* 31 &+ UInt32(codigo)
        }
        return h
    }

    /// El archivo de Commons de la foto del plan (siempre la misma para el mismo plan).
    static func archivo(_ plan: PlanSuelto) -> String {
        let fotos = lista[plan.emoji] ?? lista["📍"] ?? []
        guard !fotos.isEmpty else { return "" }
        return fotos[Int(hash(plan.id) % UInt32(fotos.count))]
    }

    /// Lo que deja sin codificar `encodeURIComponent` de JavaScript.
    private static let sinCodificar = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"
    )

    static func codificar(_ texto: String) -> String {
        texto.addingPercentEncoding(withAllowedCharacters: sinCodificar) ?? texto
    }

    /// La foto a ese ancho (Commons la sirve ya reducida).
    static func url(_ archivo: String, ancho: Int) -> URL? {
        guard !archivo.isEmpty else { return nil }
        return URL(string: "https://commons.wikimedia.org/wiki/Special:FilePath/\(codificar(archivo))?width=\(ancho)")
    }

    /// La página de la foto en Commons (autor y licencia).
    static func pagina(_ archivo: String) -> URL? {
        guard !archivo.isEmpty else { return nil }
        return URL(string: "https://commons.wikimedia.org/wiki/File:\(codificar(archivo.replacingOccurrences(of: " ", with: "_")))")
    }
}

/// Descarga las fotos de los planes una sola vez: ya reducidas, se guardan en la caché
/// del iPhone (como las portadas de los destinos, PortadasDestino.swift), así se ven sin
/// conexión y no se vuelven a bajar en cada apertura. En memoria se quedan las últimas.
@MainActor
final class CargadorFotosPlan {
    static let compartido = CargadorFotosPlan()

    private let memoria: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 40 * 1024 * 1024
        return cache
    }()
    private var fallidas: Set<URL> = []

    func guardada(_ url: URL) -> UIImage? {
        memoria.object(forKey: url.absoluteString as NSString)
    }

    /// Clave de la foto en la caché del iPhone (no se mezcla con las de los destinos).
    nonisolated static func claveArchivo(_ url: URL) -> String {
        "plan|" + url.absoluteString
    }

    func imagen(_ url: URL) async -> UIImage? {
        if let ya = guardada(url) { return ya }
        if fallidas.contains(url) { return nil }
        let clave = Self.claveArchivo(url)

        // 1) Ya descargada otra vez (también sin conexión).
        if let lista = await Self.preparar(guardadaEn: clave) {
            poner(lista, url: url)
            return lista
        }

        // 2) De Commons: se reduce y se guarda en el iPhone.
        var peticion = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 20)
        peticion.setValue("NuestrasEscapadas/1.0 (app privada para iOS)", forHTTPHeaderField: "User-Agent")
        do {
            let (datos, respuesta) = try await URLSession.shared.data(for: peticion)
            guard (respuesta as? HTTPURLResponse)?.statusCode == 200,
                  let reducida = await ArchivoPortadas.reducir(datos),
                  let lista = await Self.preparar(reducida) else {
                if !Task.isCancelled { fallidas.insert(url) }
                return nil
            }
            ArchivoPortadas.guardar(reducida, clave: clave)
            poner(lista, url: url)
            return lista
        } catch {
            return nil      // sin conexión: se vuelve a intentar la próxima vez
        }
    }

    private func poner(_ imagen: UIImage, url: URL) {
        let coste = imagen.cgImage.map { $0.bytesPerRow * $0.height } ?? 1_000_000
        memoria.setObject(imagen, forKey: url.absoluteString as NSString, cost: coste)
    }

    /// Lee la foto guardada en el iPhone y la deja lista para dibujar, fuera del hilo principal.
    private nonisolated static func preparar(guardadaEn clave: String) async -> UIImage? {
        guard let datos = ArchivoPortadas.leer(clave: clave) else { return nil }
        return await preparar(datos)
    }

    /// Descodifica la foto fuera del hilo principal (así el desplazamiento no da tirones).
    private nonisolated static func preparar(_ datos: Data) async -> UIImage? {
        guard let imagen = UIImage(data: datos) else { return nil }
        return await imagen.byPreparingForDisplay() ?? imagen
    }
}

/// La foto del plan encima de su degradado (si no carga, queda el degradado con el emoji).
struct FotoPlan: View {
    let plan: PlanSuelto
    let ancho: Int

    @State private var imagen: UIImage? = nil

    private var url: URL? { FotosPlan.url(FotosPlan.archivo(plan), ancho: ancho) }

    var body: some View {
        Group {
            if let imagen {
                Image(uiImage: imagen)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.clear
            }
        }
        .task(id: url) {
            guard let url else { return }
            if let ya = CargadorFotosPlan.compartido.guardada(url) {
                imagen = ya
                return
            }
            let nueva = await CargadorFotosPlan.compartido.imagen(url)
            withAnimation(.easeOut(duration: 0.25)) { imagen = nueva }
        }
        .accessibilityHidden(true)
    }
}
