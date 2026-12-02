import SwiftUI

// ============================================================================
// CATÁLOGO DE SELLOS
// Qué sello le toca a cada escapada:
//  1. Si el destino es una ciudad del catálogo (y el país cuadra) → su sello.
//  2. Si no, y se sabe el país → sello genérico del país con la ciudad debajo.
//  3. Si no se sabe nada del país → sello genérico con la ciudad de título.
// Los monumentos se dibujan en una caja de 100 × 80 (ver Sellos.swift).
// ============================================================================

struct CiudadSello {
    let nombre: String
    let alias: [String]
    let pais: String                // ISO (ES, IT…)
    let forma: FormaSello
    let tinta: TintaSello
    let dibujo: DibujoMonumento?    // detallada
    let simbolo: String?            // sencilla

    var clave: String { "ciudad-" + CatalogoSellos.normalizar(nombre) }
    var esDetallada: Bool { dibujo != nil }
}

enum CatalogoSellos {

    // MARK: Buscar el sello de una escapada

    static func sello(para e: Escapada) -> Sello? {
        let ciudadTexto = ServicioPortadas.tituloBusqueda(e.destino)
        let pais = e.paisCodigo.recortado.uppercased()
        let semilla = Self.semilla(e.id)

        if let ciudad = ciudad(destino: e.destino, pais: pais) {
            return Sello(clave: ciudad.clave, titulo: ciudad.nombre, subtitulo: nil,
                         fecha: fechaCompleta(e.fechaInicio), forma: ciudad.forma, tinta: ciudad.tinta,
                         dibujo: ciudad.dibujo, simbolo: ciudad.simbolo, semilla: semilla)
        }
        if !pais.isEmpty {
            let nombrePais = Locale(identifier: "es_ES").localizedString(forRegionCode: pais) ?? pais
            let mismo = normalizar(nombrePais) == normalizar(ciudadTexto)
            return Sello(clave: "pais-" + pais, titulo: nombrePais,
                         subtitulo: (ciudadTexto.isEmpty || mismo) ? nil : ciudadTexto,
                         fecha: ano(e.fechaInicio), forma: .perforado, tinta: tintaPais(pais),
                         dibujo: nil, simbolo: simbolosPais[pais] ?? "globe.europe.africa", semilla: semilla)
        }
        guard !ciudadTexto.isEmpty else { return nil }
        return Sello(clave: "lugar-" + normalizar(ciudadTexto), titulo: ciudadTexto, subtitulo: nil,
                     fecha: ano(e.fechaInicio), forma: .perforado, tinta: tintaPais(ciudadTexto),
                     dibujo: nil, simbolo: "globe.europe.africa", semilla: semilla)
    }

    /// La ciudad del catálogo para ese destino («Roma, Italia» → Roma). Si el viaje
    /// tiene país y no es el de la ciudad (Mérida de México), no vale.
    static func ciudad(destino: String, pais: String) -> CiudadSello? {
        let completo = normalizar(destino)
        let primero = normalizar(ServicioPortadas.tituloBusqueda(destino))
        guard let c = indice[primero] ?? indice[completo] else { return nil }
        let p = pais.recortado.uppercased()
        if !p.isEmpty && p != c.pais { return nil }
        return c
    }

