import SwiftUI
import UIKit

// ============================================================================
// LA REVISTA DEL VIAJE (ficha › menú ⋯ › La revista del viaje)
// Una portada de revista con el resumen del viaje: la foto del destino, el
// título, los números (días, planes, retos, gastado), vuestro momento favorito
// y hasta tres fotos de los retos. Se crea en el iPhone con ImageRenderer y se
// comparte como imagen o como PDF. No se sube a ningún sitio.
// ============================================================================

/// Todo lo que sale en la portada, ya preparado (fotos incluidas): así la vista
/// no espera a nada y la imagen sale completa.
struct DatosRevista {
    var titulo: String
    var destino: String
    var fechas: String
    var emoji: String
    var numero: Int                 // «Nº 7»: el viaje número tantos, por fecha
    var foto: UIImage?
    var archivoFoto: String?        // para el crédito de Wikimedia Commons
    var degradado: LinearGradient
    var dias: Int
    var planes: Int
    var planesHechos: Bool          // viaje ya vivido: cuenta los planes hechos
    var retos: Int
    var gastado: Double
    var media: Double?              // valoración media (1–5)
    var frase: String               // momento favorito o recuerdo
    var fotosRetos: [UIImage]
    var sello: Sello? = nil         // solo en viajes ya vividos (Sellos.swift)

    /// Junta los datos del viaje y descarga lo que falte (portada y fotos de retos).
    @MainActor
    static func preparar(_ e: Escapada, almacen: Almacen) async -> DatosRevista {
        let portadas = ServicioPortadas.compartido
        await portadas.cargar(destino: e.destino, pais: e.paisCodigo)

        let planes = PlanVariosDias.sinRepetir(almacen.actividadesDe(e.id))
        let retos = almacen.retosDe(e.id).filter { $0.completado }
        let orden = almacen.escapadas.sorted { $0.fechaInicio < $1.fechaInicio }
        let numero = (orden.firstIndex { $0.id == e.id } ?? 0) + 1

        // Hasta 3 fotos de retos (las más recientes que estén en la nube o en el iPhone).
        var fotos: [UIImage] = []
        for r in retos.sorted(by: { ($0.fotoEn ?? $0.creadoEn) > ($1.fotoEn ?? $1.creadoEn) }) {
            if fotos.count >= 3 { break }
            if almacen.fotosSinDatos.contains(r.claveFoto) { continue }
            var datos = almacen.fotosDescargadas[r.claveFoto]
            if datos == nil { datos = await almacen.descargarDatos(.fotos, id: r.id) }
            if let datos, let imagen = CacheImagenes.miniatura(datos, clave: "revista-\(r.claveFoto)", ladoPixeles: 420) {
                fotos.append(imagen)
            }
        }

        let momento = e.momentoFavorito.recortado
        let recuerdo = e.recuerdo.recortado
        var frase = momento.isEmpty ? recuerdo : momento
        if frase.count > 170 { frase = String(frase.prefix(167)) + "…" }

        return DatosRevista(
            titulo: e.titulo.recortado.isEmpty ? e.destino : e.titulo,
            destino: ServicioPortadas.tituloBusqueda(e.destino),
            fechas: textoFechas(e),
            emoji: e.icono,
            numero: numero,
            foto: portadas.imagen(destino: e.destino, pais: e.paisCodigo),
            archivoFoto: portadas.archivo(destino: e.destino, pais: e.paisCodigo),
            degradado: Tema.degradado(para: e.destino),
            dias: e.totalDias,
            planes: e.yaVivida ? planes.filter { $0.completada }.count : planes.count,
            planesHechos: e.yaVivida,
            retos: retos.count,
            gastado: almacen.gastosDe(e.id).reduce(0) { $0 + $1.importe },
            media: e.valoracion.media,
            frase: frase,
            fotosRetos: fotos,
            sello: e.yaVivida ? CatalogoSellos.sello(para: e) : nil
        )
    }

