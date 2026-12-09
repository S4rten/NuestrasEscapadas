import SwiftUI

// ============================================================================
// GASTOS DE EMPRESA (espacio de tipo «empresa»)
//  · Cada gasto lo adelanta un viajero o se paga con la tarjeta de la empresa
//    (`Gasto.pagoEmpresa`, no se reembolsa). Lleva centro de coste y, si se
//    quiere, su justificante (una foto guardada como los billetes, con el ID
//    del gasto como reserva).
//  · Anticipos, reembolsos y devoluciones (colección `anticipos`, solo gestores):
//    al final, «La empresa te debe 42,10 €» o «Devuelves 15,00 €».
//  · Aprobación: el gestor aprueba o rechaza cada gasto (`Gasto.aprobacion`).
//    Lo rechazado no se reembolsa. Si un viajero cambia un gasto ya revisado,
//    vuelve a quedar pendiente.
//  · Política (campos `dietaDiaria` y `hotelNoche` del espacio): avisa de lo que
//    se pasa, no lo impide.
//  · Exportar a CSV (se abre en Excel o Numbers) para contabilidad.
// ============================================================================

// MARK: - Aprobación

enum AprobacionGasto: String, CaseIterable, Identifiable {
    case pendiente = ""
    case aprobado
    case rechazado

    var id: String { rawValue }

    var etiqueta: String {
        switch self {
        case .pendiente: return "Pendiente de aprobar"
        case .aprobado: return "Aprobado"
        case .rechazado: return "Rechazado"
        }
    }

    var corta: String {
        switch self {
        case .pendiente: return "Pendiente"
        case .aprobado: return "Aprobado"
        case .rechazado: return "Rechazado"
        }
    }

    var color: Color {
        switch self {
        case .pendiente: return Tema.ambar
        case .aprobado: return Tema.salvia
        case .rechazado: return .red
        }
    }

    init(texto: String) {
        self = AprobacionGasto(rawValue: texto) ?? .pendiente
    }
}

extension Gasto {
    var estadoAprobacion: AprobacionGasto { AprobacionGasto(texto: aprobacion) }

    /// Lo adelantó un viajero y no está rechazado: la empresa se lo debe.
    var seReembolsa: Bool { !pagoEmpresa && estadoAprobacion != .rechazado }
}

// MARK: - Anticipos, reembolsos y devoluciones

enum TipoAnticipo: String, CaseIterable, Identifiable {
    case anticipo           // la empresa da dinero antes del viaje
    case reembolso          // la empresa paga lo que el viajero adelantó
    case devolucion         // el viajero devuelve lo que sobró

    var id: String { rawValue }

    var etiqueta: String {
        switch self {
        case .anticipo: return "Anticipo"
        case .reembolso: return "Reembolso"
        case .devolucion: return "Devolución a la empresa"
        }
    }

    var icono: String {
        switch self {
        case .anticipo: return "banknote"
        case .reembolso: return "arrow.down.circle"
        case .devolucion: return "arrow.up.circle"
        }
    }
}

struct Anticipo: Identifiable, Codable {
    var id: String = nuevoId()
    var escapadaId: String = ""
    var personaId: String = ""
    var tipo: String = TipoAnticipo.anticipo.rawValue
    var importe: Double = 0                 // en euros
    var fecha: Date = Date()
    var nota: String = ""
    var creadoPorId: String = ""

    enum CodingKeys: String, CodingKey {
        case id, escapadaId, personaId, tipo, importe, fecha, nota, creadoPorId
    }

    var tipoAnticipo: TipoAnticipo { TipoAnticipo(rawValue: tipo) ?? .anticipo }
}

extension Anticipo {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.valor(.id, nuevoId())
        escapadaId = c.valor(.escapadaId, "")
        personaId = c.valor(.personaId, "")
        tipo = c.valor(.tipo, TipoAnticipo.anticipo.rawValue)
        importe = c.valor(.importe, 0.0)
        fecha = c.valor(.fecha, Date())
        nota = c.valor(.nota, "")
        creadoPorId = c.valor(.creadoPorId, "")
    }
}

// MARK: - Cuentas (sin vistas, para las pruebas)

/// Cómo queda un viajero con la empresa en un viaje.
struct LiquidacionViajero: Identifiable, Equatable {
    let persona: String
    var adelantado: Double = 0      // gastos que pagó él y se reembolsan
    var anticipos: Double = 0
    var reembolsos: Double = 0
    var devoluciones: Double = 0

