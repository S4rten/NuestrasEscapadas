import SwiftUI

// ============================================================================
// PASAPORTE DE SELLOS (Recuerdos › Pasaporte de sellos)
// Todos los sellos conseguidos, en orden de viaje, sobre una página de papel.
// Si habéis ido dos veces al mismo sitio, el sello sale una vez con «×2».
// Debajo, si queréis, las ciudades del catálogo que aún os faltan, en gris.
// ============================================================================

/// Un sello del pasaporte con los viajes que lo consiguieron.
struct SelloPasaporte: Identifiable {
    var id: String { sello.clave }
    let sello: Sello                // el del primer viaje (su fecha y su giro)
    let escapadas: [Escapada]       // de la más antigua a la más reciente

    var veces: Int { escapadas.count }
}

enum Pasaporte {
    /// Los sellos de los viajes ya vividos, del primero al último.
    static func sellos(_ escapadas: [Escapada]) -> [SelloPasaporte] {
        var grupos: [String: (sello: Sello, viajes: [Escapada])] = [:]
        var orden: [String] = []
        for e in escapadas.filter(\.yaVivida).sorted(by: { $0.fechaInicio < $1.fechaInicio }) {
            guard let s = CatalogoSellos.sello(para: e) else { continue }
            if grupos[s.clave] == nil {
                grupos[s.clave] = (s, [])
                orden.append(s.clave)
            }
            grupos[s.clave]?.viajes.append(e)
        }
        return orden.compactMap { k in grupos[k].map { SelloPasaporte(sello: $0.sello, escapadas: $0.viajes) } }
    }

    /// Ciudades del catálogo que aún no tenéis (primero las detalladas).
    static func faltan(_ conseguidos: [SelloPasaporte]) -> [CiudadSello] {
        let tengo = Set(conseguidos.map(\.id))
        return CatalogoSellos.ciudades.filter { !tengo.contains($0.clave) }
    }

    /// Cuántas ciudades del catálogo tenéis.
    static func ciudadesDelCatalogo(_ conseguidos: [SelloPasaporte]) -> Int {
        conseguidos.filter { $0.id.hasPrefix("ciudad-") }.count
    }
}

extension CatalogoSellos {
    /// El sello de una ciudad que aún no tenéis (sin fecha), para verlo en gris.
    static func selloDeMuestra(_ c: CiudadSello) -> Sello {
        Sello(clave: c.clave, titulo: c.nombre, subtitulo: nil, fecha: "··.··.····",
              forma: c.forma, tinta: c.tinta, dibujo: c.dibujo, simbolo: c.simbolo,
              semilla: semilla(c.nombre))
    }
}

// MARK: - La página

