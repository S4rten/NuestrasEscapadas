import SwiftUI
import UIKit
import CoreLocation

// ============================================================================
// WISHLIST DE LA PAREJA: sitios y experiencias que queréis hacer algún día.
//  · Cada uno marca sus ganas (👍 / 👎) y se ordena por lo que más os apetece.
//  · "Sorpréndeme": sortea un deseo (los que más os gustan tienen más papeletas).
//  · Se convierte en escapada con un toque, y se detecta solo si ya está
//    planeado o si ya lo habéis vivido.
//  · Todo se sincroniza en tiempo real entre los dos iPhones.
// ============================================================================

private enum OrdenDeseos: String, CaseIterable, Identifiable {
    case ganas = "Más ganas"
    case recientes = "Recientes"

    var id: String { rawValue }
}

private enum HojaDeseo: Identifiable {
    case nuevo
    case editar(Deseo)
    case convertir(Deseo)

    var id: String {
        switch self {
        case .nuevo: return "nuevo"
        case .editar(let d): return "editar-\(d.id)"
        case .convertir(let d): return "convertir-\(d.id)"
        }
    }
}

struct DeseosView: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion

    @State private var textoNuevo = ""
    @State private var categoriaNueva: CategoriaDeseo = .destino
    @State private var filtro: CategoriaDeseo? = nil
    @State private var orden: OrdenDeseos = .ganas
    @State private var verCumplidos = false
    @State private var hoja: HojaDeseo? = nil

    @State private var elegido: Deseo? = nil
    @State private var sorteando = false
    @State private var celebracion: String? = nil

    // MARK: Datos

    private var filtrados: [Deseo] {
        almacen.deseos.filter { filtro == nil || $0.categoria == filtro }
    }

    private var pendientes: [Deseo] {
        let lista = filtrados.filter { !$0.cumplido }
        switch orden {
        case .ganas:
            return lista.sorted { a, b in
                let pa = puntuacion(a.votos)
                let pb = puntuacion(b.votos)
                return pa != pb ? pa > pb : a.creadoEn > b.creadoEn
            }
        case .recientes:
            return lista.sorted { $0.creadoEn > $1.creadoEn }
        }
    }

    private var cumplidos: [Deseo] {
        filtrados.filter { $0.cumplido }
            .sorted { ($0.cumplidoEn ?? $0.creadoEn) > ($1.cumplidoEn ?? $1.creadoEn) }
    }

    private var gustanALosDos: Int {
        guard almacen.miembros.count >= 2 else { return 0 }
        return almacen.deseos.filter { d in
            !d.cumplido && almacen.miembros.allSatisfy { d.votos[$0.id] == 1 }
        }.count
    }

    /// Escapada que encaja con el deseo. Nunca destapa sorpresas ocultas.
    ///  1. Si el deseo es un país entero ("Italia"): cualquier escapada a ese país.
    ///  2. Si tiene coordenadas: una escapada a menos de 40 km ("Roma" = "Rome").
    ///  3. Si no se pudo localizar: comparando los nombres.
    private func escapadaRelacionada(_ d: Deseo) -> Escapada? {
        let candidatas = almacen.escapadas
            .filter { !$0.sorpresaOculta(para: sesion.miId) }
            .sorted { $0.fechaInicio > $1.fechaInicio }

        if d.esPais && !d.paisCodigo.isEmpty {
            return candidatas.first { $0.paisCodigo.uppercased() == d.paisCodigo.uppercased() }
        }

        if let lat = d.latitud, let lon = d.longitud {
            let punto = CLLocation(latitude: lat, longitude: lon)
            let cercana = candidatas.first { e in
                guard let elat = e.latitud, let elon = e.longitud else { return false }
                return punto.distance(from: CLLocation(latitude: elat, longitude: elon)) < 40_000
            }
            if let cercana = cercana { return cercana }
        }

        let clave = d.textoUbicacion.lowercased()
        guard clave.count >= 3 else { return nil }
        return candidatas.first { e in
            let destino = e.destino.recortado.lowercased()
            guard !destino.isEmpty else { return false }
            return destino.contains(clave) || clave.contains(destino)
        }
    }

    /// Cambia cada vez que hay un deseo cuyo lugar no se ha buscado todavía.
    private var firmaUbicaciones: String {
        almacen.deseos
            .filter { !$0.textoUbicacion.isEmpty && $0.textoUbicacion != $0.ubicacionBuscada }
            .map { "\($0.id):\($0.textoUbicacion)" }
            .joined(separator: "|")
    }

    /// Localiza (país y coordenadas) los deseos nuevos o con el lugar cambiado.
    private func localizarDeseos() async {
        let pendientes = almacen.deseos.filter {
            !$0.textoUbicacion.isEmpty && $0.textoUbicacion != $0.ubicacionBuscada
        }
        guard !pendientes.isEmpty else { return }
        try? await Task.sleep(nanoseconds: 800_000_000)   // espera a que termine de escribirse
        let geocoder = CLGeocoder()
        // Apple limita las búsquedas seguidas: como mucho 10 por vez.
        for d in pendientes.prefix(10) {
            if Task.isCancelled { return }
            let texto = d.textoUbicacion
            var campos: [String: Any] = ["ubicacionBuscada": texto]
            if let marca = try? await geocoder.geocodeAddressString(texto).first {
                if let ubicacion = marca.location {
                    campos["latitud"] = ubicacion.coordinate.latitude
                    campos["longitud"] = ubicacion.coordinate.longitude
                }
                campos["paisCodigo"] = marca.isoCountryCode ?? ""
                // Es un país entero si no hay ciudad ni región (ej: "Italia", "Japón").
                campos["esPais"] = marca.locality == nil && marca.administrativeArea == nil && marca.isoCountryCode != nil
            } else {
                campos["latitud"] = NSNull()
                campos["longitud"] = NSNull()
                campos["paisCodigo"] = ""
                campos["esPais"] = false
            }
            almacen.actualizar(d.id, en: .deseos, campos: campos)
        }
    }

    // MARK: Vista

    var body: some View {
        List {
            if let texto = celebracion {
                Section {
                    Text(texto)
                        .font(.titular(.headline))
                        .foregroundStyle(Tema.tinta)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .listRowBackground(Tema.salvia.opacity(0.15))
                }
            }

            seccionResumen

            if elegido != nil || sorteando {
                seccionSorteo
            }

            seccionAnadir

            Section {
                filtros
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            Section {
                if pendientes.isEmpty {
                    Text(almacen.deseos.isEmpty
                         ? "Aún no hay deseos. Apuntad ese sitio del que siempre habláis 😉"
                         : "No hay deseos pendientes con este filtro.")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                }
                ForEach(pendientes) { d in
                    fila(d)
                }
            } header: {
                HStack {
                    CabeceraSeccion(titulo: "Pendientes · \(pendientes.count)")
                    Spacer()
                    Picker("Orden", selection: $orden) {
                        ForEach(OrdenDeseos.allCases) { o in
                            Text(o.rawValue).tag(o)
                        }
                    }
                    .pickerStyle(.menu)
                    .font(.caption)
                }
                .textCase(nil)
            } footer: {
                if !pendientes.isEmpty {
                    Text("Marca tus ganas con 👍 / 👎. Desliza a la derecha para marcarlo como cumplido y a la izquierda para borrarlo. Mantén pulsado para más opciones.")
                }
            }

            if !cumplidos.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $verCumplidos) {
                        ForEach(cumplidos) { d in
                            filaCumplido(d)
                        }
                    } label: {
                        Label("Cumplidos · \(cumplidos.count)", systemImage: "checkmark.seal.fill")
                            .font(.titular(.headline))
                            .foregroundStyle(Tema.salvia)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .fondoPapel()
        .scrollDismissesKeyboard(.interactively)
        .task(id: firmaUbicaciones) { await localizarDeseos() }
        .animation(.default, value: almacen.deseos.map { "\($0.id)\($0.cumplido)\(puntuacion($0.votos))" })
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    hoja = .nuevo
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                }
            }
        }
        .sheet(item: $hoja) { h in
            switch h {
            case .nuevo:
                FormularioDeseo(existente: nil)
            case .editar(let d):
                FormularioDeseo(existente: d)
            case .convertir(let d):
                NuevaEscapadaView(
                    existente: nil,
                    tituloSugerido: d.titulo,
                    destinoSugerido: d.lugar.isEmpty ? d.titulo : d.lugar,
                    iconoSugerido: d.categoria.emoji
                )
            }
        }
    }

    // MARK: Secciones

    private var seccionResumen: some View {
        let total = almacen.deseos.count
        let hechos = almacen.deseos.filter { $0.cumplido }.count

        return Section {
            VStack(alignment: .leading, spacing: 10) {
                Antetitulo(texto: "Vuestra wishlist")
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(hechos)")
                        .font(.cifra(.largeTitle))
                        .foregroundStyle(Tema.tinta)
                    Text("de \(total) deseos cumplidos")
                        .font(.subheadline)
                        .foregroundStyle(Tema.tintaSuave)
                    Spacer()
                }
                BarraProgreso(valor: total > 0 ? Double(hechos) / Double(total) : 0, color: Tema.salvia, alto: 8)
                if gustanALosDos > 0 {
                    Text("❤️ \(gustanALosDos) \(gustanALosDos == 1 ? "deseo os apetece" : "deseos os apetecen") a los dos")
                        .font(.caption.bold())
                        .foregroundStyle(Tema.coral)
                }
                // El botón principal de la pestaña, como el de la portada: cápsula coral.
                Button {
                    sortear()
                } label: {
                    Label(sorteando ? "Sorteando…" : "Sorpréndeme: ¿qué hacemos ahora?", systemImage: "dice.fill")
                }
                .buttonStyle(EstiloBotonPrincipal())
                .disabled(sorteando || almacen.deseos.allSatisfy { $0.cumplido })
                .padding(.top, 4)
            }
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private var seccionSorteo: some View {
        Section {
            if let d = elegido {
                VStack(spacing: 10) {
                    Text(d.categoria.emoji)
                        .letraEscalable(54)
                    Text(d.titulo)
                        .font(.titular(.title2))
                        .foregroundStyle(Tema.tinta)
                        .multilineTextAlignment(.center)
                    if !d.lugar.isEmpty {
                        Text("📍 \(d.lugar)")
                            .font(.subheadline)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                    if !sorteando {
                        HStack {
                            Button {
                                hoja = .convertir(d)
                            } label: {
                                Label("Planear escapada", systemImage: "calendar.badge.plus")
                            }
                            .buttonStyle(.borderedProminent)

                            Button {
                                sortear()
                            } label: {
                                Label("Otra", systemImage: "arrow.clockwise")
                            }
                            .buttonStyle(.bordered)
                        }
                        Button("Cerrar") {
                            withAnimation { elegido = nil }
                        }
                        .font(.caption)
                        // Sin esto, tocar en cualquier parte de la tarjeta la cerraba.
                        .buttonStyle(.borderless)
                        .tint(Tema.tintaSuave)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .scaleEffect(sorteando ? 0.95 : 1)
                // Destacada, como el reto sorpresa del día.
                .listRowBackground(Tema.coralSuave)
            }
        } header: {
            CabeceraSeccion(titulo: sorteando ? "🎲 Sorteando…" : "🎲 ¡Os toca!")
        }
    }

    private var seccionAnadir: some View {
        Section {
            HStack(spacing: 10) {
                Menu {
                    ForEach(CategoriaDeseo.allCases) { c in
                        Button("\(c.emoji) \(c.nombre)") { categoriaNueva = c }
                    }
                } label: {
                    Text(categoriaNueva.emoji)
                        .font(.title2)
                        .cajaEscalable(40, relativoA: .title2)
                        .background(Tema.caja)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .accessibilityLabel("Tipo: \(categoriaNueva.nombre)")
                TextField("Nuevo deseo (ej: ver auroras boreales)", text: $textoNuevo)
                    .onSubmit { anadirRapido() }
                Button {
                    anadirRapido()
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                }
                .buttonStyle(.borderless)
                .disabled(textoNuevo.recortado.isEmpty)
            }
        } header: {
            Text("Añadir a la wishlist")
        } footer: {
            Text("Toca el emoji para elegir el tipo. Con el botón + de arriba puedes añadir también el lugar y notas.")
        }
    }

    private var filtros: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chipFiltro(titulo: "Todos", activo: filtro == nil) { filtro = nil }
                ForEach(CategoriaDeseo.allCases) { c in
                    let cuantos = almacen.deseos.filter { $0.categoria == c && !$0.cumplido }.count
                    if cuantos > 0 || filtro == c {
                        chipFiltro(titulo: "\(c.emoji) \(c.nombre) · \(cuantos)", activo: filtro == c) {
                            filtro = (filtro == c) ? nil : c
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }

    private func chipFiltro(titulo: String, activo: Bool, accion: @escaping () -> Void) -> some View {
        Button {
            withAnimation { accion() }
        } label: {
            Text(titulo)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(activo ? Tema.coral : Tema.tarjeta)
                .foregroundStyle(activo ? Color.white : Tema.tinta)
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(activo ? Color.clear : Tema.linea, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(activo ? .isSelected : [])
    }

    // MARK: Filas

    private func fila(_ d: Deseo) -> some View {
        let relacionada = escapadaRelacionada(d)

        return HStack(alignment: .top, spacing: 12) {
            Text(d.categoria.emoji)
                .font(.title2)
                .cajaEscalable(40, relativoA: .title2)
                .background(Tema.caja)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(d.titulo)
                    .font(.titular(.headline))
                    .foregroundStyle(Tema.tinta)
                if !d.lugar.isEmpty {
                    Text("📍 \(d.lugar)")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                }
                if !d.notas.isEmpty {
                    Text(d.notas)
                        .font(.caption2)
                        .foregroundStyle(Tema.tintaSuave)
                        .lineLimit(2)
                }
                if let e = relacionada {
                    if e.yaVivida {
                        Button {
                            cumplir(d)
                        } label: {
                            Label("Ya lo vivisteis en «\(e.titulo)». ¿Marcar cumplido?", systemImage: "checkmark.circle")
                                .font(.caption2.bold())
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(Tema.salvia)
                    } else {
                        Chip(texto: "📅 Planeado: \(e.titulo)", color: Tema.marino)
                    }
                }
                BotonesVoto(coleccion: .deseos, id: d.id, votos: d.votos)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { hoja = .editar(d) }
        .swipeActions(edge: .leading) {
            Button {
                cumplir(d)
            } label: {
                Label("Cumplido", systemImage: "checkmark.seal.fill")
            }
            .tint(Tema.salvia)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                almacen.borrarConDeshacer(id: d.id, de: .deseos, texto: "Deseo borrado")
            } label: {
                Label("Borrar", systemImage: "trash")
            }
        }
        .contextMenu {
            Button {
                hoja = .convertir(d)
            } label: {
                Label("Convertir en escapada", systemImage: "calendar.badge.plus")
            }
            Button {
                hoja = .editar(d)
            } label: {
                Label("Editar", systemImage: "pencil")
            }
            Button {
                cumplir(d)
            } label: {
                Label("Marcar como cumplido", systemImage: "checkmark.seal")
            }
        }
    }

    private func filaCumplido(_ d: Deseo) -> some View {
        HStack(spacing: 12) {
            Text(d.categoria.emoji)
                .font(.title3)
                .cajaEscalable(36, relativoA: .title3)
                .background(Tema.caja)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(d.titulo)
                    .font(.subheadline)
                    .strikethrough()
                    .foregroundStyle(Tema.tintaSuave)
                if let fecha = d.cumplidoEn {
                    Text("Cumplido el \(fecha.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption2)
                        .foregroundStyle(Tema.tintaSuave)
                }
            }
            Spacer()
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(Tema.salvia)
        }
        .swipeActions(edge: .leading) {
            Button {
                almacen.actualizar(d.id, en: .deseos, campos: ["cumplido": false, "cumplidoEn": NSNull()])
            } label: {
                Label("Pendiente", systemImage: "arrow.uturn.backward")
            }
            .tint(Tema.ambar)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                almacen.borrarConDeshacer(id: d.id, de: .deseos, texto: "Deseo borrado")
            } label: {
                Label("Borrar", systemImage: "trash")
            }
        }
    }

    // MARK: Acciones

    private func anadirRapido() {
        let t = textoNuevo.recortado
        guard !t.isEmpty else { return }
        var d = Deseo()
        d.titulo = t
        d.categoria = categoriaNueva
        d.creadoPorId = sesion.miId
        d.creadoEn = Date()
        d.votos = [sesion.miId: 1]          // quien lo apunta, lo quiere
        almacen.guardar(d, en: .deseos)
        textoNuevo = ""
    }

    private func cumplir(_ d: Deseo) {
        almacen.actualizar(d.id, en: .deseos, campos: ["cumplido": true, "cumplidoEn": Date()])
        if elegido?.id == d.id { elegido = nil }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation { celebracion = "🎉 ¡Deseo cumplido: \(d.titulo)!" }
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            withAnimation { celebracion = nil }
        }
    }

    /// Sorteo con "ruleta": va cambiando rápido y frena. Más ganas = más papeletas.
    private func sortear() {
        let candidatos = almacen.deseos.filter { !$0.cumplido && (filtro == nil || $0.categoria == filtro) }
        let todos = candidatos.isEmpty ? almacen.deseos.filter { !$0.cumplido } : candidatos
        guard !todos.isEmpty else { return }
        sorteando = true
        let golpe = UISelectionFeedbackGenerator()
        Task {
            for paso in 0..<14 {
                withAnimation(.easeInOut(duration: 0.08)) { elegido = todos.randomElement() }
                golpe.selectionChanged()
                try? await Task.sleep(nanoseconds: UInt64(50_000_000 + paso * 18_000_000))
            }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
                elegido = sorteoPonderado(todos)
                sorteando = false
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func sorteoPonderado(_ lista: [Deseo]) -> Deseo? {
        SorteoDeseos.elegir(lista)
    }
}

// ============================================================================
// SORTEO PONDERADO (aparte de la vista para poder probarlo en Tests/)
// ============================================================================

enum SorteoDeseos {
    /// Papeletas de cada deseo: 👎👎 = 1 · sin votos = 3 · 👍👍 = 5 (nunca menos de 1).
    static func papeletas(_ d: Deseo) -> Int {
        max(1, 3 + puntuacion(d.votos))
    }

    /// Elige un deseo: cuantas más papeletas, más fácil que salga.
    static func elegir<G: RandomNumberGenerator>(_ lista: [Deseo], usando generador: inout G) -> Deseo? {
        guard !lista.isEmpty else { return nil }
        let pesos = lista.map { papeletas($0) }
        let total = pesos.reduce(0, +)
        guard total > 0 else { return lista.randomElement(using: &generador) }
        var tirada = Int.random(in: 0..<total, using: &generador)
        for (i, peso) in pesos.enumerated() {
            if tirada < peso { return lista[i] }
            tirada -= peso
        }
        return lista.last
    }

    /// Igual, con el azar normal del iPhone.
    static func elegir(_ lista: [Deseo]) -> Deseo? {
        var generador = SystemRandomNumberGenerator()
        return elegir(lista, usando: &generador)
    }
}

// ============================================================================
// FORMULARIO: nuevo deseo o edición
// ============================================================================

struct FormularioDeseo: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var dismiss

    let existente: Deseo?

    @State private var titulo = ""
    @State private var lugar = ""
    @State private var notas = ""
    @State private var categoria: CategoriaDeseo = .destino
    @State private var cargado = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Tipo") {
                    Picker("Tipo", selection: $categoria) {
                        ForEach(CategoriaDeseo.allCases) { c in
                            Text("\(c.emoji) \(c.nombre)").tag(c)
                        }
                    }
                    .pickerStyle(.menu)
                }

                Section("¿Qué queréis hacer?") {
                    TextField("Ej: Dormir en un iglú", text: $titulo)
                }

                Section {
                    TextField("Lugar (opcional, ej: Laponia)", text: $lugar)
                        .textInputAutocapitalization(.words)
                } footer: {
                    Text("Si pones el lugar, al convertirlo en escapada ya saldrá como destino y la app detectará cuando lo tengáis planeado.")
                }

                Section("Notas") {
                    TextField("Mejor época, precio aproximado, enlaces…", text: $notas, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .fondoPapel()
            .navigationTitle(existente == nil ? "Nuevo deseo" : "Editar deseo")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear(perform: cargar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { guardar() }
                        .disabled(titulo.recortado.isEmpty)
                }
            }
        }
    }

    private func cargar() {
        guard !cargado else { return }
        cargado = true
        guard let d = existente else { return }
        titulo = d.titulo
        lugar = d.lugar
        notas = d.notas
        categoria = d.categoria
    }

    private func guardar() {
        if let d = existente {
            // Solo estos campos: así no se pisan los votos del otro.
            almacen.actualizar(d.id, en: .deseos, campos: [
                "titulo": titulo.recortado,
                "lugar": lugar.recortado,
                "notas": notas.recortado,
                "categoria": categoria.rawValue
            ])
        } else {
            var d = Deseo()
            d.titulo = titulo.recortado
            d.lugar = lugar.recortado
            d.notas = notas.recortado
            d.categoria = categoria
            d.creadoPorId = sesion.miId
            d.creadoEn = Date()
            d.votos = [sesion.miId: 1]
            almacen.guardar(d, en: .deseos)
        }
        dismiss()
    }
}