    var id: String { persona }

    /// > 0: la empresa le debe; < 0: tiene que devolver.
    var saldo: Double { adelantado - anticipos - reembolsos + devoluciones }
}

enum CuentasEmpresa {
    /// Lo de cada persona: los viajeros y cualquiera que haya pagado algo o recibido un anticipo.
    nonisolated static func liquidar(gastos: [Gasto], anticipos: [Anticipo], viajeros: [String]) -> [LiquidacionViajero] {
        var orden: [String] = viajeros
        func apuntar(_ p: String) { if !p.isEmpty && !orden.contains(p) { orden.append(p) } }
        for g in gastos where g.seReembolsa { apuntar(g.pagadoPorId) }
        for a in anticipos { apuntar(a.personaId) }

        var porPersona: [String: LiquidacionViajero] = [:]
        for p in orden { porPersona[p] = LiquidacionViajero(persona: p) }
        for g in gastos where g.seReembolsa && !g.pagadoPorId.isEmpty {
            porPersona[g.pagadoPorId]?.adelantado += g.importe
        }
        for a in anticipos where !a.personaId.isEmpty {
            switch a.tipoAnticipo {
            case .anticipo: porPersona[a.personaId]?.anticipos += a.importe
            case .reembolso: porPersona[a.personaId]?.reembolsos += a.importe
            case .devolucion: porPersona[a.personaId]?.devoluciones += a.importe
            }
        }
        // Céntimos: sin restos de coma flotante.
        return orden.compactMap { porPersona[$0] }.map { l in
            var r = l
            r.adelantado = (l.adelantado * 100).rounded() / 100
            return r
        }
    }

    /// «La empresa te debe 42,10 €», «Devuelves 15,00 €» o «En paz».
    nonisolated static func textoSaldo(_ saldo: Double, nombre: String, soyYo: Bool) -> String {
        if abs(saldo) < 0.005 { return "En paz con la empresa" }
        if saldo > 0 {
            return soyYo ? "La empresa te debe \(saldo.formatoDivisa())" : "La empresa le debe \(saldo.formatoDivisa()) a \(nombre)"
        }
        return soyYo ? "Devuelves \((-saldo).formatoDivisa()) a la empresa" : "\(nombre) devuelve \((-saldo).formatoDivisa())"
    }

    /// IDs de los gastos que se pasan de la política (0 = sin límite).
    /// Dieta: lo de comida que paga cada persona cada día (si se pasa, todos los de ese día).
    /// Hotel: el precio por noche y persona de cada gasto de alojamiento.
    nonisolated static func fueraDePolitica(_ gastos: [Gasto], dietaDiaria: Double, hotelNoche: Double,
                                            noches: (Gasto) -> Int,
                                            calendario: Calendar = .current) -> Set<String> {
        var fuera: Set<String> = []
        if dietaDiaria > 0 {
            var porDia: [String: [Gasto]] = [:]
            for g in gastos where g.categoria == CategoriaGasto.comida.rawValue && g.estadoAprobacion != .rechazado {
                let clave = "\(g.pagoEmpresa ? "empresa" : g.pagadoPorId)|\(calendario.startOfDay(for: g.fecha).timeIntervalSince1970)"
                porDia[clave, default: []].append(g)
            }
            for (_, lista) in porDia {
                let total = lista.reduce(0) { $0 + $1.importe / Double(max(1, $1.unidades)) }
                if total > dietaDiaria + 0.005 { fuera.formUnion(lista.map(\.id)) }
            }
        }
        if hotelNoche > 0 {
            for g in gastos where g.categoria == CategoriaGasto.alojamiento.rawValue && g.estadoAprobacion != .rechazado {
                let porNoche = g.importe / Double(max(1, g.unidades)) / Double(max(1, noches(g)))
                if porNoche > hotelNoche + 0.005 { fuera.insert(g.id) }
            }
        }
        return fuera
    }

