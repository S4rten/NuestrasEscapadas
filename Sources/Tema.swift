import SwiftUI
import UIKit

// ============================================================================
// IDENTIDAD «REVISTA DE VIAJES» (la misma que la web)
//  · Papel cálido de fondo, tarjetas claras y un color de marca: el coral.
//  · Titulares con letra de revista (New York, la letra con serifa de Apple).
//    Crecen con el tamaño de letra del iPhone; el resto usa la letra de siempre.
//  · Todos los colores tienen versión para el modo oscuro.
//  · El icono y el color de la app están en Assets.xcassets (AppIcon y AccentColor).
// ============================================================================

enum Tema {
    // MARK: Colores para UIKit (barras de arriba y de abajo)

    enum ColorUI {
        static let papel = UIColor.dinamico(claro: 0xF6F2EC, oscuro: 0x131210)
        static let papelBarra = UIColor.dinamico(claro: 0xF6F2EC, oscuro: 0x131210, alfa: 0.9)
        static let tarjeta = UIColor.dinamico(claro: 0xFFFFFF, oscuro: 0x1D1B19)
        static let caja = UIColor.dinamico(claro: 0xF1EAE1, oscuro: 0x2A2622)
        static let tinta = UIColor.dinamico(claro: 0x1F1B16, oscuro: 0xF3EFE8)
        static let tintaSuave = UIColor.dinamico(claro: 0x6F675E, oscuro: 0xA59D93)
        static let linea = UIColor.dinamico(claro: 0xE4DDD3, oscuro: 0x34302B)
        static let coral = UIColor.dinamico(claro: 0xD9502F, oscuro: 0xFF7A59)
        static let coralSuave = UIColor.dinamico(claro: 0xFBE6DE, oscuro: 0x3D2419)
        static let salvia = UIColor.dinamico(claro: 0x3F7A57, oscuro: 0x7CC496)
        static let ambar = UIColor.dinamico(claro: 0xC4800F, oscuro: 0xF2B544)
        static let marino = UIColor.dinamico(claro: 0x1E3A4C, oscuro: 0x9CC3DA)
    }

    // MARK: Colores

    /// Fondo de las pantallas (papel cálido).
    static let papel = Color(uiColor: ColorUI.papel)
    /// Fondo de las tarjetas.
    static let tarjeta = Color(uiColor: ColorUI.tarjeta)
    /// Huecos dentro de una tarjeta (contadores, filas destacadas…).
    static let caja = Color(uiColor: ColorUI.caja)
    /// Texto principal.
    static let tinta = Color(uiColor: ColorUI.tinta)
    /// Texto secundario.
    static let tintaSuave = Color(uiColor: ColorUI.tintaSuave)
    /// Líneas finas y bordes.
    static let linea = Color(uiColor: ColorUI.linea)
    /// El color de la marca (el mismo que AccentColor).
    static let coral = Color(uiColor: ColorUI.coral)
    /// Fondo suave de lo que va en coral (etiquetas, avisos).
    static let coralSuave = Color(uiColor: ColorUI.coralSuave)
    /// Lo que ya está hecho o pasa hoy.
    static let salvia = Color(uiColor: ColorUI.salvia)
    /// Estrellas y notas.
    static let ambar = Color(uiColor: ColorUI.ambar)
    /// Azul marino (el mar del sello).
    static let marino = Color(uiColor: ColorUI.marino)

    // MARK: Medidas

    static let radioTarjeta: CGFloat = 22
    static let radioCaja: CGFloat = 14

    // MARK: Degradados

    /// Colores para los destinos que todavía no tienen foto.
    private static let paletas: [[Color]] = [
        [Color.hexa(0xE8734F), Color.hexa(0xF2B544)],   // atardecer
        [Color.hexa(0x2F6F8F), Color.hexa(0x86C1D2)],   // mar
        [Color.hexa(0x3F7A57), Color.hexa(0xAFCB98)],   // campo
        [Color.hexa(0x8A4F7D), Color.hexa(0xE59A8C)],   // lavanda
        [Color.hexa(0x1E3A4C), Color.hexa(0x5B88A8)],   // noche
        [Color.hexa(0xB5653A), Color.hexa(0xE8C39E)]    // tierra
    ]

