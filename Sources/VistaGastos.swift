import SwiftUI

// ============================================================================
// PESTAÑA GASTOS: reparto 50/50 por persona (cada gasto guarda el ID de quien pagó)
// ============================================================================

struct GastosSecciones: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion

    let escapada: Escapada
    @Binding var hoja: HojaDetalle?

    var body: some View {
        let gastos = almacen.gastosDe(escapada.id)
        let resumen = ResumenGastos(gastos: gastos, miId: sesion.miId, pagos: almacen.pagosDe(escapada.id))
        let pareja = almacen.nombreDePareja(miId: sesion.miId)
        let hayPareja = almacen.hayPareja(miId: sesion.miId)
        let totalReservas = gastos.filter { $0.esDeReserva }.reduce(0) { $0 + $1.importe }

        // En una empresa no hay presupuesto ni gastos por día (manda la política de gastos).
        if almacen.capacidades.presupuesto {
            SeccionPresupuesto(escapada: escapada, gastado: resumen.total, hoja: $hoja, deReservas: totalReservas)
        }

        let fuera = almacen.gastosFueraDePolitica(escapada, gastos: gastos)

        Section {
            if almacen.esEmpresa {
                // Empresa: lo de cada viajero con la empresa, aprobación y CSV (GastosEmpresa.swift).
                ResumenGastosEmpresa(escapada: escapada, gastos: gastos, hoja: $hoja)
            } else if almacen.esGrupo {
                // Grupo de amigos: lo de cada persona y quién paga a quién (GastosGrupo.swift).
                ResumenGastosGrupo(escapada: escapada, gastos: gastos)
            } else {
                resumenPareja(resumen, pareja: pareja, hayPareja: hayPareja, totalReservas: totalReservas)
            }

            ForEach(gastos) { gasto in
                filaGasto(gasto, fueraDePolitica: fuera.contains(gasto.id))
                    .contentShape(Rectangle())
                    .onTapGesture { hoja = .gasto(gasto) }
                    .swipeActions(edge: .trailing) {
                        if puedeBorrar(gasto) {
                            Button(role: .destructive) {
                                borrar(gasto)
                            } label: {
                                Label("Borrar", systemImage: "trash")
                            }
                        }
                    }
                    .swipeActions(edge: .leading) {
                        if almacen.esEmpresa {
                            // El justificante (ticket o factura) va como los billetes, con el ID del gasto.
                            Button {
                                hoja = .billetes(reservaId: gasto.id, titulo: "Justificante · \(gasto.concepto)")
                            } label: {
                                Label("Justificante", systemImage: "doc.text.image")
                            }
                            .tint(Tema.marino)
                        }
                    }
                    .contextMenu {
                        if almacen.esEmpresa && almacen.soyGestor {
                            ForEach(AprobacionGasto.allCases) { estado in
                                Button {
                                    almacen.cambiarAprobacion(gasto, a: estado)
                                } label: {
                                    Label(estado.etiqueta, systemImage: estado == gasto.estadoAprobacion ? "checkmark" : "circle")
                                }
                            }
                        }
                    }
            }

            Button {
                hoja = .gasto(nil)
            } label: {
                Label(almacen.esEmpresa ? "Añadir gasto" : "Añadir gasto compartido", systemImage: "eurosign.circle.fill")
            }
        } header: {
            CabeceraSeccion(titulo: almacen.esEmpresa ? "Gastos del viaje" : "Gastos compartidos")
        } footer: {
            Text(textoPie)
        }

        if almacen.esEmpresa {
            SeccionAnticipos(escapada: escapada, hoja: $hoja)
        } else {
            SeccionPagosPareja(escapada: escapada)
        }

        if almacen.capacidades.presupuesto {
            // Presupuesto repartido por categorías, con sus barras (PresupuestoCategorias.swift).
            SeccionPresupuestoCategorias(escapada: escapada, gastos: gastos)
        }

        if almacen.capacidades.gastosPorDia && !gastos.isEmpty {
            SeccionGastosPorDia(escapada: escapada, gastos: gastos)
        }
    }

    private var textoPie: String {
        if almacen.esEmpresa {
            return almacen.soyGestor
                ? "Desliza un gasto a la derecha para ver o añadir su justificante. Mantén pulsado para aprobarlo o rechazarlo. Lo rechazado y lo pagado con la tarjeta de la empresa no se reembolsa."
                : "Desliza un gasto a la derecha para añadir su justificante (foto del ticket o la factura). Los gestores aprueban cada gasto; si cambias uno ya revisado, vuelve a quedar pendiente."
        }
        if almacen.esGrupo {
            return "Cada gasto se reparte a partes iguales entre quienes elijáis al añadirlo. «Pagado» apunta un pago para quedar en paz (no cuenta como gasto). Toca un gasto para editarlo y desliza para borrarlo."
        }
        return "Por defecto se reparte a medias; al añadir un gasto podéis cambiar el reparto. Toca un gasto para editarlo y desliza para borrarlo. Los precios que pongáis en Reservas (vuelos, trenes, alojamientos y entradas) aparecen aquí solos, con el total de todas las personas."
    }

    /// En una empresa, un gasto aprobado solo lo borra un gestor (también en las reglas).
    private func puedeBorrar(_ g: Gasto) -> Bool {
        !almacen.esEmpresa || almacen.soyGestor || g.estadoAprobacion != .aprobado
    }

    /// Con justificantes, se borran también (sin «Deshacer»: las fotos no se pueden recuperar).
    private func borrar(_ g: Gasto) {
        if almacen.billetesDe(reserva: g.id).isEmpty {
            almacen.borrarConDeshacer(id: g.id, de: .gastos, texto: "Gasto borrado")
        } else {
            almacen.borrarReserva(id: g.id, de: .gastos)
        }
    }

    /// Pareja: el total, lo que ha pagado cada uno, el saldo y «Saldar cuentas» (como siempre).
    @ViewBuilder
    private func resumenPareja(_ resumen: ResumenGastos, pareja: String, hayPareja: Bool, totalReservas: Double) -> some View {
            VStack(alignment: .leading, spacing: 12) {
                // El total en grande, como la cifra de un reportaje.
                VStack(alignment: .leading, spacing: 4) {
                    Antetitulo(texto: "Total del viaje")
                    Text(resumen.total.formatoDivisa())
                        .font(.cifra(.largeTitle))
                        .foregroundStyle(Tema.tinta)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    // Lo que le toca a cada uno según el reparto de cada gasto.
                    if resumen.total > 0 {
                        Text(textoPorPersona(resumen, pareja: pareja))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Tema.coral)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if totalReservas > 0 {
                        Text("🎫 Incluye \(totalReservas.formatoDivisa()) de reservas")
                            .font(.caption2)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                }

                // Lo que ha pagado cada uno, en dos cajas.
                HStack(spacing: 8) {
                    cajaPagado(sesion.miNombre, resumen.pagadoPorMi)
                    cajaPagado(pareja, resumen.pagadoPorPareja)
                }

                if resumen.total > 0 && hayPareja {
                    let enPaz = abs(resumen.saldo) < 0.01
                    HStack(spacing: 8) {
                        Image(systemName: enPaz ? "checkmark.seal.fill" : "arrow.left.arrow.right.circle.fill")
                            .foregroundStyle(enPaz ? Tema.salvia : Tema.coral)
                        Text(textoSaldo(resumen.saldo, pareja: pareja))
                            .font(.caption.bold())
                            .foregroundStyle(Tema.tinta)
                        Spacer()
                    }
                    .padding(10)
                    .background(enPaz ? Tema.salvia.opacity(0.12) : Tema.coralSuave,
                                in: RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous))
                }
            }
            .padding(.vertical, 6)

            if hayPareja && abs(resumen.saldo) >= 0.01 {
                FilaSaldarCuentas(escapada: escapada, saldo: resumen.saldo)
            }
    }

    /// "620,00 € por persona", o lo de cada uno si el reparto no es a medias.
    private func textoPorPersona(_ r: ResumenGastos, pareja: String) -> String {
        let mia = r.miParte
        let suya = r.total - r.miParte
        if abs(mia - suya) < 0.01 {
            return "\(mia.formatoDivisa()) por persona"
        }
        return "Por persona: \(sesion.miNombre) \(mia.formatoDivisa()) · \(pareja) \(suya.formatoDivisa())"
    }

    /// «Ha pagado Ana · 320,00 €», en una caja.
    private func cajaPagado(_ nombre: String, _ importe: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Ha pagado \(nombre)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Tema.tintaSuave)
                .lineLimit(1)
            Text(importe.formatoDivisa())
                .font(.cifra(.headline))
                .foregroundStyle(Tema.tinta)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Tema.caja, in: RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func textoSaldo(_ saldo: Double, pareja: String) -> String {
        if abs(saldo) < 0.01 {
            return "¡Estáis en paz!"
        } else if saldo > 0 {
            return "\(pareja) te debe \(saldo.formatoDivisa())"
        } else {
            return "Le debes \((-saldo).formatoDivisa()) a \(pareja)"
        }
    }

    /// "Todo de Ana", "Todo de Eric" o "Reparto 70 / 30" (nil si es a medias).
    private func textoRepartoConNombres(_ gasto: Gasto) -> String? {
        if almacen.esEmpresa { return nil }             // en una empresa no se reparte
        if almacen.esGrupo { return textoRepartoGrupo(gasto) }
        let pagueYo = gasto.pagadoPorId == sesion.miId
        let pagador = pagueYo ? sesion.miNombre : almacen.nombre(de: gasto.pagadoPorId, miId: sesion.miId)
        let otro = pagueYo ? almacen.nombreDePareja(miId: sesion.miId) : sesion.miNombre
        switch ModoReparto.para(gasto.porcentajePagador) {
        case .aMedias: return nil
        case .todoQuienPaga: return "Todo de \(pagador)"
        case .todoElOtro: return "Todo de \(otro)"
        case .personalizado: return textoRepartoCorto(gasto.porcentajePagador)
        }
    }

    /// Grupo: «Entre Ana y Luis» si no es entre todos (nil si es entre todos).
    private func textoRepartoGrupo(_ gasto: Gasto) -> String? {
        let todos = almacen.miembros.map(\.id)
        let entre = CuentasGrupo.participantes(gasto, todos: todos)
        if Set(entre) == Set(todos) { return nil }
        let nombres = entre.map { $0 == sesion.miId ? sesion.miNombre : almacen.nombre(de: $0, miId: sesion.miId) }
        return entre.count == 1 ? "Solo de \(nombres[0])" : "Entre \(Almacen.listaDeNombres(nombres))"
    }

    /// "🎫 Precio de una reserva" o, si es para varias personas, "🎫 Reserva: 2 personas × 120,00 €".
    private func textoReserva(_ gasto: Gasto) -> String {
        guard gasto.unidades > 1 else { return "🎫 Precio de una reserva" }
        let porPersona = gasto.importe / Double(gasto.unidades)
        return "🎫 Reserva: \(gasto.unidades) personas × \(porPersona.formatoDivisa())"
    }

    /// Empresa: «💳 Tarjeta de empresa · Proyecto X · 📎 1».
    private func textoEmpresa(_ gasto: Gasto) -> String {
        var partes: [String] = []
        if gasto.pagoEmpresa { partes.append("💳 Tarjeta de empresa") }
        if !gasto.centroCoste.isEmpty { partes.append(gasto.centroCoste) }
        let justificantes = almacen.billetesDe(reserva: gasto.id).count
        partes.append(justificantes == 0 ? "Sin justificante" : "📎 \(justificantes)")
        return partes.joined(separator: " · ")
    }

    @ViewBuilder
    private func chipsEmpresa(_ gasto: Gasto, fueraDePolitica: Bool) -> some View {
        HStack(spacing: 4) {
            Chip(texto: gasto.estadoAprobacion.corta, color: gasto.estadoAprobacion.color)
            if fueraDePolitica {
                Chip(texto: "Fuera de política", color: .red)
            }
        }
    }

    private func filaGasto(_ gasto: Gasto, fueraDePolitica: Bool = false) -> some View {
        HStack(spacing: 12) {
            Text(CategoriaGasto.icono(para: gasto.categoria))
                .font(.title3)
                .cajaEscalable(40, relativoA: .title3)
                .background(Tema.caja, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(gasto.concepto)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Tema.tinta)
                Text("\(gasto.categoria) · Pagó \(gasto.pagadoPorId == sesion.miId ? sesion.miNombre : almacen.nombre(de: gasto.pagadoPorId, miId: sesion.miId)) · \(gasto.fecha.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption2)
                    .foregroundStyle(Tema.tintaSuave)
                if let reparto = textoRepartoConNombres(gasto) {
                    Text("⚖️ \(reparto)")
                        .font(.caption2.bold())
                        .foregroundStyle(Tema.coral)
                }
                if gasto.esDeReserva {
                    Text(textoReserva(gasto))
                        .font(.caption2)
                        .foregroundStyle(Tema.tintaSuave)
                }
                if almacen.esEmpresa {
                    Text(textoEmpresa(gasto))
                        .font(.caption2)
                        .foregroundStyle(Tema.tintaSuave)
                    chipsEmpresa(gasto, fueraDePolitica: fueraDePolitica)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if gasto.codigoDivisa != "EUR" {
                    Text(gasto.importeOriginal.formatoDivisa(gasto.codigoDivisa))
                        .font(.cifra(.subheadline))
                        .foregroundStyle(Tema.tinta)
                    Text("≈ \(gasto.importe.formatoDivisa())")
                        .font(.caption2.bold().monospacedDigit())
                        .foregroundStyle(Tema.coral)
                } else {
                    Text(gasto.importe.formatoDivisa())
                        .font(.cifra(.subheadline))
                        .foregroundStyle(Tema.tinta)
                }
            }
        }
    }
}