    /// Una celda del CSV: entre comillas si lleva punto y coma, comillas o saltos de línea.
    nonisolated static func celda(_ texto: String) -> String {
        if texto.contains(";") || texto.contains("\"") || texto.contains("\n") {
            return "\"" + texto.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return texto
    }

    /// 1234.5 -> «1234,50» (para Excel en español).
    nonisolated static func numero(_ valor: Double) -> String {
        String(format: "%.2f", valor).replacingOccurrences(of: ".", with: ",")
    }

    /// CSV con punto y coma (Excel en español) de los gastos de un viaje.
    nonisolated static func csv(viaje: String, gastos: [Gasto], nombre: (String) -> String,
                                fueraDePolitica: Set<String>, justificantes: (String) -> Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "yyyy-MM-dd"
        var lineas = ["Viaje;Fecha;Concepto;Categoría;Centro de coste;Pagado por;Tarjeta de empresa;Importe (EUR);Importe original;Divisa;Aprobación;Fuera de política;Justificantes"]
        for g in gastos.sorted(by: { $0.fecha < $1.fecha }) {
            let partes: [String] = [
                celda(viaje),
                f.string(from: g.fecha),
                celda(g.concepto),
                celda(g.categoria),
                celda(g.centroCoste),
                celda(g.pagoEmpresa ? "Empresa" : nombre(g.pagadoPorId)),
                g.pagoEmpresa ? "Sí" : "No",
                numero(g.importe),
                numero(g.importeOriginal),
                g.codigoDivisa,
                g.estadoAprobacion.corta,
                fueraDePolitica.contains(g.id) ? "Sí" : "No",
                String(justificantes(g.id))
            ]
            lineas.append(partes.joined(separator: ";"))
        }
        return lineas.joined(separator: "\r\n") + "\r\n"
    }
}

// MARK: - Almacén

extension Almacen {
    func anticiposDe(_ escapadaId: String) -> [Anticipo] {
        anticipos.filter { $0.escapadaId == escapadaId }.sorted { $0.fecha < $1.fecha }
    }

    func guardarAnticipo(_ a: Anticipo) {
        guard esEmpresa, soyGestor else { return }
        guardar(a, en: .anticipos, anotar: false)
    }

    /// Solo un gestor aprueba o rechaza (también en las reglas).
    func cambiarAprobacion(_ g: Gasto, a estado: AprobacionGasto) {
        guard esEmpresa, soyGestor else { return }
        actualizar(g.id, en: .gastos, campos: ["aprobacion": estado.rawValue])
    }

    /// Noches de un gasto de alojamiento: las de su reserva o, si no tiene, las del viaje.
    func noches(de g: Gasto, en e: Escapada) -> Int {
        if let guardado = alojamientos.first(where: { $0.id == g.reservaId }) {
            let a = e.enReloj(guardado)         // los días de allí (viaje con zona)
            let d = Calendar.current.dateComponents([.day], from: a.entrada.inicioDelDia, to: a.salida.inicioDelDia).day ?? 1
            return max(1, d)
        }
        return max(1, e.totalDias - 1)
    }

    func gastosFueraDePolitica(_ e: Escapada, gastos: [Gasto]) -> Set<String> {
        guard esEmpresa else { return [] }
        return CuentasEmpresa.fueraDePolitica(gastos, dietaDiaria: dietaDiaria, hotelNoche: hotelNoche,
                                              noches: { noches(de: $0, en: e) })
    }

