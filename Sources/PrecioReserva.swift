import SwiftUI

// ============================================================================
// PRECIO DE LAS RESERVAS (vuelos, trenes, alojamientos y entradas)
// Se escribe el precio de 1 persona y cuántas personas son: en Gastos va el
// total (precio × personas) y en Reservas se ve siempre lo de 1 persona.
// El precio se guarda como un gasto normal enlazado a la reserva (mismo ID de
// siempre: "reserva-<id de la reserva>"). Así sale en Gastos, cuenta para el
// presupuesto y para las cuentas entre vosotros sin duplicar nada.
// Se puede cambiar desde la reserva o desde Gastos: es el mismo gasto.
// ============================================================================

struct DatosPrecio: Equatable {
    var importeTexto: String = ""           // precio de 1 persona
    var divisa: String = "EUR"
    var tasaTexto: String = "1"
    var pagadoPorId: String = ""
    var porcentajePagador: Double = 50
    var modo: ModoReparto = .aMedias
    var cargado = false                     // ya se leyó el gasto enlazado
    var personas: Int = 1                   // cuántas personas: en Gastos va el total de todas
    var textoCargado: String = ""           // el precio tal cual se leyó (para no redondear si no se toca)

    var importe: Double { DatosPrecio.numero(importeTexto) ?? 0 }
    var tasa: Double { divisa == "EUR" ? 1 : (DatosPrecio.numero(tasaTexto) ?? 0) }
    var importeEuros: Double { importe * tasa }
    var tienePrecio: Bool { importe > 0 }
    var numeroPersonas: Int { max(1, personas) }
    /// Lo de todas las personas, en la moneda pagada y en euros (es lo que va a Gastos).
    var totalOriginal: Double { importe * Double(numeroPersonas) }
    var totalEuros: Double { importeEuros * Double(numeroPersonas) }

    /// Sin precio vale; con precio en otra moneda hace falta la tasa.
    var valido: Bool {
        let texto = importeTexto.recortado
        if texto.isEmpty { return true }
        return DatosPrecio.numero(texto) != nil && importe >= 0 && tasa > 0
    }

    static func numero(_ texto: String) -> Double? {
        Double(texto.recortado.replacingOccurrences(of: ",", with: "."))
    }

    static func texto(_ valor: Double) -> String {
        String(format: "%.2f", valor).replacingOccurrences(of: ".", with: ",")
    }
}

/// Precio que trae una opción al pasarla a Reservas (se usa al abrir el formulario).
@MainActor
enum PreciosPendientes {
    static var porReserva: [String: Double] = [:]
}

enum GastoDeReserva {
    static func idGasto(para reservaId: String) -> String {
        "reserva-\(reservaId)"
    }

    /// El gasto con el precio de una reserva (si lo tiene).
    @MainActor
    static func gasto(de reservaId: String, almacen: Almacen) -> Gasto? {
        guard !reservaId.isEmpty else { return nil }
        let id = idGasto(para: reservaId)
        return almacen.gastos.first { $0.id == id } ?? almacen.gastos.first { $0.reservaId == reservaId }
    }

    /// Datos para el formulario de la reserva: los del gasto enlazado o vacíos (pagado por mí).
    @MainActor
    static func datos(de reservaId: String, almacen: Almacen, miId: String) -> DatosPrecio {
        var d = DatosPrecio()
        d.cargado = true
        if let g = gasto(de: reservaId, almacen: almacen) {
            // En el gasto está el total: aquí se enseña lo de 1 persona.
            let personas = max(1, g.unidades)
            d.personas = personas
            d.importeTexto = DatosPrecio.texto(g.importeOriginal / Double(personas))
            d.textoCargado = d.importeTexto
            d.divisa = g.codigoDivisa
            d.tasaTexto = textoTasa(g.tasaAEuros)
            d.pagadoPorId = g.pagadoPorId
            d.porcentajePagador = g.porcentajePagador
            d.modo = ModoReparto.para(g.porcentajePagador)
        } else {
            d.pagadoPorId = miId
            // Viene de Opciones con precio: se propone ese precio (en euros).
            if let sugerido = PreciosPendientes.porReserva.removeValue(forKey: reservaId), sugerido > 0 {
                d.importeTexto = DatosPrecio.texto(sugerido)
            }
        }
        return d
    }

