import SwiftUI

// ============================================================================
// ENTRADAS Y TOURS (pestaña Reservas): museos, parques, espectáculos, free
// tours, tours de pago, excursiones…
//  · El precio va a Gastos como el de los vuelos (precio de 1 persona × personas).
//  · Con día, sale en la línea del tiempo de ese día del Plan (si ya hay un
//    plan de ese sitio, no se repite: el plan lleva la marca «con entrada»).
//  · En «Billetes» se guarda el QR o la entrada como foto.
// ============================================================================

extension Entrada {
    /// Para «Cómo llegar»: el sitio exacto si se eligió en el mapa; si no, la dirección o el nombre.
    func lugar(destino: String) -> LugarMapa? {
        if let lat = latitud, let lon = longitud {
            return LugarMapa(nombre: "\(nombreVisible), \(destino)", latitud: lat, longitud: lon)
        }
        let dir = direccion.recortado
        if !dir.isEmpty {
            return LugarMapa(nombre: destino.isEmpty ? dir : "\(dir), \(destino)")
        }
        let sitio = nombre.recortado
        guard !sitio.isEmpty else { return nil }
        return LugarMapa(nombre: destino.isEmpty ? sitio : "\(sitio), \(destino)")
    }

    /// ¿Es el mismo sitio? ("Museo Frida Kahlo" ≈ "frida kahlo"). Sirve para no repetir
    /// en la línea del tiempo un plan y su entrada.
    static func mismoSitio(_ a: String, _ b: String) -> Bool {
        let x = HorarioOSM.normalizar(a)
        let y = HorarioOSM.normalizar(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        if x == y { return true }
        let corto = x.count <= y.count ? x : y
        let largo = x.count <= y.count ? y : x
        // Una palabra suelta y genérica ("museo", "tour"…) no basta para decir que es el mismo sitio.
        guard corto.count >= 4, !palabrasGenericas.contains(corto) else { return false }
        return " \(largo) ".contains(" \(corto) ")
    }

    private static let palabrasGenericas: Set<String> = [
        "museo", "museum", "parque", "park", "zoo", "tour", "free tour", "excursion",
        "entrada", "entradas", "monumento", "teatro", "concierto", "castillo", "catedral",
        "palacio", "iglesia", "mirador", "playa", "visita", "visita guiada"
    ]
}

extension LugarElegido {
    /// El sitio que ya tiene una entrada (si se eligió en el mapa).
    init?(entrada e: Entrada) {
        guard let lat = e.latitud, let lon = e.longitud else { return nil }
        self.init(nombre: e.nombreVisible, direccion: e.direccion, latitud: lat, longitud: lon)
    }
}

// ============================================================================
// TARJETA EN RESERVAS
// ============================================================================

struct TarjetaEntrada: View {
    let entrada: Entrada
    let destino: String