    /// Escribe el CSV del viaje en un archivo temporal (para compartirlo).
    func archivoCSV(_ e: Escapada) -> URL? {
        let gastos = gastosDe(e.id)
        let fuera = gastosFueraDePolitica(e, gastos: gastos)
        let texto = CuentasEmpresa.csv(
            viaje: e.titulo,
            gastos: gastos,
            nombre: { nombre(de: $0, miId: miIdActual) },
            fueraDePolitica: fuera,
            justificantes: { billetesDe(reserva: $0).count }
        )
        let limpio = e.titulo.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Gastos-\(limpio.isEmpty ? "viaje" : limpio).csv")
        // Con BOM: así Excel lee bien las tildes.
        var datos = Data([0xEF, 0xBB, 0xBF])
        datos.append(Data(texto.utf8))
        do {
            try datos.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}

// MARK: - Resumen de la pestaña Gastos

/// Total, pagado con la empresa, pendientes de aprobar, fuera de política y lo de cada viajero.
struct ResumenGastosEmpresa: View {
    @Environment(Almacen.self) var almacen
    let escapada: Escapada
    let gastos: [Gasto]
    @Binding var hoja: HojaDetalle?

    @State private var archivo: URL? = nil

    var body: some View {
        let total = gastos.reduce(0) { $0 + $1.importe }
        let conTarjeta = gastos.filter(\.pagoEmpresa).reduce(0) { $0 + $1.importe }
        let pendientes = gastos.filter { $0.estadoAprobacion == .pendiente }.count
        let fuera = almacen.gastosFueraDePolitica(escapada, gastos: gastos).count
        let filas = CuentasEmpresa.liquidar(gastos: gastos, anticipos: almacen.anticiposDe(escapada.id),
                                            viajeros: almacen.viajerosDe(escapada))

        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Antetitulo(texto: "Total del viaje")
                Text(total.formatoDivisa())
                    .font(.cifra(.largeTitle))
                    .foregroundStyle(Tema.tinta)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if conTarjeta > 0 {
                    Text("💳 \(conTarjeta.formatoDivisa()) con la tarjeta de la empresa")
                        .font(.caption2)
                        .foregroundStyle(Tema.tintaSuave)
                }
            }
            HStack(spacing: 6) {
                if pendientes > 0 {
                    Chip(texto: "\(pendientes) por aprobar", color: Tema.ambar)
                }
                if fuera > 0 {
                    Chip(texto: "\(fuera) fuera de política", color: .red)
                }
            }
        }
        .padding(.vertical, 6)

        ForEach(filas) { l in
            filaViajero(l)
        }

        if almacen.soyGestor {
            Button {
                hoja = .anticipo(nil)
            } label: {
                Label("Apuntar anticipo, reembolso o devolución", systemImage: "banknote")
            }
        }

        if let archivo {
            ShareLink(item: archivo) {
                Label("Compartir el CSV de gastos", systemImage: "square.and.arrow.up")
            }
        } else if !gastos.isEmpty {
            Button {
                archivo = almacen.archivoCSV(escapada)
            } label: {
                Label("Exportar gastos a CSV (Excel)", systemImage: "tablecells")
            }
        }
    }

    private func filaViajero(_ l: LiquidacionViajero) -> some View {
        let yo = l.persona == almacen.miIdActual
        let nombre = almacen.nombre(de: l.persona, miId: almacen.miIdActual)
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(nombre)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(l.saldo.formatoDivisa())
                    .font(.cifra(.subheadline))
                    .foregroundStyle(abs(l.saldo) < 0.005 ? Tema.salvia : (l.saldo > 0 ? Tema.coral : Tema.ambar))
            }
            Text("Adelantado \(l.adelantado.formatoDivisa()) · Anticipos \(l.anticipos.formatoDivisa())\(l.reembolsos > 0 ? " · Reembolsado \(l.reembolsos.formatoDivisa())" : "")\(l.devoluciones > 0 ? " · Devuelto \(l.devoluciones.formatoDivisa())" : "")")
                .font(.caption2)
                .foregroundStyle(Tema.tintaSuave)
            Text(CuentasEmpresa.textoSaldo(l.saldo, nombre: nombre, soyYo: yo))
                .font(.caption.bold())
                .foregroundStyle(Tema.tinta)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Anticipos, reembolsos y devoluciones del viaje (los ven todos; los apuntan los gestores).
struct SeccionAnticipos: View {
    @Environment(Almacen.self) var almacen
    let escapada: Escapada
    @Binding var hoja: HojaDetalle?

    var body: some View {
        let lista = almacen.anticiposDe(escapada.id)
        if !lista.isEmpty {
            Section {
                ForEach(lista) { a in
                    HStack(spacing: 10) {
                        Image(systemName: a.tipoAnticipo.icono)
                            .foregroundStyle(Tema.marino)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(a.tipoAnticipo.etiqueta) · \(almacen.nombre(de: a.personaId, miId: almacen.miIdActual))")
                                .font(.subheadline)
                            Text(a.nota.isEmpty
                                 ? a.fecha.formatted(date: .abbreviated, time: .omitted)
                                 : "\(a.fecha.formatted(date: .abbreviated, time: .omitted)) · \(a.nota)")
                                .font(.caption2)
                                .foregroundStyle(Tema.tintaSuave)
                        }
                        Spacer()
                        Text(a.importe.formatoDivisa())
                            .font(.cifra(.subheadline))
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { if almacen.soyGestor { hoja = .anticipo(a) } }
                    .swipeActions(edge: .trailing) {
                        if almacen.soyGestor {
                            Button(role: .destructive) {
                                almacen.borrarConDeshacer(id: a.id, de: .anticipos, texto: "Movimiento borrado")
                            } label: {
                                Label("Borrar", systemImage: "trash")
                            }
                        }
                    }
                }
            } header: {
                CabeceraSeccion(titulo: "Anticipos y reembolsos")
            } footer: {
                Text("Los apuntan los gestores de viajes. Lo pagado con la tarjeta de la empresa y lo rechazado no se reembolsa.")
            }
        }
    }
}

/// Apuntar o cambiar un anticipo, un reembolso o una devolución (solo gestores).
struct FormularioAnticipo: View {
    @Environment(Almacen.self) var almacen
    @Environment(\.dismiss) private var dismiss
    let escapada: Escapada
    let existente: Anticipo?

