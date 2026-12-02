import SwiftUI

// ============================================================================
// SELLOS DE VIAJE (estilo sellos Eki de las estaciones de Japón)
// Cada escapada ya vivida consigue un sello de tinta:
//  · Ciudades famosas: sello DETALLADO con su monumento dibujado a trazos.
//  · Otras ciudades conocidas: sello SENCILLO con un icono.
//  · El resto: sello GENÉRICO del país (borde perforado) con la ciudad debajo.
// Todo se dibuja en el iPhone (Canvas), sin imágenes ni internet. La forma, la
// tinta, el giro y el desgaste salen siempre iguales para el mismo viaje.
// El catálogo de ciudades está en CatalogoSellos.swift.
// ============================================================================

enum FormaSello: String, CaseIterable {
    case circulo, redondeado, octogono, hexagono, perforado
}

enum TintaSello: String, CaseIterable {
    case rojo, granate, morado, anil, pizarra, turquesa, verde, ocre

    /// Tintas fijas (no cambian en modo oscuro: son tinta sobre papel).
    var color: Color {
        switch self {
        case .rojo:     return Color(red: 0.722, green: 0.227, blue: 0.180)   // #B83A2E
        case .granate:  return Color(red: 0.549, green: 0.176, blue: 0.290)   // #8C2D4A
        case .morado:   return Color(red: 0.420, green: 0.247, blue: 0.627)   // #6B3FA0
        case .anil:     return Color(red: 0.169, green: 0.298, blue: 0.549)   // #2B4C8C
        case .pizarra:  return Color(red: 0.239, green: 0.353, blue: 0.502)   // #3D5A80
        case .turquesa: return Color(red: 0.122, green: 0.435, blue: 0.471)   // #1F6F78
        case .verde:    return Color(red: 0.180, green: 0.490, blue: 0.357)   // #2E7D5B
        case .ocre:     return Color(red: 0.627, green: 0.400, blue: 0.165)   // #A0662A
        }
    }
}

struct CirculoSello: Equatable {
    var x: CGFloat
    var y: CGFloat
    var r: CGFloat
    init(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) { self.x = x; self.y = y; self.r = r }
}

/// El monumento, en trazos tipo SVG sobre una caja de 100 × 80 (el suelo es y = 80).
struct DibujoMonumento: Equatable {
    var trazos: String              // línea gruesa
    var finos: String = ""          // detalles en línea fina
    var circulos: [CirculoSello] = []
}

/// Un sello ya listo para dibujar.
struct Sello: Equatable {
    var clave: String               // "ciudad-roma" o "pais-PT" (para el pasaporte)
    var titulo: String              // lo que va en la cartela de arriba
    var subtitulo: String?          // sello de país: la ciudad
    var fecha: String               // «12.03.2025» o, en el de país, «2025»
    var forma: FormaSello
    var tinta: TintaSello
    var dibujo: DibujoMonumento?    // sello detallado
    var simbolo: String?            // sello sencillo o de país (SF Symbol)
    var semilla: UInt64             // giro y desgaste de la tinta

    var esDePais: Bool { clave.hasPrefix("pais-") }

    /// Entre −6° y 6°, siempre el mismo para el mismo viaje.
    var giro: Double { Double(Int(semilla % 13)) - 6 }

    var descripcion: String {
        var t = "Sello de \(titulo)"
        if let subtitulo { t += ", \(subtitulo)" }
        return t + ", \(fecha)"
    }
}

// MARK: - La vista del sello

struct VistaSello: View {
    let sello: Sello
    var lado: CGFloat = 120