// ============================================================================
// FORMULARIO DE GASTO (crear y editar)
// ============================================================================

struct FormularioGasto: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @EnvironmentObject var divisas: ServicioDivisas
    @Environment(\.dismiss) private var dismiss

    let escapada: Escapada
    private let existente: Gasto?

    @State private var concepto: String
    @State private var importeTexto: String
    @State private var divisa: String
    @State private var tasaTexto: String
    @State private var pagadoPorId: String
    @State private var categoria: String
    @State private var fecha: Date
    @State private var porcentajePagador: Double = 50
    @State private var modoReparto: ModoReparto = .aMedias
    /// Grupo de amigos: entre quiénes se reparte (GastosGrupo.swift).
    @State private var repartoEntre: Set<String> = []
    /// Empresa (GastosEmpresa.swift): pagado con la tarjeta de la empresa y centro de coste.
    @State private var pagoEmpresa = false
    @State private var centroCoste = ""
    // Tasa oficial del día del gasto (BCE) para gastos de días anteriores.
    @State private var tasaSugerida = ""              // la última tasa puesta sola (si la cambias tú, no se pisa)
    @State private var tasaDelDia: TasaDelDia? = nil
    @State private var cambioFechaODivisa = false

    /// `fechaInicial`: para gastos nuevos creados desde un día concreto del itinerario.
    init(escapada: Escapada, existente: Gasto?, fechaInicial: Date? = nil) {
        self.escapada = escapada
        self.existente = existente
        if let g = existente {
            _concepto = State(initialValue: g.concepto)
            _importeTexto = State(initialValue: String(format: "%.2f", g.importeOriginal))
            _divisa = State(initialValue: g.codigoDivisa)
            _tasaTexto = State(initialValue: textoTasa(g.tasaAEuros))
            _pagadoPorId = State(initialValue: g.pagadoPorId)
            _categoria = State(initialValue: g.categoria)
            _fecha = State(initialValue: g.fecha)
            _porcentajePagador = State(initialValue: g.porcentajePagador)
            _modoReparto = State(initialValue: ModoReparto.para(g.porcentajePagador))
            _repartoEntre = State(initialValue: Set(g.repartoEntre))
            _pagoEmpresa = State(initialValue: g.pagoEmpresa)
            _centroCoste = State(initialValue: g.centroCoste)
        } else {
            _concepto = State(initialValue: "")
            _importeTexto = State(initialValue: "")
            _divisa = State(initialValue: escapada.divisaDestino)
            _tasaTexto = State(initialValue: "")
            _pagadoPorId = State(initialValue: "")
            _categoria = State(initialValue: "Comida")
            _fecha = State(initialValue: fechaInicial.map { $0.combinando(horaDe: Date()) } ?? Date())
        }
    }

    private func numero(_ texto: String) -> Double? {
        Double(texto.recortado.replacingOccurrences(of: ",", with: "."))
    }

    private var importe: Double { numero(importeTexto) ?? 0 }

    private var tasa: Double {
        divisa == "EUR" ? 1 : (numero(tasaTexto) ?? 0)
    }

    private var equivalenteEuros: Double { importe * tasa }

    private var puedeGuardar: Bool {
        !concepto.recortado.isEmpty && importe > 0 && tasa > 0
            && (!almacen.esGrupo || almacen.esEmpresa || !repartoEntre.isEmpty)
    }

    private var divisasSugeridas: [String] {
        var lista: [String] = []
        for codigo in ["EUR", escapada.divisaDestino, "USD", "GBP"] where !lista.contains(codigo) {
            lista.append(codigo)
        }
        return lista
    }

    private var pagadores: [Miembro] {
        var lista: [Miembro] = [Miembro(id: sesion.miId, nombre: sesion.miNombre)]
        for m in almacen.miembros where m.id != sesion.miId {
            lista.append(m)
        }
        // Si se edita un gasto pagado por alguien que ya no está en la lista, se conserva.
        if !pagadoPorId.isEmpty && !lista.contains(where: { $0.id == pagadoPorId }) {
            lista.append(Miembro(id: pagadoPorId, nombre: almacen.nombre(de: pagadoPorId, miId: sesion.miId)))
        }
        return lista
    }

    var body: some View {
        NavigationStack {
            Form {
                if existente == nil {
                    SeccionEscanearTicket { t in
                        aplicarTicket(t)
                    }
                }

                Section("Detalle del gasto") {
                    TextField("Concepto (ej: Cena en el centro)", text: $concepto)

                    TextField("Importe en \(divisa) (ej: 42,50)", text: $importeTexto)
                        .keyboardType(.decimalPad)

                    // Precio de una reserva para varias personas: aquí va el total.
                    if let g = existente, g.esDeReserva, g.unidades > 1 {
                        Text("🎫 Es el precio de una reserva para \(g.unidades) personas: aquí va el total de todas. En Reservas se ve lo de 1 persona.")
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                    }

                    NavigationLink {
                        SelectorDivisaView(seleccion: $divisa, sugeridas: divisasSugeridas)
                    } label: {
                        HStack {
                            Text("Divisa")
                            Spacer()
                            Text("\(divisa) · \(DivisaInfo(id: divisa).nombre)")
                                .foregroundStyle(Tema.tintaSuave)
                                .lineLimit(1)
                        }
                    }
                }

                if divisa != "EUR" {
                    Section {
                        HStack {
                            Text("1 \(divisa) =")
                            TextField("0,00", text: $tasaTexto)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                            Text("€")
                        }
                        if importe > 0 && tasa > 0 {
                            HStack {
                                Text("Equivale a")
                                    .foregroundStyle(Tema.tintaSuave)
                                Spacer()
                                Text(equivalenteEuros.formatoDivisa())
                                    .font(.subheadline.bold().monospacedDigit())
                                    .foregroundStyle(Tema.coral)
                            }
                        }
                    } header: {
                        Text("Conversión a euros")
                    } footer: {
                        Text(textoPieTasa)
                    }
                }

                Section {
                    if almacen.esEmpresa {
                        // Empresa: quién lo adelantó o si fue con la tarjeta de la empresa.
                        Toggle("Pagado con la tarjeta de la empresa", isOn: $pagoEmpresa)
                        if !pagoEmpresa {
                            Picker("¿Quién lo adelantó?", selection: $pagadoPorId) {
                                ForEach(pagadores) { p in
                                    Text(p.nombre).tag(p.id)
                                }
                            }
                        }
                        TextField("Centro de coste o proyecto (opcional)", text: $centroCoste)
                    } else if almacen.esGrupo {
                        // Con varios amigos, un desplegable (los botones no caben).
                        Picker("¿Quién pagó?", selection: $pagadoPorId) {
                            ForEach(pagadores) { p in
                                Text(p.nombre).tag(p.id)
                            }
                        }
                    } else {
                        repartoPareja
                    }

                    Picker("Categoría", selection: $categoria) {
                        ForEach(CategoriaGasto.allCases, id: \.rawValue) { c in
                            Text("\(c.icono) \(c.rawValue)").tag(c.rawValue)
                        }
                    }

                    DatePicker("Fecha", selection: $fecha, displayedComponents: .date)
                } header: {
                    Text(almacen.esEmpresa ? "Pago y categoría" : "Reparto y categoría")
                } footer: {
                    if almacen.esEmpresa {
                        Text(pagoEmpresa
                             ? "Pagado por la empresa: no se reembolsa a nadie."
                             : "Lo adelantado se suma a lo que la empresa debe reembolsar. El justificante se añade desde la lista de gastos, deslizando el gasto.")
                    } else if !almacen.esGrupo, let texto = textoPieReparto {
                        Text(texto)
                    }
                }

                if almacen.esGrupo && !almacen.esEmpresa {
                    SelectorRepartoGrupo(seleccion: $repartoEntre, importe: equivalenteEuros)
                }
            }
            .onChange(of: modoReparto) { _, nuevo in
                if let p = nuevo.porcentaje { porcentajePagador = p }
            }
            .onChange(of: pagadoPorId) { anterior, nuevo in
                // "Todo de Ana" sigue siendo de Ana aunque cambie quién pagó.
                guard !anterior.isEmpty, anterior != nuevo else { return }
                if modoReparto == .todoQuienPaga {
                    modoReparto = .todoElOtro
                } else if modoReparto == .todoElOtro {
                    modoReparto = .todoQuienPaga
                }
            }
            .fondoPapel()
            .navigationTitle(existente == nil ? "Nuevo gasto" : "Editar gasto")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if existente == nil {
                    if pagadoPorId.isEmpty { pagadoPorId = sesion.miId }
                    aplicarTasaSugerida()
                }
                // Grupo: por defecto, entre todos (también en los gastos de antes, sin lista).
                if almacen.esGrupo && !almacen.esEmpresa && repartoEntre.isEmpty {
                    let todos = almacen.miembros.map(\.id)
                    if let g = existente {
                        repartoEntre = Set(CuentasGrupo.participantes(g, todos: todos))
                    } else {
                        repartoEntre = Set(todos.isEmpty ? [sesion.miId] : todos)
                    }
                }
            }
            .onChange(of: divisa) { _, _ in
                cambioFechaODivisa = true
                aplicarTasaSugerida()
            }
            .onChange(of: fecha) { _, _ in
                cambioFechaODivisa = true
            }
            .task(id: claveTasaDelDia) {
                await aplicarTasaDelDia()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existente == nil ? "Añadir" : "Guardar") { guardar() }
                        .disabled(!puedeGuardar)
                }
            }
        }
    }

    /// Pareja: quién pagó (botones), a medias / todo de uno / personalizado.
    @ViewBuilder
    private var repartoPareja: some View {
        Picker("¿Quién pagó?", selection: $pagadoPorId) {
            ForEach(pagadores) { p in
                Text(p.nombre).tag(p.id)
            }
        }
        .pickerStyle(.segmented)

        Picker("Reparto", selection: repartoPorPersona) {
            Text("A medias").tag("aMedias")
            Text(sesion.miNombre).tag(sesion.miId)
            Text(otraPersona.nombre).tag(otraPersona.id)
            Text(ModoReparto.personalizado.etiqueta).tag("personalizado")
        }

        if modoReparto == .personalizado {
            VStack(alignment: .leading, spacing: 4) {
                Slider(value: $porcentajePagador, in: 0...100, step: 5)
                Text("Quien paga: \(Int(porcentajePagador.rounded())) % · La otra persona: \(100 - Int(porcentajePagador.rounded())) %")
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
            }
        }
    }

    /// La otra persona del espacio (o quien pagó, si no he sido yo).
    private var otraPersona: Miembro {
        let pagador = pagadoPorId.isEmpty ? sesion.miId : pagadoPorId
        if pagador != sesion.miId {
            return pagadores.first(where: { $0.id == pagador })
                ?? Miembro(id: pagador, nombre: almacen.nombreDePareja(miId: sesion.miId))
        }
        return almacen.miembros.first(where: { $0.id != sesion.miId })
            ?? Miembro(id: "pareja", nombre: almacen.nombreDePareja(miId: sesion.miId))
    }

    /// Reparto por persona: "aMedias", el ID de quien carga con todo el gasto, o "personalizado".
    /// Por dentro se sigue guardando como parte de quien paga (porcentajePagador).
    private var repartoPorPersona: Binding<String> {
        Binding(
            get: {
                let pagador = pagadoPorId.isEmpty ? sesion.miId : pagadoPorId
                let otro = otraPersona.id
                switch modoReparto {
                case .aMedias: return "aMedias"
                case .personalizado: return "personalizado"
                case .todoQuienPaga: return pagador == sesion.miId ? sesion.miId : otro
                case .todoElOtro: return pagador == sesion.miId ? otro : sesion.miId
                }
            },
            set: { valor in
                let pagueYo = (pagadoPorId.isEmpty ? sesion.miId : pagadoPorId) == sesion.miId
                if valor == "aMedias" {
                    modoReparto = .aMedias
                } else if valor == "personalizado" {
                    modoReparto = .personalizado
                } else if valor == sesion.miId {
                    modoReparto = pagueYo ? .todoQuienPaga : .todoElOtro
                } else {
                    modoReparto = pagueYo ? .todoElOtro : .todoQuienPaga
                }
            }
        )
    }

    /// "A ti te tocan X € y a Ana Y €" según quién paga y el reparto elegido.
    private var textoPieReparto: String? {
        let total = equivalenteEuros
        guard total > 0 else { return nil }
        let pagador = pagadoPorId.isEmpty ? sesion.miId : pagadoPorId
        let parteQuienPaga = total * porcentajePagador / 100
        let parteOtro = total - parteQuienPaga
        let pareja = almacen.nombreDePareja(miId: sesion.miId)
        let miParte = pagador == sesion.miId ? parteQuienPaga : parteOtro
        let suParte = total - miParte
        return "Te tocan \(miParte.formatoDivisa()) y a \(pareja) \(suParte.formatoDivisa())."
    }

    private var textoPieTasa: String {
        if let t = tasaDelDia, tasaTexto == tasaSugerida {
            return "Tasa oficial del Banco Central Europeo del \(t.fechaLegible) (la del día del gasto). Si tu tarjeta aplicó otra, escribe la real."
        }
        if let fechaTasas = divisas.ultimaActualizacion {
            return "Tasa orientativa del \(fechaTasas.formatted(date: .abbreviated, time: .omitted)). Si tu tarjeta aplicó otra, escribe la real."
        }
        return "No hay tasa guardada todavía: escríbela tú (cuántos euros vale 1 \(divisa))."
    }

    private func aplicarTasaSugerida() {
        if divisa == "EUR" {
            tasaTexto = "1"
        } else if let t = divisas.tasaAEuros(de: divisa) {
            tasaTexto = textoTasa(t)
        } else {
            tasaTexto = ""
        }
        tasaSugerida = tasaTexto
        tasaDelDia = nil
    }

    /// Cambia cada vez que cambian la divisa o el día del gasto.
    private var claveTasaDelDia: String {
        "\(divisa)|\(Int(fecha.inicioDelDia.timeIntervalSince1970))"
    }

    /// Gasto de un día anterior: pone la tasa oficial del BCE de ese día (si no la has cambiado tú).
    private func aplicarTasaDelDia() async {
        guard divisa != "EUR" else { return }
        // En un gasto ya guardado no se toca la tasa, salvo que cambies la fecha o la divisa.
        if existente != nil && !cambioFechaODivisa { return }
        guard fecha.inicioDelDia < Date().inicioDelDia else {
            tasaDelDia = nil
            return
        }
        let codigo = divisa
        let dia = fecha
        guard let t = await ServicioTasasDelDia.compartido.tasa(de: codigo, dia: dia) else { return }
        // Si mientras tanto cambió algo, o escribiste tu propia tasa, no se pisa.
        guard codigo == divisa, Calendar.current.isDate(dia, inSameDayAs: fecha) else { return }
        guard tasaTexto.recortado.isEmpty || tasaTexto == tasaSugerida else { return }
        tasaTexto = textoTasa(t.tasa)
        tasaSugerida = tasaTexto
        tasaDelDia = t
    }

    /// Rellena el formulario con lo leído del ticket (solo lo que se ha podido leer).
    private func aplicarTicket(_ t: TicketLeido) {
        if let importe = t.importe {
            importeTexto = String(format: "%.2f", importe).replacingOccurrences(of: ".", with: ",")
        }
        if let comercio = t.comercio, concepto.recortado.isEmpty {
            concepto = comercio
        }
        if let f = t.fecha, escapada.diaDelViaje(para: f) != nil {
            fecha = f
        }
        if let c = t.categoria {
            categoria = c
        }
    }

    private func guardar() {
        var g = existente ?? Gasto()
        g.escapadaId = escapada.id
        g.concepto = concepto.recortado
        g.importeOriginal = importe
        g.codigoDivisa = divisa
        g.tasaAEuros = tasa
        g.importe = importe * tasa
        g.pagadoPorId = pagadoPorId.isEmpty ? sesion.miId : pagadoPorId
        g.categoria = categoria
        g.fecha = fecha
        if almacen.esEmpresa {
            // Empresa: no se reparte; cuenta quién lo adelantó (GastosEmpresa.swift).
            g.repartoEntre = []
            g.porcentajePagador = 50
            g.pagoEmpresa = pagoEmpresa
            g.centroCoste = centroCoste.recortado
            // Un viajero que cambia un gasto ya revisado lo deja otra vez pendiente.
            if !almacen.soyGestor { g.aprobacion = AprobacionGasto.pendiente.rawValue }
        } else if almacen.esGrupo {
            // Grupo: a partes iguales entre los marcados (el porcentaje ya no cuenta).
            g.repartoEntre = repartoEntre.sorted()
            g.porcentajePagador = 50
        } else {
            g.porcentajePagador = min(max(porcentajePagador, 0), 100)
        }
        almacen.guardar(g, en: .gastos, antes: existente)
        dismiss()
    }
}