    @State private var tipo: TipoAnticipo = .anticipo
    @State private var persona = ""
    @State private var importeTexto = ""
    @State private var fecha = Date()
    @State private var nota = ""

    private var importe: Double {
        Double(importeTexto.recortado.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Tipo", selection: $tipo) {
                        ForEach(TipoAnticipo.allCases) { t in
                            Text(t.etiqueta).tag(t)
                        }
                    }
                    Picker("Viajero", selection: $persona) {
                        ForEach(almacen.miembros) { m in
                            Text(m.nombre).tag(m.id)
                        }
                    }
                    TextField("Importe en euros (ej: 300)", text: $importeTexto)
                        .keyboardType(.decimalPad)
                    DatePicker("Fecha", selection: $fecha, displayedComponents: .date)
                    TextField("Nota (opcional)", text: $nota)
                } footer: {
                    Text("Anticipo: dinero que la empresa da antes. Reembolso: lo que la empresa paga al final. Devolución: lo que el viajero devuelve.")
                }
            }
            .fondoPapel()
            .navigationTitle(existente == nil ? "Nuevo movimiento" : "Editar movimiento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { guardar() }
                        .disabled(importe <= 0 || persona.isEmpty || !almacen.soyGestor)
                }
            }
            .onAppear {
                if let a = existente {
                    tipo = a.tipoAnticipo
                    persona = a.personaId
                    importeTexto = CuentasEmpresa.numero(a.importe)
                    fecha = a.fecha
                    nota = a.nota
                } else if persona.isEmpty {
                    persona = almacen.viajerosDe(escapada).first ?? almacen.miIdActual
                }
            }
        }
    }

    private func guardar() {
        var a = existente ?? Anticipo()
        a.escapadaId = escapada.id
        a.personaId = persona
        a.tipo = tipo.rawValue
        a.importe = (importe * 100).rounded() / 100
        a.fecha = fecha
        a.nota = nota.recortado
        if a.creadoPorId.isEmpty { a.creadoPorId = almacen.miIdActual }
        almacen.guardarAnticipo(a)
        dismiss()
    }
}

// MARK: - Política de gastos (Ajustes)

struct SeccionPoliticaGastos: View {
    @Environment(Almacen.self) var almacen
    @State private var dieta = ""
    @State private var hotel = ""

    private func numero(_ t: String) -> Double {
        Double(t.recortado.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private var cambiado: Bool {
        abs(numero(dieta) - almacen.dietaDiaria) > 0.001 || abs(numero(hotel) - almacen.hotelNoche) > 0.001
    }

    var body: some View {
        Section {
            HStack {
                Text("Dieta por día")
                Spacer()
                TextField("Sin límite", text: $dieta)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 110)
                Text("€")
            }
            HStack {
                Text("Hotel por noche")
                Spacer()
                TextField("Sin límite", text: $hotel)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 110)
                Text("€")
            }
            if cambiado && almacen.soyGestor {
                Button("Guardar la política") {
                    almacen.guardarPolitica(dietaDiaria: numero(dieta), hotelNoche: numero(hotel))
                }
            }
        } header: {
            Text("Política de gastos")
        } footer: {
            Text(almacen.soyGestor
                 ? "Por persona. Lo que se pase sale marcado «Fuera de política» en Gastos y en el CSV (no se impide). Vacío = sin límite."
                 : "La ponen los gestores de viajes. Lo que se pase sale marcado «Fuera de política».")
        }
        .disabled(!almacen.soyGestor)
        .onAppear {
            dieta = almacen.dietaDiaria > 0 ? CuentasEmpresa.numero(almacen.dietaDiaria) : ""
            hotel = almacen.hotelNoche > 0 ? CuentasEmpresa.numero(almacen.hotelNoche) : ""
        }
    }
}