struct PasaporteSellosView: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion

    @State private var verFaltan = false
    @State private var repitiendo: SelloAnimado? = nil

    /// Papel del pasaporte: siempre claro, para que la tinta se lea también en modo oscuro.
    static let papel = Color(red: 0.992, green: 0.976, blue: 0.945)

    private var sellos: [SelloPasaporte] {
        Pasaporte.sellos(almacen.escapadas.filter { !$0.sorpresaOculta(para: sesion.miId) })
    }

    var body: some View {
        let lista = sellos
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if lista.isEmpty {
                    ContentUnavailableView(
                        "Aún no hay sellos",
                        systemImage: "seal",
                        description: Text("Cuando termine una escapada, su sello aparecerá aquí.")
                    )
                    .padding(.top, 40)
                } else {
                    resumen(lista)
                    pagina(lista)
                }
                faltan(lista)
            }
            .padding()
        }
        .fondoPapel()
        .navigationTitle("Pasaporte de sellos")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $repitiendo) { s in
            SelloConseguidoView(sello: s.sello, titulo: s.titulo) {
                sinAnimacion { repitiendo = nil }
            }
            .presentationBackground(.clear)
        }
    }

    private func resumen(_ lista: [SelloPasaporte]) -> some View {
        let total = CatalogoSellos.ciudades.count
        let deCatalogo = Pasaporte.ciudadesDelCatalogo(lista)
        let paises = Set(lista.compactMap { $0.escapadas.first?.paisCodigo.recortado.uppercased() }.filter { !$0.isEmpty }).count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(lista.count)")
                    .font(.cifra(.largeTitle))
                    .foregroundStyle(Tema.coral)
                Text(lista.count == 1 ? "sello" : "sellos")
                    .font(.titular(.title3))
                    .foregroundStyle(Tema.tinta)
                Spacer()
                if paises > 0 {
                    Text(paises == 1 ? "1 país" : "\(paises) países")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Tema.tintaSuave)
                }
            }
            BarraProgreso(valor: Double(deCatalogo) / Double(max(total, 1)), color: Tema.coral, alto: 6)
            Text("\(deCatalogo) de \(total) ciudades del catálogo")
                .font(.caption)
                .foregroundStyle(Tema.tintaSuave)
        }
        // VoiceOver: todo el resumen en una frase.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(Self.textoResumen(sellos: lista.count, paises: paises,
                                                    deCatalogo: deCatalogo, total: total)))
    }

    static func textoResumen(sellos: Int, paises: Int, deCatalogo: Int, total: Int) -> String {
        var t = sellos == 1 ? "1 sello" : "\(sellos) sellos"
        if paises > 0 { t += paises == 1 ? " de 1 país" : " de \(paises) países" }
        return t + ". \(deCatalogo) de \(total) ciudades del catálogo."
    }

    /// Lo que lee VoiceOver de un sello del pasaporte (el «×2» no se ve dentro del dibujo).
    static func textoSello(_ s: SelloPasaporte) -> String {
        var t = s.sello.descripcion
        if s.veces > 1 {
            let viajes = s.escapadas.map { "\($0.titulo) \(CatalogoSellos.ano($0.fechaInicio))" }
            t += ". Conseguido \(s.veces) veces: " + viajes.joined(separator: ", ")
        }
        return t
    }

    /// La página del pasaporte: tocar un sello abre su viaje; mantenerlo pulsado, volver a sellarlo.
    private func pagina(_ lista: [SelloPasaporte]) -> some View {
        // Cada sello va en su propia función: todo junto era demasiado para el compilador.
        let columnas: [GridItem] = [GridItem(.adaptive(minimum: 104), spacing: 4)]
        return LazyVGrid(columns: columnas, spacing: 10) {
            ForEach(lista) { s in
                celda(s)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous)
                .fill(Self.papel)
                .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous)
                .strokeBorder(Color.black.opacity(0.06), lineWidth: 1)
        )
    }

    /// Un sello de la página: tocarlo abre su viaje; mantenerlo pulsado, volver a sellarlo.
    private func celda(_ s: SelloPasaporte) -> some View {
        NavigationLink(value: s.escapadas.last?.id ?? "") {
            dibujoSello(s)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Abre la escapada")
        // El menú de mantener pulsado, también con VoiceOver (desliza arriba o abajo).
        .accessibilityAction(named: "Volver a sellar") {
            volverASellar(s)
        }
        .contextMenu {
            menuSello(s)
        }
    }

    private func dibujoSello(_ s: SelloPasaporte) -> some View {
        VistaSello(sello: s.sello, lado: 108)
            .overlay(alignment: .topTrailing) {
                if s.veces > 1 {
                    Text("×\(s.veces)")
                        .font(.caption2.bold())
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(s.sello.tinta.color))
                }
            }
            // Una sola frase para VoiceOver, con el «×2» y los viajes.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(Self.textoSello(s)))
    }

    @ViewBuilder
    private func menuSello(_ s: SelloPasaporte) -> some View {
        Button {
            volverASellar(s)
        } label: {
            Label("Volver a sellar", systemImage: "seal")
        }
        if s.veces > 1 {
            Section("Viajes") {
                ForEach(s.escapadas) { e in
                    Text("\(e.titulo) · \(CatalogoSellos.ano(e.fechaInicio))")
                }
            }
        }
    }

    private func volverASellar(_ s: SelloPasaporte) {
        let titulo: String = s.escapadas.last?.titulo ?? s.sello.titulo
        sinAnimacion {
            repitiendo = SelloAnimado(id: s.id, sello: s.sello, titulo: titulo)
        }
    }

    @ViewBuilder
    private func faltan(_ lista: [SelloPasaporte]) -> some View {
        let pendientes = Pasaporte.faltan(lista)
        if !pendientes.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { verFaltan.toggle() }
                } label: {
                    HStack {
                        Label(verFaltan ? "Ocultar los que faltan" : "Ver los \(pendientes.count) que os faltan",
                              systemImage: verFaltan ? "chevron.up" : "chevron.down")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                    }
                }
                .tint(Tema.coral)
                .accessibilityValue(verFaltan ? "Abierto" : "Cerrado")

                if verFaltan {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 4)], spacing: 6) {
                        ForEach(pendientes, id: \.clave) { c in
                            VistaSello(sello: CatalogoSellos.selloDeMuestra(c), lado: 84)
                                .grayscale(1)
                                .opacity(0.3)
                                .accessibilityLabel("\(c.nombre), aún sin sello")
                        }
                    }
                    Text("Los sellos detallados llevan el monumento de la ciudad. Las demás ciudades del mundo os darán el sello de su país.")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                }
            }
        }
    }
}

/// Cambia algo sin la animación del sistema (la de la hoja que sube desde abajo):
/// la animación del sello ya tiene la suya.
func sinAnimacion(_ cambio: () -> Void) {
    var t = Transaction()
    t.disablesAnimations = true
    withTransaction(t, cambio)
}