    var body: some View {
        Canvas { contexto, tamano in
            let simbolo = contexto.resolveSymbol(id: 0)
            let k = min(tamano.width, tamano.height) / 200
            contexto.scaleBy(x: k, y: k)
            contexto.translateBy(x: 100, y: 100)
            contexto.rotate(by: .degrees(sello.giro))
            contexto.translateBy(x: -100, y: -100)
            // En una capa aparte, para que el «desgaste» borre solo la tinta del sello.
            contexto.drawLayer { capa in
                PintorSello(sello: sello).pintar(&capa, simbolo: simbolo)
            }
        } symbols: {
            if let simbolo = sello.simbolo {
                Image(systemName: simbolo)
                    .font(.system(size: 50, weight: .regular))
                    .foregroundStyle(sello.tinta.color)
                    .tag(0)
            }
        }
        .frame(width: lado, height: lado)
        .accessibilityElement()
        .accessibilityLabel(sello.descripcion)
    }
}

/// Dibuja el sello en un lienzo de 200 × 200 (centro en 100, 100).
struct PintorSello {
    let sello: Sello

    private var tinta: GraphicsContext.Shading { .color(sello.tinta.color) }

    func pintar(_ c: inout GraphicsContext, simbolo: GraphicsContext.ResolvedSymbol?) {
        c.opacity = 0.93

        // Borde: doble, con la línea de fuera algo cortada (como un sello de goma).
        if sello.forma == .perforado {
            c.stroke(Self.forma(.circulo, radio: 88), with: tinta,
                     style: StrokeStyle(lineWidth: 6, lineCap: .round, dash: [0.1, 8.6]))
            c.stroke(Self.forma(.circulo, radio: 79), with: tinta, lineWidth: 1.5)
        } else {
            c.stroke(Self.forma(sello.forma, radio: 88), with: tinta,
                     style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round,
                                        dash: [60, 3, 24, 2, 90, 4], dashPhase: CGFloat(sello.semilla % 97)))
            c.stroke(Self.forma(sello.forma, radio: 80), with: tinta, lineWidth: 1.2)
        }

        // Cartela con el nombre.
        c.stroke(Path(roundedRect: CGRect(x: 56, y: 38, width: 88, height: 20), cornerRadius: 3),
                 with: tinta, lineWidth: 1.5)
        texto(sello.titulo, en: CGPoint(x: 100, y: 48), tamano: 14, ancho: 82,
              peso: .bold, diseno: .serif, c: &c)