    /// «12 – 16 de marzo de 2026» o «30 de noviembre – 1 de diciembre de 2026».
    /// Siempre en español (la app aún no declara su idioma y el iPhone la ponía en inglés).
    static func textoFechas(_ e: Escapada) -> String {
        let espanol = Locale(identifier: "es_ES")
        let cal = Calendar.current
        let fin = e.fechaFin.formatted(.dateTime.day().month(.wide).year().locale(espanol))
        if cal.isDate(e.fechaInicio, inSameDayAs: e.fechaFin) { return fin }
        if cal.isDate(e.fechaInicio, equalTo: e.fechaFin, toGranularity: .month) {
            return "\(cal.component(.day, from: e.fechaInicio)) – \(fin)"
        }
        let mismoAno = cal.isDate(e.fechaInicio, equalTo: e.fechaFin, toGranularity: .year)
        let inicio = mismoAno
            ? e.fechaInicio.formatted(.dateTime.day().month(.wide).locale(espanol))
            : e.fechaInicio.formatted(.dateTime.day().month(.wide).year().locale(espanol))
        return "\(inicio) – \(fin)"
    }
}

// MARK: - La portada (tamaño fijo: 360 × 640 puntos, a ×3 = 1080 × 1920 píxeles)
// Formato 9:16 (el de las historias del móvil). Con 540 de alto lo de abajo no cabía
// cuando había cita y fotos de retos, y la imagen salía cortada.

struct PortadaRevista: View {
    let datos: DatosRevista

    static let ancho: CGFloat = 360
    static let alto: CGFloat = 640
    /// Alto de la foto de arriba; el resto (320) es para los números, la cita, las fotos y el pie.
    static let altoFoto: CGFloat = 320

    var body: some View {
        VStack(spacing: 0) {
            cabecera
            cuerpo
        }
        .frame(width: Self.ancho, height: Self.alto)
        .background(Tema.papel)
    }

