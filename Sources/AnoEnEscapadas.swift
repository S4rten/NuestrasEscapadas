import SwiftUI
import UIKit

// ============================================================================
// VUESTRO AÑO EN ESCAPADAS (Recuerdos › Vuestro año en escapadas)
// El anuario: una portada en formato historia (360 × 640, como la revista) con
// el año en grande, los números, los sellos que conseguisteis ese año, la mejor
// escapada y el mes más viajero. Se comparte como imagen o PDF. Todo se hace en
// el iPhone: no se sube a ningún sitio.
// ============================================================================

struct ResumenAno {
    var ano: Int
    var viajes: [Escapada]          // del año, por fecha
    var dias: Int
    var paises: Int
    var retos: Int
    var gastado: Double
    var mejor: Escapada?
    var mesFavorito: String?        // «mayo»
    var sellos: [Sello]             // sin repetir, en orden de viaje
    var sellosNuevos: Int           // los que ese año entraron por primera vez en el pasaporte
    var planes: Int = 0             // planes de un día ya pasados (solo la cifra: sin sellos ni revista)

    /// Lo que lee VoiceOver de la portada (que es una imagen).
    var textoAccesible: String {
        func n(_ v: Int, _ uno: String, _ varios: String) -> String { "\(v) \(v == 1 ? uno : varios)" }
        let escapadasTexto: String = n(viajes.count, "escapada", "escapadas")
        let diasTexto: String = n(dias, "día fuera", "días fuera")
        let paisesTexto: String = n(paises, "país", "países")
        let retosTexto: String = n(retos, "reto", "retos")
        var t: String = "Anuario de \(ano): \(escapadasTexto), \(diasTexto), \(paisesTexto) y \(retosTexto)."
        if planes > 0 { t += " Y \(n(planes, "plan", "planes")) de un día." }
        if !sellos.isEmpty { t += " Sellos: " + sellos.map(\.titulo).joined(separator: ", ") + "." }
        if let mejor, let media = mejor.valoracion.media {
            t += " La mejor: \(mejor.titulo), \(media.formatted(.number.precision(.fractionLength(1)))) estrellas."
        }
        if let mesFavorito { t += " El mes más viajero: \(mesFavorito)." }
        return t
    }

    /// Años con alguna escapada ya vivida, del más reciente al más antiguo.
    static func anos(_ escapadas: [Escapada]) -> [Int] {
        let cal = Calendar.current
        return Array(Set(escapadas.filter(\.yaVivida).map { cal.component(.year, from: $0.fechaInicio) }))
            .sorted(by: >)
    }

    /// El resumen del año. `escapadas` son todas (para saber qué sellos son nuevos).
    static func calcular(ano: Int, escapadas: [Escapada],
                         retos: (String) -> Int, gastado: (String) -> Double,
                         planes: [PlanSuelto] = []) -> ResumenAno {
        let cal = Calendar.current
        let viajes = escapadas
            .filter { $0.yaVivida && cal.component(.year, from: $0.fechaInicio) == ano }
            .sorted { $0.fechaInicio < $1.fechaInicio }

        // La mejor valorada (si empatan, la primera del año).
        var mejor: Escapada? = nil
        for e in viajes {
            guard let m = e.valoracion.media else { continue }
            if m > (mejor?.valoracion.media ?? 0) { mejor = e }
        }

        // Mes con más días de viaje (contando solo los días de ese año).
        var diasPorMes: [Int: Int] = [:]
        for e in viajes {
            for d in 1...e.totalDias {
                let fecha = e.fechaParaDia(d)
                if cal.component(.year, from: fecha) == ano {
                    diasPorMes[cal.component(.month, from: fecha), default: 0] += 1
                }
            }
        }
        var mes: String? = nil
        if let maximo = diasPorMes.values.max(),
           let m = diasPorMes.filter({ $0.value == maximo }).keys.min() {
            let f = DateFormatter()
            f.locale = Locale(identifier: "es_ES")
            mes = f.standaloneMonthSymbols[m - 1].lowercased()
        }

        var sellos: [Sello] = []
        for e in viajes {
            if let s = CatalogoSellos.sello(para: e), !sellos.contains(where: { $0.clave == s.clave }) {
                sellos.append(s)
            }
        }
        let nuevos = Pasaporte.sellos(escapadas).filter { s in
            s.escapadas.first.map { cal.component(.year, from: $0.fechaInicio) == ano } ?? false
        }.count

        return ResumenAno(
            ano: ano,
            viajes: viajes,
            dias: viajes.reduce(0) { $0 + $1.totalDias },
            paises: Set(viajes.map { $0.paisCodigo.recortado.uppercased() }.filter { !$0.isEmpty }).count,
            retos: viajes.reduce(0) { $0 + retos($1.id) },
            gastado: viajes.reduce(0) { $0 + gastado($1.id) },
            mejor: mejor,
            mesFavorito: mes,
            sellos: sellos,
            sellosNuevos: nuevos,
            planes: planes.filter { $0.yaPasado && cal.component(.year, from: $0.fecha) == ano }.count
        )
    }
}