    /// Crea o actualiza el gasto de la reserva; si se quitó el precio, lo borra.
    @MainActor
    static func guardar(_ datos: DatosPrecio, reservaId: String, escapadaId: String, concepto: String,
                        categoria: CategoriaGasto, fecha: Date, almacen: Almacen, miId: String) {
        let existente = gasto(de: reservaId, almacen: almacen)
        guard datos.tienePrecio, datos.tasa > 0 else {
            if let g = existente { almacen.borrar(id: g.id, de: .gastos) }
            return
        }
        var g = existente ?? Gasto()
        if existente == nil { g.id = idGasto(para: reservaId) }
        g.escapadaId = escapadaId
        g.reservaId = reservaId
        g.concepto = concepto
        // Precio de 1 persona × personas. Si no se tocó ni el precio ni las personas, se deja el
        // total exacto que había (por ejemplo, uno cambiado en Gastos que no se reparte justo).
        let sinTocar = existente != nil
            && datos.importeTexto == datos.textoCargado
            && datos.numeroPersonas == max(1, g.unidades)
            && datos.divisa == g.codigoDivisa
        let total = sinTocar ? g.importeOriginal : datos.totalOriginal
        g.importeOriginal = total
        g.unidades = datos.numeroPersonas
        g.codigoDivisa = datos.divisa
        g.tasaAEuros = datos.tasa
        g.importe = total * datos.tasa
        g.pagadoPorId = datos.pagadoPorId.isEmpty ? miId : datos.pagadoPorId
        g.porcentajePagador = min(max(datos.porcentajePagador, 0), 100)
        g.categoria = categoria.rawValue
        g.fecha = fecha
        // Empresa: si un viajero cambia el dinero de un gasto ya revisado, vuelve a quedar
        // pendiente de aprobar (GastosEmpresa.swift; las reglas lo exigen).
        if almacen.esEmpresa && !almacen.soyGestor, let antes = existente,
           abs(antes.importe - g.importe) > 0.005 || antes.pagadoPorId != g.pagadoPorId || antes.unidades != g.unidades {
            g.aprobacion = AprobacionGasto.pendiente.rawValue
        }
        almacen.guardar(g, en: .gastos, antes: existente)
    }
}

// ============================================================================
// SECCIÓN "PRECIO" DE LOS FORMULARIOS DE RESERVA
// ============================================================================