    // Foto a sangre con la cabecera de la revista y el título encima.
    private var cabecera: some View {
        ZStack(alignment: .bottomLeading) {
            Rectangle()
                .fill(datos.degradado)
                .overlay {
                    if let foto = datos.foto {
                        Image(uiImage: foto)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Text(datos.emoji)
                            .font(.system(size: 84))
                            .shadow(color: Color.black.opacity(0.15), radius: 8, x: 0, y: 4)
                    }
                }
                .clipped()
            Tema.veloFoto
            // Velo de arriba, para leer la cabecera sobre cielos claros.
            LinearGradient(colors: [Color.black.opacity(0.45), Color.black.opacity(0)], startPoint: .top, endPoint: .center)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("NUESTRAS ESCAPADAS")
                        .font(.system(size: 13, weight: .heavy, design: .serif))
                        .tracking(2.4)
                    Spacer()
                    Text("Nº \(datos.numero)")
                        .font(.system(size: 13, weight: .bold, design: .serif))
                }
                .foregroundStyle(Color.white)
                Rectangle()
                    .fill(Color.white.opacity(0.7))
                    .frame(height: 1)
                    .padding(.top, 6)

                Spacer(minLength: 0)

                Text(datos.destino.uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.6)
                    .foregroundStyle(Color.white.opacity(0.9))
                Text(datos.titulo)
                    .font(.system(size: 36, weight: .bold, design: .serif))
                    .foregroundStyle(Color.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.55)
                    .padding(.top, 2)
                Text(datos.fechas)
                    .font(.system(size: 13, weight: .medium, design: .serif))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .padding(.top, 4)
            }
            .padding(18)
        }
        .frame(width: Self.ancho, height: Self.altoFoto)
    }

    private var cuerpo: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Los números del viaje, como en un reportaje.
            HStack(alignment: .top, spacing: 0) {
                cifra("\(datos.dias)", datos.dias == 1 ? "día" : "días")
                cifra("\(datos.planes)", datos.planesHechos ? "planes hechos" : (datos.planes == 1 ? "plan" : "planes"))
                cifra("\(datos.retos)", datos.retos == 1 ? "reto" : "retos")
                cifra(datos.gastado.formatted(.currency(code: "EUR").precision(.fractionLength(0))), "gastado")
            }

            // El sello del viaje (ya vivido) va estampado en tinta encima de la cita, como en
            // un pasaporte (igual que en la web): no ocupa sitio propio ni mueve nada.
            Rectangle()
                .fill(Tema.linea)
                .frame(height: 1)
                .overlay(alignment: .topTrailing) {
                    if let sello = datos.sello {
                        VistaSello(sello: sello, lado: 104)
                            .opacity(0.9)
                            .blendMode(.multiply)
                            .offset(x: 8, y: 4)
                            .allowsHitTesting(false)
                    }
                }
                .zIndex(1)

            if !datos.frase.isEmpty {
                frase(lineas: 3)
            }

            if !datos.fotosRetos.isEmpty {
                let ladoFoto: CGFloat = 80
                HStack(spacing: 8) {
                    ForEach(Array(datos.fotosRetos.enumerated()), id: \.offset) { _, foto in
                        Image(uiImage: foto)
                            .resizable()
                            .scaledToFill()
                            .frame(width: ladoFoto, height: ladoFoto)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }

            Spacer(minLength: 0)

            HStack(alignment: .center, spacing: 8) {
                SelloMarca(lado: 26)
                if let media = datos.media {
                    Text("★ " + media.formatted(.number.precision(.fractionLength(1))))
                        .font(.system(size: 12, weight: .bold, design: .serif))
                        .foregroundStyle(Tema.ambar)
                }
                Spacer(minLength: 4)
                if datos.foto != nil {
                    Text(datos.archivoFoto.map { "Foto: Wikimedia Commons · \($0)" } ?? "Foto: Wikimedia Commons")
                        .font(.system(size: 7))
                        .foregroundStyle(Tema.tintaSuave)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(width: Self.ancho, height: Self.alto - Self.altoFoto, alignment: .topLeading)
    }

    private func frase(lineas: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("«\(datos.frase)»")
                .font(.system(size: 15, weight: .regular, design: .serif).italic())
                .foregroundStyle(Tema.tinta)
                .lineLimit(lineas)
                .minimumScaleFactor(0.75)
            Text("— Vuestro momento favorito")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Tema.coral)
        }
    }

    private func cifra(_ valor: String, _ etiqueta: String) -> some View {
        VStack(spacing: 2) {
            Text(valor)
                .font(.system(size: 22, weight: .bold, design: .serif).monospacedDigit())
                .foregroundStyle(Tema.tinta)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(etiqueta.uppercased())
                .font(.system(size: 8, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Tema.tintaSuave)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Crear la imagen y el PDF

enum ExportadorRevista {
    /// La portada como imagen (1080 × 1920) y como PDF (en la carpeta temporal).
    @MainActor
    static func crear(_ datos: DatosRevista) -> (imagen: UIImage?, pdf: URL?) {
        // Siempre en claro y con la letra de tamaño normal: la revista sale igual en cualquier iPhone.
        let vista = PortadaRevista(datos: datos)
            .environment(\.colorScheme, .light)
            .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: vista)
        renderer.scale = 3
        let imagen = renderer.uiImage

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(nombreArchivo(datos.titulo) + ".pdf")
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

    /// "Revista - Roma 2026" sin caracteres que no valen en un nombre de archivo.
    static func nombreArchivo(_ titulo: String) -> String {
        let prohibidos = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let limpio = titulo.components(separatedBy: prohibidos).joined(separator: " ").recortado
        return "Revista - " + (limpio.isEmpty ? "Escapada" : String(limpio.prefix(60)))
    }
}

// MARK: - La ventana

struct RevistaViajeView: View {
    @Environment(Almacen.self) var almacen
    @Environment(\.dismiss) private var dismiss

    let escapada: Escapada

    @State private var imagen: UIImage? = nil
    @State private var pdf: URL? = nil
    @State private var preparando = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Group {
                        if let imagen {
                            Image(uiImage: imagen)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .shadow(color: Color.black.opacity(0.22), radius: 14, x: 0, y: 8)
                                .accessibilityLabel("Portada de la revista de \(escapada.titulo)")
                        } else if preparando {
                            ProgressView("Maquetando la portada…")
                                .frame(maxWidth: .infinity, minHeight: 320)
                        } else {
                            ContentUnavailableView("No se ha podido crear la revista", systemImage: "newspaper")
                        }
                    }
                    // Entera en pantalla junto a los botones (sin tener que bajar para verla).
                    .frame(maxWidth: 340, maxHeight: 470)

                    if let imagen {
                        ShareLink(
                            item: Image(uiImage: imagen),
                            preview: SharePreview("Revista: \(escapada.titulo)", image: Image(uiImage: imagen))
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

                    Text("Se crea en este iPhone y no se sube a ningún sitio. Con «Compartir como imagen» también la podéis guardar en Fotos.")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                        .multilineTextAlignment(.center)
                }
                .padding()
            }
            .background(Tema.papel)
            .navigationTitle("La revista del viaje")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .task {
                let datos = await DatosRevista.preparar(escapada, almacen: almacen)
                let resultado = ExportadorRevista.crear(datos)
                imagen = resultado.imagen
                pdf = resultado.pdf
                preparando = false
            }
        }
    }
}