// MARK: - La portada (360 × 640 puntos, a ×3 = 1080 × 1920 píxeles)

struct PortadaAno: View {
    let resumen: ResumenAno

    static let ancho: CGFloat = 360
    static let alto: CGFloat = 640
    /// Sellos que caben en la portada (dos filas de tres).
    static let maxSellos = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("NUESTRAS ESCAPADAS")
                        .font(.system(size: 12, weight: .heavy, design: .serif))
                        .tracking(2.2)
                    Spacer()
                    Text("ANUARIO")
                        .font(.system(size: 12, weight: .bold, design: .serif))
                        .tracking(2.2)
                }
                .foregroundStyle(Tema.tinta)
                Rectangle()
                    .fill(Tema.tinta)
                    .frame(height: 1)
            }

            VStack(alignment: .leading, spacing: 0) {
                Text("Vuestro")
                    .font(.system(size: 22, weight: .regular, design: .serif).italic())
                    .foregroundStyle(Tema.coral)
                Text(verbatim: String(resumen.ano))
                    .font(.system(size: 76, weight: .bold, design: .serif).monospacedDigit())
                    .foregroundStyle(Tema.tinta)
                    .padding(.vertical, -6)
                Text("en escapadas")
                    .font(.system(size: 22, weight: .semibold, design: .serif))
                    .foregroundStyle(Tema.tinta)
            }

            HStack(alignment: .top, spacing: 0) {
                cifra(resumen.viajes.count, "escapada", "escapadas")
                cifra(resumen.dias, "día fuera", "días fuera")
                cifra(resumen.paises, "país", "países")
                cifra(resumen.retos, "reto", "retos")
            }

            lineaPlanes

            Rectangle()
                .fill(Tema.linea)
                .frame(height: 1)

            sellos

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 5) {
                if let mejor = resumen.mejor, let media = mejor.valoracion.media {
                    fila("La mejor", "\(mejor.titulo) · ★ \(media.formatted(.number.precision(.fractionLength(1))))")
                }
                if let mes = resumen.mesFavorito {
                    fila("El mes más viajero", mes)
                }
                if resumen.gastado > 0 {
                    fila("Gastado en total", resumen.gastado.formatted(.currency(code: "EUR").precision(.fractionLength(0))))
                }
            }

            HStack(spacing: 8) {
                SelloMarca(lado: 24)
                Text(textoSellosNuevos)
                    .font(.system(size: 11, weight: .semibold, design: .serif))
                    .foregroundStyle(Tema.tintaSuave)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
        }
        .padding(22)
        .frame(width: Self.ancho, height: Self.alto, alignment: .topLeading)
        .background(Tema.papel)
    }

    /// Los planes de un día, solo como cifra (no tienen sellos ni revista).
    @ViewBuilder
    private var lineaPlanes: some View {
        if resumen.planes > 0 {
            let n: Int = resumen.planes
            Text(verbatim: "y \(n) \(n == 1 ? "plan" : "planes") de un día 🎭")
                .font(.system(size: 14, weight: .semibold, design: .serif).italic())
                .foregroundStyle(Tema.coral)
                .frame(maxWidth: .infinity)
                .padding(.top, -4)
        }
    }

    private var textoSellosNuevos: String {
        switch resumen.sellosNuevos {
        case 0: return "Este año repetisteis destinos"
        case 1: return "1 sello nuevo en el pasaporte"
        default: return "\(resumen.sellosNuevos) sellos nuevos en el pasaporte"
        }
    }

    /// Hasta seis sellos en dos filas, un poco montados (como en un pasaporte de verdad).
    @ViewBuilder
    private var sellos: some View {
        let lista = Array(resumen.sellos.prefix(Self.maxSellos))
        let filas = stride(from: 0, to: lista.count, by: 3).map { Array(lista[$0..<min($0 + 3, lista.count)]) }
        VStack(spacing: -8) {
            ForEach(Array(filas.enumerated()), id: \.offset) { _, fila in
                HStack(spacing: -6) {
                    ForEach(fila, id: \.clave) { s in
                        VistaSello(sello: s, lado: 96)
                    }
                }
            }
            if resumen.sellos.count > Self.maxSellos {
                Text("y \(resumen.sellos.count - Self.maxSellos) más en el pasaporte")
                    .font(.system(size: 11, weight: .semibold, design: .serif).italic())
                    .foregroundStyle(Tema.tintaSuave)
                    .padding(.top, 10)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func fila(_ etiqueta: String, _ valor: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(etiqueta.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Tema.tintaSuave)
            Text(valor)
                .font(.system(size: 14, weight: .semibold, design: .serif))
                .foregroundStyle(Tema.tinta)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private func cifra(_ valor: Int, _ singular: String, _ plural: String) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: String(valor))
                .font(.system(size: 24, weight: .bold, design: .serif).monospacedDigit())
                .foregroundStyle(Tema.tinta)
            Text((valor == 1 ? singular : plural).uppercased())
                .font(.system(size: 8, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Tema.tintaSuave)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Crear la imagen y el PDF de cualquier portada

extension ExportadorRevista {
    /// Como `crear(_:)` de la revista, pero para cualquier vista de tamaño fijo.
    @MainActor
    static func crear<V: View>(vista: V, nombre: String) -> (imagen: UIImage?, pdf: URL?) {
        let contenido = vista
            .environment(\.colorScheme, .light)
            .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: contenido)
        renderer.scale = 3
        let imagen = renderer.uiImage

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(nombre + ".pdf")
        try? FileManager.default.removeItem(at: url)
        var creado = false
        renderer.render { tamano, dibujar in
            var caja = CGRect(origin: .zero, size: tamano)
            guard let pdf = CGContext(url as CFURL, mediaBox: &caja, nil) else { return }
            pdf.beginPDFPage(nil)
            dibujar(pdf)
            pdf.endPDFPage()
            pdf.closePDF()
            creado = true
        }
        return (imagen, creado ? url : nil)
    }
}

// MARK: - La pantalla

struct AnoEnEscapadasView: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion

    @State private var elegido: Int? = nil
    @State private var imagen: UIImage? = nil
    @State private var pdf: URL? = nil
    @State private var preparando = true
    @State private var resumen: ResumenAno? = nil

    private var escapadas: [Escapada] {
        almacen.escapadas.filter { !$0.sorpresaOculta(para: sesion.miId) }
    }

    var body: some View {
        let anos = ResumenAno.anos(escapadas)
        let ano = elegido ?? anos.first
        ScrollView {
            VStack(spacing: 20) {
                if let ano {
                    if anos.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(anos, id: \.self) { a in
                                    Button {
                                        elegido = a
                                    } label: {
                                        Text(verbatim: String(a))
                                            .font(.subheadline.weight(.semibold).monospacedDigit())
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 7)
                                            .foregroundStyle(a == ano ? Color.white : Tema.tinta)
                                            .background(Capsule().fill(a == ano ? Tema.coral : Tema.caja))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(a == ano ? .isSelected : [])
                                }
                            }
                        }
                    }

                    Group {
                        if let imagen {
                            Image(uiImage: imagen)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .shadow(color: Color.black.opacity(0.22), radius: 14, x: 0, y: 8)
                                .accessibilityLabel(Text(verbatim: resumen?.textoAccesible ?? "Anuario de \(ano)"))
                                .accessibilityAddTraits(.isImage)
                        } else if preparando {
                            ProgressView("Maquetando el anuario…")
                                .frame(maxWidth: .infinity, minHeight: 320)
                        } else {
                            ContentUnavailableView("No se ha podido crear el anuario", systemImage: "book.closed")
                        }
                    }
                    .frame(maxWidth: 340, maxHeight: 470)

                    if let imagen {
                        ShareLink(
                            item: Image(uiImage: imagen),
                            preview: SharePreview(Text(verbatim: "Vuestro \(ano) en escapadas"), image: Image(uiImage: imagen))
                        ) {
                            Label("Compartir como imagen", systemImage: "photo")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(EstiloBotonPrincipal())
                    }
                    if let pdf {
                        ShareLink(item: pdf) {
                            Label("Compartir en PDF", systemImage: "doc.richtext")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(Tema.coral)
                    }

                    Text("Cuenta las escapadas ya vividas que empezaron ese año y, aparte, los planes de un día. Se crea en este iPhone y no se sube a ningún sitio.")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                        .multilineTextAlignment(.center)
                } else {
                    ContentUnavailableView(
                        "Aún no hay anuario",
                        systemImage: "book.closed",
                        description: Text("Cuando terminéis vuestra primera escapada, aquí saldrá vuestro año.")
                    )
                    .padding(.top, 40)
                }
            }
            .padding()
        }
        .background(Tema.papel)
        .navigationTitle("Vuestro año en escapadas")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: ano) {
            guard let ano else { return }
            preparando = true
            imagen = nil
            pdf = nil
            let calculado = ResumenAno.calcular(
                ano: ano,
                escapadas: escapadas,
                retos: { almacen.retosDe($0).filter(\.completado).count },
                gastado: { almacen.totalGastado($0) },
                planes: almacen.planes
            )
            let resultado = ExportadorRevista.crear(
                vista: PortadaAno(resumen: calculado),
                nombre: "Anuario - Escapadas \(ano)"
            )
            resumen = calculado
            imagen = resultado.imagen
            pdf = resultado.pdf
            preparando = false
        }
    }
}