struct SeccionPrecioReserva: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @EnvironmentObject var divisas: ServicioDivisas

    @Binding var datos: DatosPrecio
    let escapada: Escapada

    private var divisasSugeridas: [String] {
        var lista: [String] = []
        for codigo in ["EUR", escapada.divisaDestino, "USD", "GBP", datos.divisa] where !lista.contains(codigo) {
            lista.append(codigo)
        }
        return lista
    }

    private var pagadores: [Miembro] {
        var lista: [Miembro] = [Miembro(id: sesion.miId, nombre: sesion.miNombre)]
        for m in almacen.miembros where m.id != sesion.miId {
            lista.append(m)
        }
        if !datos.pagadoPorId.isEmpty && !lista.contains(where: { $0.id == datos.pagadoPorId }) {
            lista.append(Miembro(id: datos.pagadoPorId, nombre: almacen.nombre(de: datos.pagadoPorId, miId: sesion.miId)))
        }
        return lista
    }

    /// La otra persona (o quien pagó, si no he sido yo).
    private var otraPersona: Miembro {
        let pagador = datos.pagadoPorId.isEmpty ? sesion.miId : datos.pagadoPorId
        if pagador != sesion.miId {
            return pagadores.first(where: { $0.id == pagador })
                ?? Miembro(id: pagador, nombre: almacen.nombreDePareja(miId: sesion.miId))
        }
        return almacen.miembros.first(where: { $0.id != sesion.miId })
            ?? Miembro(id: "pareja", nombre: almacen.nombreDePareja(miId: sesion.miId))
    }

    var body: some View {
        Section {
            HStack {
                TextField("Precio por persona (opcional)", text: $datos.importeTexto)
                    .keyboardType(.decimalPad)
                Picker("Moneda", selection: divisaElegida) {
                    ForEach(divisasSugeridas, id: \.self) { codigo in
                        Text(codigo).tag(codigo)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }

            // Cuántas personas: en Reservas se ve lo de 1 persona; en Gastos, el total.
            Stepper(textoPersonas, value: $datos.personas, in: 1...30)

            if datos.divisa != "EUR" {
                HStack {
                    Text("1 \(datos.divisa) =")
                    TextField("0,00", text: $datos.tasaTexto)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                    Text("€")
                }
                if datos.importe > 0 && datos.tasa > 0 {
                    HStack {
                        Text(datos.numeroPersonas > 1 ? "1 persona equivale a" : "Equivale a")
                            .foregroundStyle(Tema.tintaSuave)
                        Spacer()
                        Text(datos.importeEuros.formatoDivisa())
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(Tema.coral)
                    }
                }
            }

            // Lo que se apunta en Gastos (precio × personas).
            if datos.tienePrecio && datos.numeroPersonas > 1 && datos.tasa > 0 {
                HStack {
                    Text("Total en Gastos")
                        .foregroundStyle(Tema.tintaSuave)
                    Spacer()
                    Text(textoTotal)
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(Tema.coral)
                        .multilineTextAlignment(.trailing)
                }
            }

            if datos.tienePrecio {
                if almacen.esGrupo {
                    // Grupo: quién pagó en un desplegable; el reparto se elige en Gastos.
                    Picker("¿Quién pagó?", selection: pagadorElegido) {
                        ForEach(pagadores) { p in
                            Text(p.nombre).tag(p.id)
                        }
                    }
                } else {
                    repartoPareja
                }
            }
        } header: {
            Text("Precio")
        } footer: {
            Text(textoPie)
        }
    }

    private var textoPie: String {
        guard datos.tienePrecio else {
            return "Opcional. Pon el precio de 1 persona y cuántas sois: en Gastos y en el presupuesto se apunta el total, con quién lo pagó."
        }
        if almacen.esGrupo {
            return "Se apunta como gasto del viaje y se reparte entre todos. Para elegir entre quiénes, tócalo en Gastos. En Reservas se ve el precio de 1 persona y en Gastos, el de todas."
        }
        return "Se apunta como gasto del viaje: sale en Gastos, cuenta para el presupuesto y para las cuentas entre vosotros. En Reservas se ve el precio de 1 persona y en Gastos, el de todas. Si lo borras aquí, se quita también de Gastos."
    }

    /// Pareja: quién pagó (botones) y el reparto, como siempre.
    @ViewBuilder
    private var repartoPareja: some View {
        Picker("¿Quién pagó?", selection: pagadorElegido) {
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

        if datos.modo == .personalizado {
            VStack(alignment: .leading, spacing: 4) {
                Slider(value: $datos.porcentajePagador, in: 0...100, step: 5)
                Text("Quien paga: \(Int(datos.porcentajePagador.rounded())) % · La otra persona: \(100 - Int(datos.porcentajePagador.rounded())) %")
                    .font(.caption)
                    .foregroundStyle(Tema.tintaSuave)
            }
        }
    }

    /// "1 persona", "2 personas"…
    private var textoPersonas: String {
        datos.numeroPersonas == 1 ? "1 persona" : "\(datos.numeroPersonas) personas"
    }

    /// "2 × 120,00 € = 240,00 €" (o el total en la otra moneda y en euros).
    private var textoTotal: String {
        if datos.divisa == "EUR" {
            return "\(datos.numeroPersonas) × \(datos.importe.formatoDivisa()) = \(datos.totalEuros.formatoDivisa())"
        }
        return "\(datos.totalOriginal.formatoDivisa(datos.divisa)) ≈ \(datos.totalEuros.formatoDivisa())"
    }

    // MARK: Enlaces con lógica

    /// Al cambiar de moneda se propone la tasa de hoy (se puede corregir).
    private var divisaElegida: Binding<String> {
        Binding(
            get: { datos.divisa },
            set: { nueva in
                datos.divisa = nueva
                if nueva == "EUR" {
                    datos.tasaTexto = "1"
                } else if let t = divisas.tasaAEuros(de: nueva) {
                    datos.tasaTexto = textoTasa(t)
                } else {
                    datos.tasaTexto = ""
                }
            }
        )
    }

    /// Si cambia quién pagó, "Todo de Ana" sigue siendo de Ana.
    private var pagadorElegido: Binding<String> {
        Binding(
            get: { datos.pagadoPorId.isEmpty ? sesion.miId : datos.pagadoPorId },
            set: { nuevo in
                let anterior = datos.pagadoPorId.isEmpty ? sesion.miId : datos.pagadoPorId
                datos.pagadoPorId = nuevo
                guard anterior != nuevo else { return }
                if datos.modo == .todoQuienPaga {
                    datos.modo = .todoElOtro
                } else if datos.modo == .todoElOtro {
                    datos.modo = .todoQuienPaga
                }
                if let p = datos.modo.porcentaje { datos.porcentajePagador = p }
            }
        )
    }

    /// Reparto por persona: "aMedias", el ID de quien carga con todo, o "personalizado".
    private var repartoPorPersona: Binding<String> {
        Binding(
            get: {
                let pagador = datos.pagadoPorId.isEmpty ? sesion.miId : datos.pagadoPorId
                let otro = otraPersona.id
                switch datos.modo {
                case .aMedias: return "aMedias"
                case .personalizado: return "personalizado"
                case .todoQuienPaga: return pagador == sesion.miId ? sesion.miId : otro
                case .todoElOtro: return pagador == sesion.miId ? otro : sesion.miId
                }
            },
            set: { valor in
                let pagueYo = (datos.pagadoPorId.isEmpty ? sesion.miId : datos.pagadoPorId) == sesion.miId
                if valor == "aMedias" {
                    datos.modo = .aMedias
                } else if valor == "personalizado" {
                    datos.modo = .personalizado
                } else if valor == sesion.miId {
                    datos.modo = pagueYo ? .todoQuienPaga : .todoElOtro
                } else {
                    datos.modo = pagueYo ? .todoElOtro : .todoQuienPaga
                }
                if let p = datos.modo.porcentaje { datos.porcentajePagador = p }
            }
        )
    }
}

/// Línea de las tarjetas de Reservas: "💶 240,00 € · pagó Eric · a medias".
/// Siempre con el precio de 1 persona ("💶 120,00 € por persona · 2 personas").
struct FilaPrecioReserva: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    let reservaId: String

    var body: some View {
        if let g = GastoDeReserva.gasto(de: reservaId, almacen: almacen) {
            if g.unidades > 1 {
                VStack(alignment: .leading, spacing: 2) {
                    Text("💶 \(textoImporte(g)) por persona · \(g.unidades) personas")
                        .font(.caption.bold().monospacedDigit())
                    Text("Pagó \(nombre(g.pagadoPorId))\(textoReparto(g))")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 6) {
                    Text("💶 \(textoImporte(g))")
                        .font(.caption.bold().monospacedDigit())
                    Text("· pagó \(nombre(g.pagadoPorId))\(textoReparto(g))")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    /// Lo de 1 persona (en el gasto está el total de todas).
    private func textoImporte(_ g: Gasto) -> String {
        let personas = Double(max(1, g.unidades))
        return g.codigoDivisa == "EUR"
            ? (g.importe / personas).formatoDivisa()
            : "\((g.importeOriginal / personas).formatoDivisa(g.codigoDivisa)) (≈ \((g.importe / personas).formatoDivisa()))"
    }

    private func nombre(_ id: String) -> String {
        id == sesion.miId ? sesion.miNombre : almacen.nombre(de: id, miId: sesion.miId)
    }

    private func textoReparto(_ g: Gasto) -> String {
        if almacen.esGrupo {
            let todos = almacen.miembros.map(\.id)
            let entre = CuentasGrupo.participantes(g, todos: todos)
            return Set(entre) == Set(todos) ? " · entre todos" : " · entre \(entre.count)"
        }
        switch ModoReparto.para(g.porcentajePagador) {
        case .aMedias:
            return " · a medias"
        case .todoQuienPaga:
            return " · todo suyo"
        case .todoElOtro:
            let otro = g.pagadoPorId == sesion.miId ? almacen.nombreDePareja(miId: sesion.miId) : sesion.miNombre
            return " · todo de \(otro)"
        case .personalizado:
            let p = Int(g.porcentajePagador.rounded())
            return " · \(p) / \(100 - p)"
        }
    }
}