    /// Minúsculas, sin tildes y sin espacios de sobra.
    static func normalizar(_ t: String) -> String {
        t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            .lowercased()
            .split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "\n" })
            .joined(separator: " ")
    }

    /// djb2: la misma escapada da siempre la misma semilla.
    static func semilla(_ t: String) -> UInt64 {
        var h: UInt64 = 5381
        for b in t.utf8 { h = (h &<< 5) &+ h &+ UInt64(b) }
        return h
    }

    static func fechaCompleta(_ fecha: Date) -> String {
        let c = Calendar.current.dateComponents([.day, .month, .year], from: fecha)
        return String(format: "%02d.%02d.%04d", c.day ?? 1, c.month ?? 1, c.year ?? 2000)
    }

    static func ano(_ fecha: Date) -> String {
        String(Calendar.current.component(.year, from: fecha))
    }

    private static func tintaPais(_ texto: String) -> TintaSello {
        let todas = TintaSello.allCases
        return todas[Int(semilla(texto) % UInt64(todas.count))]
    }

    static let indice: [String: CiudadSello] = {
        var d: [String: CiudadSello] = [:]
        for c in ciudades {
            d[normalizar(c.nombre)] = c
            for a in c.alias { d[normalizar(a)] = c }
        }
        return d
    }()

    // MARK: Constructores

    private static func detallada(_ nombre: String, _ pais: String, _ forma: FormaSello, _ tinta: TintaSello,
                                  alias: [String] = [], trazos: String, finos: String = "",
                                  circulos: [CirculoSello] = []) -> CiudadSello {
        CiudadSello(nombre: nombre, alias: alias, pais: pais, forma: forma, tinta: tinta,
                    dibujo: DibujoMonumento(trazos: trazos, finos: finos, circulos: circulos), simbolo: nil)
    }

    /// Forma y tinta salen del nombre (siempre las mismas).
    private static func sencilla(_ nombre: String, _ pais: String, _ simbolo: String,
                                 alias: [String] = []) -> CiudadSello {
        let h = semilla(nombre)
        let formas: [FormaSello] = [.circulo, .redondeado, .octogono, .hexagono]
        let tintas = TintaSello.allCases
        return CiudadSello(nombre: nombre, alias: alias, pais: pais,
                           forma: formas[Int(h % 4)], tinta: tintas[Int((h / 4) % UInt64(tintas.count))],
                           dibujo: nil, simbolo: simbolo)
    }

    // MARK: Las ciudades

    static let ciudades: [CiudadSello] = detalladas + sencillas

    static let detalladas: [CiudadSello] = [
        detallada("Madrid", "ES", .circulo, .rojo,
                  trazos: "M38 28 L50 16 L62 28 M26 28 H74 V36 H26 Z M0 36 H100 V42 H0 Z M4 42 H96 V80 H4 Z M26 80 V60 Q32 52 38 60 V80 M44 80 V56 Q50 48 56 56 V80 M62 80 V60 Q68 52 74 60 V80 M8 60 H16 V80 H8 Z M84 60 H92 V80 H84 Z",
                  finos: "M80.9 23.2 L89.9 12.5 M66.4 14.9 L71.2 3 M50 12 V2 M33.6 14.9 L28.8 3 M19.1 23.2 L10.1 12.5 M20 46 V54 M80 46 V54 M42 46 V52 M58 46 V52"),
        detallada("Barcelona", "ES", .hexagono, .turquesa,
                  trazos: "M20 58 V36 Q24 14 28 36 V58 M34 58 V28 Q38 4 42 28 V58 M58 58 V28 Q62 4 66 28 V58 M72 58 V36 Q76 14 80 36 V58 M45 58 V20 Q50 -6 55 20 V58 M14 80 V58 H86 V80 M42 80 V66 Q50 54 58 66 V80",
                  finos: "M24 40 V54 M38 30 V54 M62 30 V54 M76 40 V54 M50 24 V54 M18 64 V74 M26 64 V74 M74 64 V74 M82 64 V74",
                  circulos: [CirculoSello(38, 13, 1.5), CirculoSello(62, 13, 1.5), CirculoSello(24, 22, 1.2), CirculoSello(76, 22, 1.2), CirculoSello(50, 4, 1.5)]),
        detallada("Sevilla", "ES", .redondeado, .ocre, alias: ["Seville"],
                  trazos: "M40 80 V30 H60 V80 M42 30 V18 H58 V30 M45 18 V10 H55 V18 M46 10 Q50 3 54 10 M50 6 V0 M14 80 V66 M86 80 V68",
                  finos: "M46 48 V40 Q50 36 54 40 V48 M46 64 V58 M54 64 V58 M44 28 V23 M50 28 V21 M56 28 V23 M40 34 H60 M64 80 V70 H80 V80 M20 80 V72 H36 V80",
                  circulos: [CirculoSello(14, 59, 7), CirculoSello(86, 61, 7)]),
        detallada("Granada", "ES", .octogono, .granate,
                  trazos: "M6 80 V24 H94 V80 M2 24 L50 12 L98 24 M12 80 V52 Q12 38 24 38 Q36 38 36 52 V80 M40 80 V52 Q40 30 50 30 Q60 30 60 52 V80 M64 80 V52 Q64 38 76 38 Q88 38 88 52 V80",
                  finos: "M10 28 H90 M44 20 H56 M24 32 V35 M50 22 V26 M76 32 V35 M8 80 V30 M92 80 V30"),
        detallada("París", "FR", .octogono, .pizarra, alias: ["Paris"],
                  trazos: "M30 80 Q42 56 46 30 L48 8 M70 80 Q58 56 54 30 L52 8 M50 8 V0 M36 80 Q50 62 64 80 M37 54 H63 V58 H37 Z M44 29 H56 V32 H44 Z M47 8 H53 V10 H47 Z",
                  finos: "M42 58 L50 68 L58 58 M46 32 L54 52 M54 32 L46 52 M47.5 12 L52.5 28 M52.5 12 L47.5 28 M8 80 Q12 72 16 80 M84 80 Q88 72 92 80"),
        detallada("Roma", "IT", .redondeado, .morado, alias: ["Rome"],
                  trazos: "M0 80 V44 Q50 30 86 33 L90 38 L94 34 L97 40 L100 39 V80 Z M4 80 V74 Q9 68 14 74 V80 M17 80 V74 Q22 68 27 74 V80 M30 80 V74 Q35 68 40 74 V80 M43 80 V74 Q48 68 53 74 V80 M56 80 V74 Q61 68 66 74 V80 M69 80 V74 Q74 68 79 74 V80 M82 80 V74 Q87 68 92 74 V80",
                  finos: "M0 56 Q50 46 100 54 M0 68 Q50 61 100 67 M5 65 V61 Q9 57 13 61 V65 M18 64 V60 Q22 56 26 60 V64 M31 63 V59 Q35 55 39 59 V63 M44 63 V59 Q48 55 52 59 V63 M57 63 V59 Q61 55 65 59 V63 M70 63 V59 Q74 55 78 59 V63 M83 64 V60 Q87 56 91 60 V64 M8 49 V45 M20 46 V42 M32 44 V40 M44 43 V39 M56 43 V39 M68 43 V39"),
        detallada("Florencia", "IT", .circulo, .granate, alias: ["Firenze", "Florence"],
                  trazos: "M28 50 Q30 18 50 16 Q70 18 72 50 Z M46 16 V8 H54 V16 M50 8 V2 M24 50 H76 V58 H24 Z M14 58 H80 V80 H14 Z M84 80 V22 H94 V80",
                  finos: "M50 16 V50 M38 20 Q36 34 37 50 M62 20 Q64 34 63 50 M22 66 V74 M32 66 V74 M42 66 V74 M52 66 V74 M62 66 V74 M72 66 V74 M86 30 H92 M86 44 H92 M86 58 H92 M84 22 L89 16 L94 22"),
        detallada("Venecia", "IT", .hexagono, .verde, alias: ["Venezia", "Venice"],
                  trazos: "M4 58 Q50 26 96 58 M18 58 Q50 40 82 58 M4 58 H18 M82 58 H96 M10 72 Q48 82 86 70 L92 64 M10 72 L6 66",
                  finos: "M34 41 V33 L42 27 L50 33 L58 27 L66 33 V41 M60 72 V62 M60 64 L70 76 M57 62 H63 M0 78 Q6 75 12 78 T24 78 T36 78 T48 78 T60 78 T72 78 T84 78 T96 78",
                  circulos: [CirculoSello(60, 59.5, 2.5)]),
        detallada("Londres", "GB", .redondeado, .rojo, alias: ["London"],
                  trazos: "M40 80 V30 H60 V80 M41 30 V14 H59 V30 M41 14 L50 0 L59 14 M60 80 V52 H100 V80",
                  finos: "M44 80 V36 M56 80 V36 M40 44 H60 M40 58 H60 M50 22 V18 M50 22 L53 23 M66 60 V68 M74 60 V68 M82 60 V68 M90 60 V68 M60 52 L64 46 L68 52 M76 52 L80 46 L84 52 M92 52 L96 46 L100 52 M0 80 V64 H20 V80 M4 64 L10 58 L16 64",
                  circulos: [CirculoSello(50, 22, 6)]),
        detallada("Ámsterdam", "NL", .hexagono, .ocre, alias: ["Amsterdam"],
                  trazos: "M8 66 V36 H11 V31 H14 V26 H22 V31 H25 V36 H28 V66 M30 66 V30 Q34 30 34 24 Q40 14 46 24 Q46 30 50 30 V66 M52 66 V32 H55 V27 H58 V20 H66 V27 H69 V32 H72 V66 M74 66 V34 L84 22 L94 34 V66 M2 66 H98",
                  finos: "M12 42 h4 v6 h-4 z M20 42 h4 v6 h-4 z M12 54 h4 v6 h-4 z M20 54 h4 v6 h-4 z M34 42 h4 v6 h-4 z M42 42 h4 v6 h-4 z M34 54 h4 v6 h-4 z M42 54 h4 v6 h-4 z M56 42 h4 v6 h-4 z M64 42 h4 v6 h-4 z M56 54 h4 v6 h-4 z M64 54 h4 v6 h-4 z M78 42 h4 v6 h-4 z M86 42 h4 v6 h-4 z M78 54 h4 v6 h-4 z M86 54 h4 v6 h-4 z M2 72 q6 -4 12 0 t12 0 t12 0 t12 0 t12 0 t12 0 t12 0 t12 0 M8 78 q6 -4 12 0 t12 0 t12 0 t12 0 t12 0 t12 0 t12 0"),
        detallada("Berlín", "DE", .octogono, .pizarra, alias: ["Berlin"],
                  trazos: "M4 34 H96 V42 H4 Z M30 26 H70 V34 H30 Z M44 26 V20 L50 14 L56 20 V26 M6 42 V80 M10 42 V80 M23 42 V80 M27 42 V80 M40 42 V80 M44 42 V80 M56 42 V80 M60 42 V80 M73 42 V80 M77 42 V80 M90 42 V80 M94 42 V80",
                  finos: "M4 38 H96 M34 30 H66 M46 14 L42 10 M54 14 L58 10 M5 46 H11 M22 46 H28 M39 46 H45 M55 46 H61 M72 46 H78 M89 46 H95"),
        detallada("Atenas", "GR", .circulo, .anil, alias: ["Athens", "Athina"],
                  trazos: "M2 80 H98 M6 76 H94 M10 72 H90 M10 40 H90 V34 H10 Z M8 34 L50 16 L92 34 M14 72 V40 M24 72 V40 M34 72 V40 M44 72 V40 M56 72 V40 M66 72 V40 M76 72 V40 M86 72 V40",
                  finos: "M2 80 V76 H6 M98 80 V76 H94 M6 76 V72 H10 M94 76 V72 H90 M30 30 L50 22 L70 30 M12 37 H88"),
        detallada("Lisboa", "PT", .octogono, .ocre, alias: ["Lisbon"],
                  trazos: "M14 80 V62 H86 V80 M36 62 V36 H64 V62 M34 36 H66 V30 H34 Z M42 30 V14 H58 V30",
                  finos: "M42 14 V10 H46 V14 M50 14 V10 H54 V14 M45 52 V46 Q50 40 55 46 V52 M40 58 H60 M18 62 V58 H22 V62 M30 62 V58 H34 V62 M66 62 V58 H70 V62 M78 62 V58 H82 V62 M47 26 V20 M53 26 V20 M20 70 V76 M80 70 V76 M33 30 Q35 24 37 30 M63 30 Q65 24 67 30"),
        detallada("Praga", "CZ", .hexagono, .morado, alias: ["Prague", "Praha"],
                  trazos: "M14 80 V30 L22 16 L30 30 V80 M30 64 H100 M30 70 Q42 58 54 70 Q66 58 78 70 Q90 58 100 70 M60 40 V26 L64 18 L68 26 V40 M76 40 V22 L80 10 L84 22 V40 M56 40 H90",
                  finos: "M18 30 H26 M22 16 V10 M19 44 V52 M25 44 V52 M18 80 V72 Q22 68 26 72 V80 M42 64 V58 M58 64 V58 M74 64 V58 M90 64 V58 M40 58 H44 M56 58 H60 M72 58 H76 M88 58 H92 M86 40 Q90 34 94 40"),
        detallada("Estambul", "TR", .circulo, .turquesa, alias: ["Istanbul", "Estanbul"],
                  trazos: "M28 52 Q50 20 72 52 M16 60 Q22 50 28 52 M72 52 Q78 50 84 60 M14 60 H86 V80 H14 Z M4 80 V26 H8 V80 M4 26 L6 14 L8 26 M92 80 V26 H96 V80 M92 26 L94 14 L96 26 M50 36 V28",
                  finos: "M3 44 H9 M91 44 H97 M3 58 H9 M91 58 H97 M22 66 V74 M32 66 V74 M42 66 V74 M58 66 V74 M68 66 V74 M78 66 V74 M30 52 H70",
                  circulos: [CirculoSello(50, 26, 1.5)]),
        detallada("Nueva York", "US", .redondeado, .verde, alias: ["New York", "New York City", "NYC", "Manhattan"],
                  trazos: "M36 80 V58 H64 V80 M32 80 H68 M42 58 L44 32 Q50 28 56 32 L58 58 M55 32 L62 10 M60 10 H64 L63 6 H61 Z",
                  finos: "M46 22 L43 17 M50 21 V15 M54 22 L57 17 M44 38 L39 46 M62 6 Q60 3 62 0 Q64 3 62 6 M70 80 V50 H76 V40 H82 V80 M84 80 V56 H92 V80 M6 80 V54 H14 V46 H20 V80 M22 80 V60 H28 V80 M40 64 H60",
                  circulos: [CirculoSello(50, 25, 4)]),
        detallada("Tokio", "JP", .octogono, .anil, alias: ["Tokyo"],
                  trazos: "M0 72 L24 32 L28 35 L32 31 L36 35 L40 32 L62 66 M62 80 L72 14 M88 80 L78 14 M75 14 V4 M66 46 H84 V51 H66 Z M69 26 H81 V30 H69 Z",
                  finos: "M20 38 L24 41 L28 38 L32 42 L36 38 L40 41 L43 38 M65.5 58 H84.5 M64 68 H86 M65.5 58 L86 68 M84.5 58 L64 68 M67 51 L83 58 M83 51 L67 58 M70 30 L83 46 M80 30 L67 46 M72.5 15 L79.5 26 M77.5 15 L70.5 26 M62 80 Q75 70 88 80 M0 78 q5 -4 10 0 t10 0 t10 0 t10 0 t10 0 t10 0"),
        detallada("Kioto", "JP", .circulo, .rojo, alias: ["Kyoto"],
                  trazos: "M12 18 Q50 8 88 18 L86 22 Q50 14 14 22 Z M20 32 H80 M27 22 V80 M33 22 V80 M67 22 V80 M73 22 V80 M47 22 V32 M53 22 V32",
                  finos: "M0 62 Q10 54 22 58 M78 58 Q90 54 100 62 M24 80 H36 M64 80 H76 M22 36 H78"),
        detallada("El Cairo", "EG", .hexagono, .ocre, alias: ["Cairo", "Giza", "Guiza"],
                  trazos: "M14 80 L38 44 L62 80 M53.2 66.8 L70 36 L96 80 M0 80 L7 71 L14 80",
                  finos: "M38 44 L44 80 M70 36 L76 80 M84 4 V1 M94 14 H97 M76.9 6.9 L74.8 4.8 M91.1 6.9 L93.2 4.8 M30 56 H46 M24 66 H52",
                  circulos: [CirculoSello(84, 14, 6)]),
        detallada("Marrakech", "MA", .redondeado, .rojo, alias: ["Marrakesh", "Marraquech"],
                  trazos: "M40 80 V20 H60 V80 M44 20 V10 H56 V20 M50 10 V5",
                  finos: "M46 38 V30 Q50 25 54 30 V38 M46 58 V50 Q50 45 54 50 V58 M40 20 V17 H44 V20 M48 20 V17 H52 V20 M56 20 V17 H60 V20 M40 66 H60 M16 80 V58 M16 58 Q10 56 6 60 M16 58 Q22 56 26 60 M16 58 Q12 52 8 52 M16 58 Q20 52 24 52 M84 80 V62 M84 62 Q78 60 74 64 M84 62 Q90 60 94 64 M84 62 Q80 56 76 56 M84 62 Q88 56 92 56",
                  circulos: [CirculoSello(50, 3.2, 1.6)]),
        detallada("Río de Janeiro", "BR", .circulo, .verde, alias: ["Rio de Janeiro", "Rio"],
                  trazos: "M0 80 Q30 50 44 40 L56 40 Q70 50 100 80 M50 40 V20 M36 22 H64 M47 40 L50 26 L53 40",
                  finos: "M2 80 Q6 58 14 60 Q20 62 22 72 M60 78 q5 -3 10 0 t10 0 t10 0 t10 0 M50 9 V5 M40 11 L37 8 M60 11 L63 8",
                  circulos: [CirculoSello(50, 16, 3)]),
        detallada("San Francisco", "US", .octogono, .rojo,
                  trazos: "M24 80 V14 M30 80 V14 M70 80 V14 M76 80 V14 M0 56 H100 M27 14 Q50 90 73 14 M0 40 Q16 44 27 14 M73 14 Q84 44 100 40",
                  finos: "M24 26 H30 M24 40 H30 M70 26 H76 M70 40 H76 M34 33.6 V56 M40 44.8 V56 M46 50.9 V56 M54 50.9 V56 M60 44.8 V56 M66 33.6 V56 M0 60 H100 M0 72 q5 -3 10 0 t10 0 t10 0 t10 0 t10 0 t10 0 t10 0 t10 0 t10 0 t10 0"),
        detallada("Sídney", "AU", .hexagono, .turquesa, alias: ["Sydney"],
                  trazos: "M10 70 Q20 30 40 34 L34 70 M30 70 Q42 22 64 28 L54 70 M52 70 Q66 30 86 40 L76 70 M4 70 H96 V76 H4 Z",
                  finos: "M20 52 L34 42 M40 46 L56 32 M62 54 L78 44 M0 80 q5 -3 10 0 t10 0 t10 0 t10 0 t10 0 t10 0 t10 0 t10 0 t10 0 t10 0"),
        detallada("Dubái", "AE", .redondeado, .pizarra, alias: ["Dubai"],
                  trazos: "M44 80 L46 40 L48 20 L50 0 L52 20 L54 40 L56 80 M38 80 V64 H44.8 M62 80 V64 H55.2",
                  finos: "M46 40 H54 M47 30 H53 M48 20 H52 M45 60 H55 M0 80 Q18 70 34 80 M66 80 Q82 68 100 80",
                  circulos: [CirculoSello(80, 20, 6)]),
        detallada("Pekín", "CN", .octogono, .rojo, alias: ["Beijing", "Pekin"],
                  trazos: "M30 24 Q50 12 70 24 Z M22 40 Q50 28 78 40 Z M14 56 Q50 44 86 56 Z M36 24 V35.5 M64 24 V35.5 M28 40 V52.2 M72 40 V52.2 M20 56 V64 M80 56 V64 M10 64 H90 V70 H10 Z M4 70 H96 V80 H4 Z M50 18 V10",
                  finos: "M32 58 V64 M44 58 V64 M56 58 V64 M68 58 V64 M40 42 V48 M50 42 V48 M60 42 V48 M10 67 H90",
                  circulos: [CirculoSello(50, 8.5, 1.5)]),
        detallada("Bangkok", "TH", .circulo, .ocre,
                  trazos: "M50 0 L46 20 Q40 30 38 44 L30 56 L26 80 M50 0 L54 20 Q60 30 62 44 L70 56 L74 80 M8 80 L14 56 L20 80 M80 80 L86 56 L92 80",
                  finos: "M44 20 H56 M40 30 H60 M36 44 H64 M29 60 H71 M27 70 H73 M48 10 H52 M14 56 V52 M86 56 V52 M10 70 H18 M82 70 H90"),
    ]

    static let sencillas: [CiudadSello] = [
        // España
        sencilla("Valencia", "ES", "sun.max"),
        sencilla("Bilbao", "ES", "building.2"),
        sencilla("Málaga", "ES", "beach.umbrella", alias: ["Malaga"]),
        sencilla("San Sebastián", "ES", "fork.knife", alias: ["Donostia", "San Sebastian"]),
        sencilla("Santiago de Compostela", "ES", "figure.walk", alias: ["Santiago"]),
        sencilla("Toledo", "ES", "crown"),
        sencilla("Salamanca", "ES", "books.vertical"),
        sencilla("Córdoba", "ES", "building.columns", alias: ["Cordoba"]),
        sencilla("Mérida", "ES", "theatermasks", alias: ["Merida"]),
        sencilla("Palma", "ES", "sailboat", alias: ["Palma de Mallorca", "Mallorca"]),
        sencilla("Ibiza", "ES", "music.note", alias: ["Eivissa"]),
        sencilla("Tenerife", "ES", "mountain.2"),
        // Europa
        sencilla("Oporto", "PT", "wineglass", alias: ["Porto"]),
        sencilla("Milán", "IT", "building.2", alias: ["Milano", "Milan"]),
        sencilla("Nápoles", "IT", "fork.knife", alias: ["Napoli", "Naples", "Napoles"]),
        sencilla("Viena", "AT", "music.note", alias: ["Wien", "Vienna"]),
        sencilla("Budapest", "HU", "water.waves"),
        sencilla("Bruselas", "BE", "cup.and.saucer", alias: ["Brussels", "Bruxelles", "Brussel"]),
        sencilla("Brujas", "BE", "ferry", alias: ["Brugge", "Bruges"]),
        sencilla("Dublín", "IE", "leaf", alias: ["Dublin"]),
        sencilla("Edimburgo", "GB", "crown", alias: ["Edinburgh"]),
        sencilla("Copenhague", "DK", "bicycle", alias: ["Copenhagen", "Kobenhavn", "København"]),
        sencilla("Estocolmo", "SE", "ferry", alias: ["Stockholm"]),
        sencilla("Oslo", "NO", "snowflake"),
        sencilla("Reikiavik", "IS", "sparkles", alias: ["Reykjavik", "Reykjavík"]),
        sencilla("Cracovia", "PL", "crown", alias: ["Krakow", "Kraków", "Cracow"]),
        sencilla("Múnich", "DE", "fork.knife", alias: ["Munich", "München", "Munchen"]),
        sencilla("Zúrich", "CH", "mountain.2", alias: ["Zurich"]),
        sencilla("Niza", "FR", "beach.umbrella", alias: ["Nice"]),
        sencilla("Dubrovnik", "HR", "sailboat"),
        sencilla("Santorini", "GR", "sun.max", alias: ["Santorin", "Thira"]),
        sencilla("La Valeta", "MT", "ferry", alias: ["Valletta"]),
        // Asia
        sencilla("Seúl", "KR", "building.2", alias: ["Seoul", "Seul"]),
        sencilla("Singapur", "SG", "tree", alias: ["Singapore"]),
        sencilla("Hong Kong", "HK", "ferry"),
        sencilla("Bali", "ID", "leaf"),
        sencilla("Hanói", "VN", "bicycle", alias: ["Hanoi"]),
        sencilla("Agra", "IN", "building.columns"),
        // América
        sencilla("Ciudad de México", "MX", "sun.max", alias: ["Mexico City", "CDMX", "Ciudad de Mexico"]),
        sencilla("Buenos Aires", "AR", "music.note"),
        sencilla("Cuzco", "PE", "mountain.2", alias: ["Cusco"]),
        sencilla("La Habana", "CU", "car", alias: ["Havana", "Habana"]),
        sencilla("Los Ángeles", "US", "camera", alias: ["Los Angeles"]),
        sencilla("Miami", "US", "beach.umbrella"),
        sencilla("Chicago", "US", "building.2"),
        sencilla("Toronto", "CA", "leaf"),
        // África
        sencilla("Ciudad del Cabo", "ZA", "mountain.2", alias: ["Cape Town"]),
    ]

    /// Icono del sello genérico de cada país (si no está, un globo).
    static let simbolosPais: [String: String] = [
        "ES": "sun.max", "PT": "sailboat", "IT": "building.columns", "FR": "wineglass",
        "GB": "crown", "IE": "leaf", "DE": "tram", "NL": "bicycle", "BE": "cup.and.saucer",
        "CH": "mountain.2", "AT": "music.note", "GR": "sailboat", "HR": "sailboat", "MT": "ferry",
        "CZ": "crown", "PL": "crown", "HU": "water.waves", "DK": "bicycle", "SE": "tree",
        "NO": "snowflake", "FI": "tree", "IS": "sparkles", "TR": "moon.stars", "MA": "sun.max",
        "EG": "sun.max", "JP": "leaf", "CN": "building.columns", "TH": "sparkles", "IN": "building.columns",
        "US": "star", "CA": "leaf", "MX": "sun.max", "AR": "music.note", "BR": "leaf",
        "PE": "mountain.2", "CU": "music.note", "AU": "sun.max", "NZ": "mountain.2", "ZA": "mountain.2",
        "AD": "mountain.2", "LU": "crown", "SI": "mountain.2", "SK": "crown", "RO": "moon.stars",
    ]
}