    /// Degradado propio de cada destino (siempre el mismo para el mismo nombre).
    static func degradado(para texto: String) -> LinearGradient {
        var suma = 0
        for escalar in texto.lowercased().unicodeScalars {
            suma = (suma &* 31 &+ Int(escalar.value)) & 0x7FFF_FFFF
        }
        return LinearGradient(colors: paletas[suma % paletas.count], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Papel de regalo para las sorpresas que todavía no se pueden ver.
    static let degradadoSorpresa = LinearGradient(
        colors: [Color.hexa(0xD9502F), Color.hexa(0x8A4F7D)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// Velo oscuro de abajo a arriba, para leer texto blanco encima de una foto.
    static let veloFoto = LinearGradient(
        colors: [Color.black.opacity(0), Color.black.opacity(0.12), Color.black.opacity(0.68)],
        startPoint: .top,
        endPoint: .bottom
    )

    // MARK: Barras de arriba y de abajo (UIKit)

    /// Letra con serifa (New York) del tamaño de un estilo del sistema.
    static func fuenteSerif(_ estilo: UIFont.TextStyle, negrita: Bool = true) -> UIFont {
        let base = UIFontDescriptor.preferredFontDescriptor(withTextStyle: estilo)
        var descriptor = base.withDesign(.serif) ?? base
        if negrita, let gruesa = descriptor.withSymbolicTraits(.traitBold) {
            descriptor = gruesa
        }
        return UIFont(descriptor: descriptor, size: 0)
    }

    /// Títulos de arriba con letra de revista y pestañas de abajo en coral.
    /// Se llama una vez, al abrir la app, antes de dibujar ninguna pantalla.
    @MainActor
    static func configurarApariencia() {
        let titulo: [NSAttributedString.Key: Any] = [
            .font: fuenteSerif(.headline),
            .foregroundColor: ColorUI.tinta
        ]
        let tituloGrande: [NSAttributedString.Key: Any] = [
            .font: fuenteSerif(.largeTitle),
            .foregroundColor: ColorUI.tinta
        ]

        // Con la pantalla arriba del todo, la barra es transparente (se ve el papel);
        // al bajar, la de siempre de iOS (translúcida).
        let normal = UINavigationBarAppearance()
        normal.configureWithDefaultBackground()
        normal.titleTextAttributes = titulo
        normal.largeTitleTextAttributes = tituloGrande

        let arriba = UINavigationBarAppearance()
        arriba.configureWithTransparentBackground()
        arriba.titleTextAttributes = titulo
        arriba.largeTitleTextAttributes = tituloGrande

        let barra = UINavigationBar.appearance()
        barra.standardAppearance = normal
        barra.compactAppearance = normal
        barra.scrollEdgeAppearance = arriba
        barra.compactScrollEdgeAppearance = arriba

        let pestanas = UITabBarAppearance()
        pestanas.configureWithDefaultBackground()
        pestanas.backgroundColor = ColorUI.papelBarra
        pestanas.shadowColor = ColorUI.linea
        let estilos = [pestanas.stackedLayoutAppearance, pestanas.inlineLayoutAppearance, pestanas.compactInlineLayoutAppearance]
        for estilo in estilos {
            estilo.normal.iconColor = ColorUI.tintaSuave
            estilo.normal.titleTextAttributes = [.foregroundColor: ColorUI.tintaSuave]
            estilo.selected.iconColor = ColorUI.coral
            estilo.selected.titleTextAttributes = [.foregroundColor: ColorUI.coral]
        }
        UITabBar.appearance().standardAppearance = pestanas
        UITabBar.appearance().scrollEdgeAppearance = pestanas
    }
}

// MARK: - Colores a partir de 0xRRGGBB

extension UIColor {
    /// Color fijo (el mismo en modo claro y oscuro).
    static func hexa(_ valor: UInt32, alfa: CGFloat = 1) -> UIColor {
        UIColor(
            red: CGFloat((valor >> 16) & 0xFF) / 255,
            green: CGFloat((valor >> 8) & 0xFF) / 255,
            blue: CGFloat(valor & 0xFF) / 255,
            alpha: alfa
        )
    }

    /// Color con una versión para el modo claro y otra para el oscuro.
    static func dinamico(claro: UInt32, oscuro: UInt32, alfa: CGFloat = 1) -> UIColor {
        UIColor { rasgos in
            UIColor.hexa(rasgos.userInterfaceStyle == .dark ? oscuro : claro, alfa: alfa)
        }
    }
}

extension Color {
    /// Color fijo (el mismo en modo claro y oscuro).
    static func hexa(_ valor: UInt32) -> Color {
        Color(uiColor: UIColor.hexa(valor))
    }
}

// MARK: - Letra

extension Font {
    /// Titular de revista (New York). Crece con el tamaño de letra del iPhone.
    static func titular(_ estilo: Font.TextStyle, peso: Font.Weight = .bold) -> Font {
        Font.system(estilo, design: .serif, weight: peso)
    }

    /// Cifras grandes (cuenta atrás, importes), todas del mismo ancho para que no bailen.
    static func cifra(_ estilo: Font.TextStyle) -> Font {
        Font.system(estilo, design: .serif, weight: .bold).monospacedDigit()
    }
}

// MARK: - Piezas de la revista

/// Antetítulo de sección, como en las revistas: «EN EL HORIZONTE».
struct Antetitulo: View {
    let texto: String
    var color: Color = Tema.tintaSuave

    var body: some View {
        Text(texto.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(1.4)
            .foregroundStyle(color)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Cabecera de las secciones principales de una lista, con letra de revista
/// (las secundarias se quedan con la de iOS, pequeña y en mayúsculas, como un antetítulo).
struct CabeceraSeccion: View {
    let titulo: String

    var body: some View {
        Text(titulo)
            .font(.titular(.title3))
            .foregroundStyle(Tema.tinta)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Cabecera de sección con letra de revista y, a la derecha, lo hecho de lo total («3/7»),
/// con una barra fina debajo. Coral mientras falta algo; verde cuando ya está todo.
struct CabeceraConCuenta: View {
    let titulo: String
    let hechas: Int
    let total: Int

    var body: some View {
        let completo = total > 0 && hechas >= total
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                CabeceraSeccion(titulo: titulo)
                Spacer()
                if total > 0 {
                    Text("\(hechas)/\(total)")
                        .font(.cifra(.subheadline))
                        .foregroundStyle(completo ? Tema.salvia : Tema.coral)
                }
            }
            if total > 0 {
                BarraProgreso(valor: Double(hechas) / Double(total), color: completo ? Tema.salvia : Tema.coral, alto: 4)
            }
        }
        .textCase(nil)
    }
}

/// Raya horizontal (se pinta discontinua con `.stroke(…, style: StrokeStyle(dash:))`):
/// el trayecto de los billetes y el troquel de las tarjetas de embarque.
struct LineaDiscontinua: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

/// Barra de progreso fina con los colores de la marca.
struct BarraProgreso: View {
    /// De 0 a 1.
    let valor: Double
    var color: Color = Tema.coral
    var alto: CGFloat = 6

    var body: some View {
        let limitado = min(1, max(0, valor))
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Tema.caja)
                Capsule()
                    .fill(color)
                    .frame(width: max(alto, geo.size.width * limitado))
                    .opacity(limitado > 0 ? 1 : 0)
            }
        }
        .frame(height: alto)
        .accessibilityElement()
        .accessibilityValue("\(Int((limitado * 100).rounded())) %")
    }
}

/// Botón principal de la revista: cápsula coral con letra blanca, a todo lo ancho.
struct EstiloBotonPrincipal: ButtonStyle {
    @Environment(\.isEnabled) private var activo

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 20)
            .background(Tema.coral.opacity(activo ? 1 : 0.4), in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension View {
    /// Tarjeta de la revista: fondo claro, esquinas suaves, borde finísimo y sombra muy ligera.
    /// La sombra va solo en el fondo (si fuera en toda la tarjeta, cada texto tendría la suya).
    /// Dentro de una lista, sin sombra: la fila la recortaría por los lados.
    func tarjetaRevista(radio: CGFloat = Tema.radioTarjeta, sombra: Bool = true) -> some View {
        let forma = RoundedRectangle(cornerRadius: radio, style: .continuous)
        return self
            .clipShape(forma)
            .background {
                forma
                    .fill(Tema.tarjeta)
                    .shadow(color: Color.black.opacity(sombra ? 0.07 : 0), radius: sombra ? 16 : 0, x: 0, y: sombra ? 6 : 0)
            }
            .overlay {
                forma.strokeBorder(Tema.linea.opacity(0.8), lineWidth: 0.5)
            }
    }

    /// Fondo de papel para pantallas con lista o formulario.
    func fondoPapel() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Tema.papel)
    }
}

/// El sello de la app (el mismo dibujo que el icono): el sol poniéndose en el mar.
/// Se dibuja con código, así que se ve nítido a cualquier tamaño.
struct SelloMarca: View {
    var lado: CGFloat = 120

    var body: some View {
        Canvas { contexto, tamano in
            let l = min(tamano.width, tamano.height)
            let marco = CGRect(x: (tamano.width - l) / 2, y: (tamano.height - l) / 2, width: l, height: l)
            let coral = Color.hexa(0xE0583A)
            let marino = Color.hexa(0x1E3A4C)

            // Papel del sello con el borde troquelado.
            contexto.fill(Path(marco), with: .color(Color.hexa(0xFBF6EE)))
            let dientes = 9
            let paso = l / CGFloat(dientes)
            let radio = l * 0.033
            var huecos = Path()
            for i in 0..<dientes {
                let c = paso * (CGFloat(i) + 0.5)
                let centros = [
                    CGPoint(x: marco.minX + c, y: marco.minY),
                    CGPoint(x: marco.minX + c, y: marco.maxY),
                    CGPoint(x: marco.minX, y: marco.minY + c),
                    CGPoint(x: marco.maxX, y: marco.minY + c)
                ]
                for centro in centros {
                    huecos.addEllipse(in: CGRect(x: centro.x - radio, y: centro.y - radio, width: radio * 2, height: radio * 2))
                }
            }
            contexto.blendMode = .destinationOut
            contexto.fill(huecos, with: .color(Color.black))
            contexto.blendMode = .normal

            // Escena: cielo, sol, mar con reflejos y dos gaviotas.
            let dentro = marco.insetBy(dx: l * 0.1, dy: l * 0.1)
            contexto.fill(Path(dentro), with: .color(Color.hexa(0xFFF0DC)))
            let horizonte = dentro.minY + dentro.height * 0.58
            let rSol = dentro.width * 0.215
            contexto.fill(
                Path(ellipseIn: CGRect(x: dentro.midX - rSol, y: horizonte - rSol, width: rSol * 2, height: rSol * 2)),
                with: .color(coral)
            )
            contexto.fill(
                Path(CGRect(x: dentro.minX, y: horizonte, width: dentro.width, height: dentro.maxY - horizonte)),
                with: .color(marino)
            )
            let anchos: [CGFloat] = [0.34, 0.22, 0.12]
            for (i, ancho) in anchos.enumerated() {
                let w = dentro.width * ancho
                let h = dentro.height * 0.032
                let y = horizonte + dentro.height * (0.075 + 0.08 * CGFloat(i))
                let reflejo = CGRect(x: dentro.midX - w / 2, y: y - h / 2, width: w, height: h)
                contexto.fill(Path(roundedRect: reflejo, cornerRadius: h / 2), with: .color(coral))
            }
            let grosor = max(1, l * 0.014)
            let aves: [(CGFloat, CGFloat, CGFloat)] = [(0.24, 0.20, 0.085), (0.36, 0.13, 0.062)]
            for (x, y, s) in aves {
                let bx = dentro.minX + dentro.width * x
                let by = dentro.minY + dentro.height * y
                let t = dentro.width * s
                var ave = Path()
                ave.move(to: CGPoint(x: bx - t, y: by))
                ave.addQuadCurve(to: CGPoint(x: bx, y: by), control: CGPoint(x: bx - t / 2, y: by - t * 0.75))
                ave.addQuadCurve(to: CGPoint(x: bx + t, y: by), control: CGPoint(x: bx + t / 2, y: by - t * 0.75))
                contexto.stroke(ave, with: .color(marino), style: StrokeStyle(lineWidth: grosor, lineCap: .round, lineJoin: .round))
            }
            contexto.stroke(Path(dentro), with: .color(coral), lineWidth: max(1, l * 0.009))
        }
        .frame(width: lado, height: lado)
        .shadow(color: Color.black.opacity(0.18), radius: lado * 0.05, x: 0, y: lado * 0.035)
        .accessibilityHidden(true)
    }
}

// MARK: - Textos de las portadas

extension Escapada {
    /// Fechas cortas: «12–16 mar», «28 feb – 3 mar», «30 dic – 2 ene 2027».
    var rangoFechasCorto: String {
        let calendario = Calendar.current
        let ano = calendario.component(.year, from: fechaFin)
        let conAno = ano != calendario.component(.year, from: Date())
        let fin = fechaFin.formatted(.dateTime.day().month(.abbreviated)) + (conAno ? " \(ano)" : "")
        if calendario.isDate(fechaInicio, inSameDayAs: fechaFin) {
            return fin
        }
        if calendario.isDate(fechaInicio, equalTo: fechaFin, toGranularity: .month) {
            return "\(calendario.component(.day, from: fechaInicio))–\(fin)"
        }
        return "\(fechaInicio.formatted(.dateTime.day().month(.abbreviated))) – \(fin)"
    }
}

// MARK: - Letra grande (Dynamic Type)

/// Caja cuadrada (para un emoji o un icono) que crece con la letra grande del iPhone,
/// igual que el emoji de dentro: así no se sale ni se corta.
struct CajaEscalable: ViewModifier {
    @ScaledMetric private var lado: CGFloat

    init(lado: CGFloat, relativoA estilo: Font.TextStyle) {
        _lado = ScaledMetric(wrappedValue: lado, relativeTo: estilo)
    }

    func body(content: Content) -> some View {
        content.frame(width: lado, height: lado)
    }
}

/// Un tamaño de letra fijo (los emojis grandes) que también crece con la letra grande.
struct LetraEscalable: ViewModifier {
    @ScaledMetric private var tamano: CGFloat

    init(tamano: CGFloat, relativoA estilo: Font.TextStyle) {
        _tamano = ScaledMetric(wrappedValue: tamano, relativeTo: estilo)
    }

    func body(content: Content) -> some View {
        content.font(.system(size: tamano))
    }
}

extension View {
    /// Como `.frame(width: lado, height: lado)`, pero crece con la letra grande.
    func cajaEscalable(_ lado: CGFloat, relativoA estilo: Font.TextStyle = .body) -> some View {
        modifier(CajaEscalable(lado: lado, relativoA: estilo))
    }

    /// Como `.font(.system(size: tamano))`, pero crece con la letra grande.
    func letraEscalable(_ tamano: CGFloat, relativoA estilo: Font.TextStyle = .largeTitle) -> some View {
        modifier(LetraEscalable(tamano: tamano, relativoA: estilo))
    }
}