        if let dibujo = sello.dibujo {
            // Monumento: la caja de 100 × 80 va en (47.5, 62) a ×1,05.
            let t = CGAffineTransform(translationX: 47.5, y: 62).scaledBy(x: 1.05, y: 1.05)
            if let p = TrazoSVG.camino(dibujo.trazos) {
                c.stroke(p.applying(t), with: tinta,
                         style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
            if let p = TrazoSVG.camino(dibujo.finos) {
                c.stroke(p.applying(t), with: tinta,
                         style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
            }
            for circulo in dibujo.circulos {
                let p = Path(ellipseIn: CGRect(x: circulo.x - circulo.r, y: circulo.y - circulo.r,
                                               width: circulo.r * 2, height: circulo.r * 2))
                c.stroke(p.applying(t), with: tinta, lineWidth: 1.6)
            }
        } else if sello.esDePais {
            if let subtitulo = sello.subtitulo {
                texto(subtitulo, en: CGPoint(x: 100, y: 71), tamano: 12, ancho: 100,
                      peso: .semibold, diseno: .serif, c: &c)
            }
            if let simbolo { c.draw(simbolo, at: CGPoint(x: 100, y: 113), anchor: .center) }
        } else if let simbolo {
            c.draw(simbolo, at: CGPoint(x: 100, y: 104), anchor: .center)
        }

        // Suelo (no en el de país) y la fecha en su recuadro.
        if !sello.esDePais {
            var suelo = Path()
            suelo.move(to: CGPoint(x: 44, y: 149))
            suelo.addLine(to: CGPoint(x: 156, y: 149))
            c.stroke(suelo, with: tinta, style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        c.stroke(Path(roundedRect: CGRect(x: 68, y: 155, width: 64, height: 15), cornerRadius: 2),
                 with: tinta, lineWidth: 1.3)
        texto(sello.fecha, en: CGPoint(x: 100, y: 162.5), tamano: 9.5, ancho: 58,
              peso: .semibold, diseno: .monospaced, c: &c)

        desgastar(&c)
    }

    /// Texto centrado que se encoge si no cabe en `ancho`.
    private func texto(_ t: String, en punto: CGPoint, tamano: CGFloat, ancho: CGFloat,
                       peso: Font.Weight, diseno: Font.Design, c: inout GraphicsContext) {
        func resolver(_ s: CGFloat) -> GraphicsContext.ResolvedText {
            c.resolve(Text(t).font(.system(size: s, weight: peso, design: diseno))
                .foregroundStyle(sello.tinta.color))
        }
        var r = resolver(tamano)
        let medido = r.measure(in: CGSize(width: 2000, height: 200)).width
        if medido > ancho, medido > 0 {
            r = resolver(max(6, tamano * ancho / medido))
        }
        c.draw(r, at: punto, anchor: .center)
    }

    /// Tinta gastada: puntitos sin tinta y una franja con menos presión.
    private func desgastar(_ c: inout GraphicsContext) {
        var g = GeneradorSello(semilla: sello.semilla)
        c.blendMode = .destinationOut
        c.opacity = 1
        for _ in 0..<90 {
            let angulo = g.unidad() * 2 * .pi
            let distancia = g.unidad().squareRoot() * 94
            let radio = 0.5 + g.unidad() * 1.4
            let x = 100 + cos(angulo) * distancia
            let y = 100 + sin(angulo) * distancia
            c.fill(Path(ellipseIn: CGRect(x: x - radio, y: y - radio, width: radio * 2, height: radio * 2)),
                   with: .color(.black))
        }
        let y0 = 30 + g.unidad() * 140
        var franja = Path()
        franja.move(to: CGPoint(x: 0, y: y0))
        franja.addLine(to: CGPoint(x: 200, y: y0 + (g.unidad() - 0.5) * 60))
        c.stroke(franja, with: .color(.black.opacity(0.2)), lineWidth: 26)
    }

    /// La silueta del sello, con el centro en (100, 100) y `radio` hasta los lados.
    static func forma(_ forma: FormaSello, radio r: CGFloat) -> Path {
        switch forma {
        case .circulo, .perforado:
            return Path(ellipseIn: CGRect(x: 100 - r, y: 100 - r, width: r * 2, height: r * 2))
        case .redondeado:
            let m = r * 0.92
            return Path(roundedRect: CGRect(x: 100 - m, y: 100 - m, width: m * 2, height: m * 2),
                        cornerRadius: r * 0.26, style: .continuous)
        case .octogono:
            return poligono(lados: 8, radio: r / cos(.pi / 8), inicio: .pi / 8)
        case .hexagono:
            // Con lados arriba y abajo (deja sitio a la cartela).
            return poligono(lados: 6, radio: r * 1.09, inicio: 0)
        }
    }

    private static func poligono(lados: Int, radio: CGFloat, inicio: CGFloat) -> Path {
        var p = Path()
        for i in 0..<lados {
            let a = inicio + CGFloat(i) * 2 * .pi / CGFloat(lados)
            let punto = CGPoint(x: 100 + cos(a) * radio, y: 100 + sin(a) * radio)
            if i == 0 { p.move(to: punto) } else { p.addLine(to: punto) }
        }
        p.closeSubpath()
        return p
    }
}

/// SplitMix64: el mismo viaje da siempre el mismo desgaste.
struct GeneradorSello {
    var estado: UInt64
    init(semilla: UInt64) { estado = semilla }

    mutating func siguiente() -> UInt64 {
        estado &+= 0x9E3779B97F4A7C15
        var z = estado
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// Número entre 0 y 1.
    mutating func unidad() -> CGFloat {
        CGFloat(siguiente() >> 11) / CGFloat(UInt64(1) << 53)
    }
}

// MARK: - Trazos tipo SVG (M L H V Q T C Z, en mayúscula o minúscula)

enum TrazoSVG {
    private enum Pieza { case orden(Character), numero(CGFloat) }

    private static func piezas(_ d: String) -> [Pieza]? {
        var resultado: [Pieza] = []
        var actual = ""
        func cerrar() -> Bool {
            if actual.isEmpty { return true }
            guard let v = Double(actual) else { return false }
            resultado.append(.numero(CGFloat(v)))
            actual = ""
            return true
        }
        for c in d {
            if "MmLlHhVvQqTtCcZz".contains(c) {
                guard cerrar() else { return nil }
                resultado.append(.orden(c))
            } else if c == "-" {
                guard cerrar() else { return nil }
                actual = "-"
            } else if c.isNumber || c == "." {
                actual.append(c)
            } else if c == " " || c == "," || c.isNewline {
                guard cerrar() else { return nil }
            } else {
                return nil
            }
        }
        guard cerrar() else { return nil }
        return resultado
    }

    /// El camino, o nil si el texto está mal escrito.
    static func camino(_ d: String) -> Path? {
        guard let lista = Self.piezas(d) else { return nil }
        var p = Path()
        var pos = CGPoint.zero
        var inicio = CGPoint.zero
        var controlQ: CGPoint? = nil
        var orden: Character? = nil
        var i = 0

        func leer(_ n: Int) -> [CGFloat]? {
            guard i + n <= lista.count else { return nil }
            var v: [CGFloat] = []
            for k in i..<(i + n) {
                guard case .numero(let x) = lista[k] else { return nil }
                v.append(x)
            }
            i += n
            return v
        }

        while i < lista.count {
            if case .orden(let c) = lista[i] {
                orden = c
                i += 1
                if c == "Z" || c == "z" {
                    p.closeSubpath()
                    pos = inicio
                    controlQ = nil
                    continue
                }
            }
            guard let o = orden else { return nil }
            let relativo = o.isLowercase
            let base = relativo ? pos : .zero
            switch o.uppercased() {
            case "M":
                guard let v = leer(2) else { return nil }
                pos = CGPoint(x: base.x + v[0], y: base.y + v[1])
                p.move(to: pos)
                inicio = pos
                controlQ = nil
                orden = relativo ? "l" : "L"        // los números siguientes son líneas
            case "L":
                guard let v = leer(2) else { return nil }
                pos = CGPoint(x: base.x + v[0], y: base.y + v[1])
                p.addLine(to: pos)
                controlQ = nil
            case "H":
                guard let v = leer(1) else { return nil }
                pos = CGPoint(x: base.x + v[0], y: pos.y)
                p.addLine(to: pos)
                controlQ = nil
            case "V":
                guard let v = leer(1) else { return nil }
                pos = CGPoint(x: pos.x, y: base.y + v[0])
                p.addLine(to: pos)
                controlQ = nil
            case "Q":
                guard let v = leer(4) else { return nil }
                let control = CGPoint(x: base.x + v[0], y: base.y + v[1])
                pos = CGPoint(x: base.x + v[2], y: base.y + v[3])
                p.addQuadCurve(to: pos, control: control)
                controlQ = control
            case "T":
                guard let v = leer(2) else { return nil }
                let control = controlQ.map { CGPoint(x: 2 * pos.x - $0.x, y: 2 * pos.y - $0.y) } ?? pos
                pos = CGPoint(x: base.x + v[0], y: base.y + v[1])
                p.addQuadCurve(to: pos, control: control)
                controlQ = control
            case "C":
                guard let v = leer(6) else { return nil }
                let c1 = CGPoint(x: base.x + v[0], y: base.y + v[1])
                let c2 = CGPoint(x: base.x + v[2], y: base.y + v[3])
                pos = CGPoint(x: base.x + v[4], y: base.y + v[5])
                p.addCurve(to: pos, control1: c1, control2: c2)
                controlQ = nil
            default:
                return nil      // números tras una Z, por ejemplo
            }
        }
        return p
    }
}