    private var textoDia: String {
        guard entrada.conFecha else { return "Fecha abierta" }
        return entrada.fecha.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    private var textoHora: String {
        let hora = entrada.fecha.formatted(date: .omitted, time: .shortened)
        return entrada.tipoEntrada.esTour ? "Quedada a las \(hora)" : "Entrada a las \(hora)"
    }

    var body: some View {
        let lugar = entrada.lugar(destino: destino)
        let enlace = urlDesdeTexto(entrada.urlReserva)

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Chip(texto: entrada.tipoEntrada.nombre.uppercased())
                Spacer()
                Text(textoDia)
                    .font(.caption2)
                    .foregroundStyle(Tema.tintaSuave)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("\(entrada.tipoEntrada.emoji) \(entrada.nombreVisible)")
                    .font(.titular(.headline))
                if entrada.conFecha && entrada.conHora {
                    Label(textoHora, systemImage: "clock")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
                if !entrada.direccion.isEmpty {
                    Text("📍 \(entrada.direccion)")
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                }
                if !entrada.notas.isEmpty {
                    Text(entrada.notas)
                        .font(.caption)
                        .foregroundStyle(Tema.tintaSuave)
                        .lineLimit(3)
                }
            }

            // Lo que costó (lo de 1 persona) y quién lo pagó.
            FilaPrecioReserva(reservaId: entrada.id)

            if !entrada.localizador.isEmpty || lugar != nil || enlace != nil {
                HStack(spacing: 8) {
                    if !entrada.localizador.isEmpty {
                        BotonCopiar(etiqueta: "Ref", valor: entrada.localizador)
                    }
                    if let lugar = lugar {
                        BotonComoLlegar(lugar: lugar)
                    }
                    if let enlace = enlace {
                        BotonEnlace(titulo: "Reserva", url: enlace)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// ============================================================================
// FORMULARIO (crear y editar)
// ============================================================================

struct FormularioEntrada: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion
    @Environment(\.dismiss) private var dismiss

    let escapada: Escapada
    private let esNuevo: Bool
    /// Cómo estaba al abrir el formulario: al guardar solo se manda lo que ha cambiado.
    private let original: Entrada?

    @State private var entrada: Entrada
    @State private var precio = DatosPrecio()               // lo que costó (va a Gastos)
    @State private var ubicacionTexto: String               // sitio o punto de encuentro
    @State private var ubicacionElegida: LugarElegido?

    /// `esBorrador`: viene relleno pero aún no está guardado.
    init(escapada: Escapada, existente: Entrada?, esBorrador: Bool = false) {
        self.escapada = escapada
        self.esNuevo = (existente == nil) || esBorrador
        self.original = esBorrador ? nil : existente
        // Ya guardada: su día y su hora, con el reloj de allí (en un viaje sin zona, igual que siempre).
        var e = existente.map { esBorrador ? $0 : escapada.enReloj($0) } ?? Entrada()
        if existente == nil {
            e.escapadaId = escapada.id
            // Por defecto, el primer día del viaje (o hoy, si ya estáis de viaje) a las 10:00.
            e.fecha = escapada.fechaParaDia(escapada.diaDeHoy ?? 1).conHora(10)
        }
        _entrada = State(initialValue: e)
        let lugar = LugarElegido(entrada: e)
        _ubicacionElegida = State(initialValue: lugar)
        _ubicacionTexto = State(initialValue: lugar?.nombre ?? e.direccion)
    }

    private var esTour: Bool { entrada.tipoEntrada.esTour }

    /// Pie de «¿Cuándo?» (con la nota de la hora del destino si hace falta).
    private var textoPieCuando: String {
        guard entrada.conFecha else {
            return "Fecha abierta (un pase, una entrada sin día…): no sale en la línea del tiempo."
        }
        var texto = "Sale en la línea del tiempo de ese día del Plan y, si tiene hora, en los avisos."
        if entrada.conHora, let nota = escapada.notaHoraDestino { texto += " " + nota }
        return texto
    }

    private var textoCampoNombre: String {
        esTour ? "Nombre (ej: Free tour por el centro)" : "Sitio (ej: Museo Frida Kahlo)"
    }

    private var textoInterruptorHora: String {
        esTour ? "Hora de quedada" : "Hora de entrada"
    }

    private var puedeGuardar: Bool {
        !entrada.nombre.recortado.isEmpty && precio.valido
    }

    private var textoFueraDelViaje: String {
        let inicio = escapada.fechaInicio.formatted(.dateTime.day().month(.abbreviated))
        let fin = escapada.fechaFin.formatted(.dateTime.day().month(.abbreviated))
        return "⚠️ Ese día no es del viaje (\(inicio) – \(fin)): no saldrá en el Plan."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Entrada o tour") {
                    Picker("Tipo", selection: $entrada.tipo) {
                        ForEach(TipoEntrada.allCases) { t in
                            Text("\(t.emoji) \(t.nombre)").tag(t.rawValue)
                        }
                    }
                    TextField(textoCampoNombre, text: $entrada.nombre)
                }

                Section {
                    Toggle("Día concreto", isOn: $entrada.conFecha)
                    if entrada.conFecha {
                        DatePicker("Día", selection: $entrada.fecha, displayedComponents: .date)
                        Toggle(textoInterruptorHora, isOn: $entrada.conHora)
                        if entrada.conHora {
                            DatePicker("Hora", selection: $entrada.fecha, displayedComponents: .hourAndMinute)
                        }
                        if escapada.diaDelViaje(para: entrada.fecha) == nil {
                            Text(textoFueraDelViaje)
                                .font(.caption)
                                .foregroundStyle(Tema.ambar)
                        }
                    }
                } header: {
                    Text("¿Cuándo?")
                } footer: {
                    Text(textoPieCuando)
                }

                Section {
                    CampoUbicacionPlan(texto: $ubicacionTexto, elegida: $ubicacionElegida, escapada: escapada) { lugar in
                        if entrada.nombre.recortado.isEmpty { entrada.nombre = lugar.nombre }
                    }
                } header: {
                    Text(esTour ? "Punto de encuentro" : "Dónde es")
                } footer: {
                    Text("Elige el sitio en las sugerencias del mapa y «Cómo llegar» te llevará a la puerta. Si no aparece, escribe la dirección o el punto de encuentro tal cual.")
                }

                Section("Reserva") {
                    TextField("Localizador o nº de pedido", text: $entrada.localizador)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("Enlace de la reserva o de la web", text: $entrada.urlReserva)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Notas (idioma, qué llevar, propina…)", text: $entrada.notas, axis: .vertical)
                        .lineLimit(1...4)
                }

                SeccionPrecioReserva(datos: $precio, escapada: escapada)
            }
            .fondoPapel()
            .navigationTitle(esNuevo ? "Nueva entrada" : "Editar entrada")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                // Si ya tenía precio, se carga del gasto enlazado.
                if !precio.cargado {
                    precio = GastoDeReserva.datos(de: entrada.id, almacen: almacen, miId: sesion.miId)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { guardar() }
                        .disabled(!puedeGuardar)
                }
            }
        }
    }

    private func guardar() {
        var e = escapada.deReloj(entrada)       // el día y la hora del formulario, como instante de allí
        e.escapadaId = escapada.id
        e.nombre = e.nombre.recortado
        e.localizador = e.localizador.recortado
        e.urlReserva = e.urlReserva.recortado
        e.notas = e.notas.recortado
        if !e.conFecha { e.conHora = false }
        if let l = ubicacionElegida {
            // Sitio exacto elegido en el mapa.
            e.latitud = l.latitud
            e.longitud = l.longitud
            e.direccion = l.direccion.recortado.isEmpty ? l.nombre : l.direccion
        } else {
            // Sin sitio del mapa: se guarda lo escrito tal cual (dirección o punto de encuentro).
            e.latitud = nil
            e.longitud = nil
            e.direccion = ubicacionTexto.recortado
        }
        if e.creadoPorId.isEmpty { e.creadoPorId = sesion.miId }
        almacen.guardar(e, en: .entradas, antes: original)
        // El precio va a Gastos como un gasto enlazado a la entrada.
        GastoDeReserva.guardar(
            precio, reservaId: e.id, escapadaId: escapada.id,
            concepto: e.nombreVisible,
            categoria: .entradas,
            fecha: e.conFecha ? e.fecha : escapada.fechaInicio,
            almacen: almacen, miId: sesion.miId
        )
        dismiss()
    }
}