// ============================================================================
// SELECTOR DE DIVISA (con buscador)
// ============================================================================

struct SelectorDivisaView: View {
    @Binding var seleccion: String
    let sugeridas: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var busqueda = ""

    private var filtradas: [DivisaInfo] {
        let t = busqueda.recortado.lowercased()
        if t.isEmpty { return Divisas.todas }
        return Divisas.todas.filter {
            $0.id.lowercased().contains(t) || $0.nombre.lowercased().contains(t)
        }
    }

    var body: some View {
        List {
            if busqueda.recortado.isEmpty {
                Section("Sugeridas") {
                    ForEach(sugeridas, id: \.self) { codigo in
                        fila(codigo)
                    }
                }
            }
            Section("Todas") {
                ForEach(filtradas) { divisa in
                    fila(divisa.id)
                }
            }
        }
        .searchable(text: $busqueda, prompt: "Buscar divisa (ej: CZK, yen)")
        .fondoPapel()
        .navigationTitle("Divisa")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func fila(_ codigo: String) -> some View {
        Button {
            seleccion = codigo
            dismiss()
        } label: {
            HStack {
                Text(codigo)
                    .font(.body.monospaced())
                    .foregroundStyle(.primary)
                Text(DivisaInfo(id: codigo).nombre)
                    .foregroundStyle(Tema.tintaSuave)
                    .lineLimit(1)
                Spacer()
                if seleccion == codigo {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Tema.coral)
                }
            }
        }
    }
}
