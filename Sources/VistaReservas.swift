import SwiftUI

// ============================================================================
// PESTAÑA RESERVAS: vuelos, trenes y alojamientos
// ============================================================================

struct ReservasSecciones: View {
    @Environment(Almacen.self) var almacen
    let escapada: Escapada
    @Binding var hoja: HojaDetalle?

    var body: some View {
        // Vuelos
        Section {
            ForEach(almacen.vuelosDe(escapada.id)) { vuelo in
                VStack(alignment: .leading, spacing: 8) {
                    TarjetaVuelo(vuelo: vuelo)
                    BotonBilletes(reservaId: vuelo.id, titulo: "Vuelo \(vuelo.origen) → \(vuelo.destino)", hoja: $hoja)
                }
                    .contentShape(Rectangle())
                    .onTapGesture { hoja = .vuelo(vuelo) }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            almacen.borrarReserva(id: vuelo.id, de: .vuelos)
                        } label: {
                            Label("Borrar", systemImage: "trash")
                        }
                    }
            }
            Button {
                hoja = .vuelo(nil)
            } label: {
                Label("Añadir vuelo", systemImage: "airplane.circle.fill")
            }
        } header: {
            CabeceraSeccion(titulo: "Vuelos")
        }

        // Trenes
        Section {
            ForEach(almacen.trenesDe(escapada.id)) { tren in
                VStack(alignment: .leading, spacing: 8) {
                    TarjetaTren(tren: escapada.enReloj(tren))      // con la hora de allí (viaje con zona)
                    BotonBilletes(reservaId: tren.id, titulo: "Tren \(tren.estacionOrigen) → \(tren.estacionDestino)", hoja: $hoja)
                }
                    .contentShape(Rectangle())
                    .onTapGesture { hoja = .tren(tren) }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            almacen.borrarReserva(id: tren.id, de: .trenes)
                        } label: {
                            Label("Borrar", systemImage: "trash")
                        }
                    }
            }
            Button {
                hoja = .tren(nil)
            } label: {
                Label("Añadir billete de tren", systemImage: "tram.circle.fill")
            }
        } header: {
            CabeceraSeccion(titulo: "Trenes")
        }

        // Coche de alquiler: recogida, devolución, combustible y fotos (CocheAlquiler.swift).
        SeccionCochesAlquiler(escapada: escapada, hoja: $hoja)

        // Alojamientos
        Section {
            ForEach(almacen.alojamientosDe(escapada.id)) { alojamiento in
                VStack(alignment: .leading, spacing: 8) {
                    TarjetaAlojamiento(alojamiento: escapada.enReloj(alojamiento), destino: escapada.destino)
                    // En el alojamiento ya no se añaden billetes; solo se ven los que ya estaban guardados.
                    if !almacen.billetesDe(reserva: alojamiento.id).isEmpty {
                        BotonBilletes(reservaId: alojamiento.id, titulo: alojamiento.nombre.isEmpty ? "Alojamiento" : alojamiento.nombre, hoja: $hoja)
                    }
                }
                    .contentShape(Rectangle())
                    .onTapGesture { hoja = .alojamiento(alojamiento) }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            almacen.borrarReserva(id: alojamiento.id, de: .alojamientos)
                        } label: {
                            Label("Borrar", systemImage: "trash")
                        }
                    }
            }
            Button {
                hoja = .alojamiento(nil)
            } label: {
                Label("Añadir hotel, apartamento o alojamiento", systemImage: "bed.double.fill")
            }
        } header: {
            CabeceraSeccion(titulo: "Alojamiento")
        } footer: {
            Text("Toca una reserva para editarla y desliza para borrarla. En los vuelos y trenes, «Billetes» guarda la tarjeta de embarque o el QR como foto.")
        }

        // Entradas y tours: museos, parques, espectáculos, free tours, tours de pago…
        // En una empresa no tienen sentido (Empresa.swift).
        if almacen.capacidades.entradas {
        Section {
            ForEach(almacen.entradasDe(escapada.id)) { entrada in
                VStack(alignment: .leading, spacing: 8) {
                    TarjetaEntrada(entrada: escapada.enReloj(entrada), destino: escapada.destino)
                    BotonBilletes(reservaId: entrada.id, titulo: entrada.nombreVisible, hoja: $hoja)
                }
                    .contentShape(Rectangle())
                    .onTapGesture { hoja = .entrada(entrada) }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            almacen.borrarReserva(id: entrada.id, de: .entradas)
                        } label: {
                            Label("Borrar", systemImage: "trash")
                        }
                    }
            }
            Button {
                hoja = .entrada(nil)
            } label: {
                Label("Añadir entrada o tour", systemImage: "ticket.fill")
            }
        } header: {
            CabeceraSeccion(titulo: "Entradas y tours")
        } footer: {
            Text("Museos, parques, espectáculos, free tours o tours de pago. Con día salen en la línea del tiempo del Plan. El precio es el de 1 persona: en Gastos se apunta el de todas. En «Billetes» puedes guardar el QR de la entrada.")
        }
        }
    }
}

// ============================================================================
// TARJETAS
// ============================================================================

struct TarjetaVuelo: View {
    let vuelo: Vuelo

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Chip(texto: vuelo.trayecto.uppercased(), color: Tema.coral)
                Text([vuelo.aerolinea, vuelo.numeroVuelo].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption.bold())
                    .foregroundStyle(Tema.tintaSuave)
                Spacer()
                Text(vuelo.diaSalidaLocal)
                    .font(.caption2)
                    .foregroundStyle(Tema.tintaSuave)
            }

            // Como en la tarjeta de embarque: los aeropuertos en grande y el avión en medio del trayecto.
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(vuelo.origen)
                        .font(.titular(.largeTitle))
                        .foregroundStyle(Tema.tinta)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if !vuelo.ciudadOrigen.isEmpty {
                        Text(vuelo.ciudadOrigen)
                            .font(.caption2)
                            .foregroundStyle(Tema.tintaSuave)
                            .lineLimit(1)
                    }
                    Text(vuelo.horaSalidaLocal)
                        .font(.cifra(.headline))
                        .foregroundStyle(Tema.coral)
                }

                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        TrazoTrayecto()
                        Image(systemName: "airplane")
                            .font(.subheadline)
                            .foregroundStyle(Tema.coral)
                        TrazoTrayecto()
                    }
                    if let minutos = vuelo.minutosDeVuelo {
                        Text(textoDuracion(minutos))
                            .font(.caption2)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                }
                .padding(.top, 14)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(vuelo.destino)
                        .font(.titular(.largeTitle))
                        .foregroundStyle(Tema.tinta)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if !vuelo.ciudadDestino.isEmpty {
                        Text(vuelo.ciudadDestino)
                            .font(.caption2)
                            .foregroundStyle(Tema.tintaSuave)
                            .lineLimit(1)
                    }
                    Text(vuelo.horaLlegadaLocal)
                        .font(.cifra(.headline))
                        .foregroundStyle(Tema.tinta)
                }
            }

            if vuelo.tieneHoraLocalDistinta {
                HStack {
                    Text("🕐 Horas locales de cada aeropuerto")
                        .font(.caption2)
                        .foregroundStyle(Tema.tintaSuave)
                    Spacer()
                }
            }

            if !vuelo.terminalPuerta.isEmpty || !vuelo.asiento.isEmpty {
                HStack(spacing: 12) {
                    if !vuelo.terminalPuerta.isEmpty {
                        Label(vuelo.terminalPuerta, systemImage: "door.left.hand.open")
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                    if !vuelo.asiento.isEmpty {
                        Text("💺 \(vuelo.asiento)")
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                            .lineLimit(1)
                    }
                    Spacer()
                }
            }

            // Lo que costó y quién lo pagó (si se puso el precio).
            FilaPrecioReserva(reservaId: vuelo.id)

            // El mismo día del vuelo: retrasos, puerta y cinta (con la clave de horarios).
            FilaEstadoVuelo(vuelo: vuelo)

            let enlace = urlDesdeTexto(vuelo.urlReserva)
            if !vuelo.localizador.isEmpty || enlace != nil {
                // El troquel de la tarjeta de embarque, y debajo el localizador y el check-in.
                TroquelBillete()
                HStack(spacing: 8) {
                    if !vuelo.localizador.isEmpty {
                        BotonCopiar(etiqueta: "Loc", valor: vuelo.localizador)
                    }
                    Spacer()
                    if let enlace {
                        BotonEnlace(titulo: "Check-in", url: enlace, icono: "arrow.up.right.square")
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }
}

struct TarjetaTren: View {
    let tren: TrenViaje

    /// Minutos de viaje (nil si la llegada no es después de la salida).
    private var minutosDeViaje: Int? {
        let m = Int(tren.fechaHoraLlegada.timeIntervalSince(tren.fechaHoraSalida) / 60)
        return m > 0 ? m : nil
    }

    var body: some View {
        let enlace = urlDesdeTexto(tren.urlReserva)
        VStack(spacing: 12) {
            HStack {
                Chip(texto: tren.trayecto.uppercased(), color: Tema.coral)
                Text("🚂 \(tren.operadora)")
                    .font(.caption.bold())
                    .foregroundStyle(Tema.tintaSuave)
                Spacer()
                Text(tren.fechaHoraSalida.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2)
                    .foregroundStyle(Tema.tintaSuave)
            }

            // Las horas en grande y las estaciones debajo, con el tren en medio del trayecto.
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tren.fechaHoraSalida.formatted(date: .omitted, time: .shortened))
                        .font(.cifra(.title2))
                        .foregroundStyle(Tema.coral)
                    Text(tren.estacionOrigen)
                        .font(.titular(.subheadline))
                        .foregroundStyle(Tema.tinta)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        TrazoTrayecto()
                        Image(systemName: "tram.fill")
                            .font(.subheadline)
                            .foregroundStyle(Tema.coral)
                        TrazoTrayecto()
                    }
                    if let m = minutosDeViaje {
                        Text(textoDuracion(m))
                            .font(.caption2)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                }
                .frame(width: 84)
                .padding(.top, 8)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(tren.fechaHoraLlegada.formatted(date: .omitted, time: .shortened))
                        .font(.cifra(.title2))
                        .foregroundStyle(Tema.tinta)
                    Text(tren.estacionDestino)
                        .font(.titular(.subheadline))
                        .foregroundStyle(Tema.tinta)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }

            FilaPrecioReserva(reservaId: tren.id)

            if !tren.localizador.isEmpty || enlace != nil {
                // El troquel del billete, y debajo el localizador y el enlace.
                TroquelBillete()
                HStack(spacing: 8) {
                    if !tren.localizador.isEmpty {
                        BotonCopiar(etiqueta: "Loc", valor: tren.localizador)
                    }
                    Spacer()
                    if let enlace {
                        BotonEnlace(titulo: "Billete", url: enlace, icono: "arrow.up.right.square")
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }
}

struct TarjetaAlojamiento: View {
    let alojamiento: Alojamiento
    let destino: String

    private var consultaMapa: String {
        alojamiento.direccion.isEmpty ? "\(alojamiento.nombre) \(destino)" : alojamiento.direccion
    }

    /// Noches entre la entrada y la salida.
    private var noches: Int {
        let d = Calendar.current.dateComponents([.day], from: alojamiento.entrada.inicioDelDia, to: alojamiento.salida.inicioDelDia).day ?? 0
        return max(0, d)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(alojamiento.nombre.isEmpty ? "Alojamiento reservado" : alojamiento.nombre)
                        .font(.titular(.title3))
                        .foregroundStyle(Tema.tinta)
                    if !alojamiento.direccion.isEmpty {
                        Text("📍 \(alojamiento.direccion)")
                            .font(.caption)
                            .foregroundStyle(Tema.tintaSuave)
                    }
                }
                Spacer(minLength: 8)
                if noches > 0 {
                    Chip(texto: noches == 1 ? "1 noche" : "\(noches) noches", color: Tema.marino)
                }
            }

            // La entrada y la salida, una al lado de la otra.
            HStack(spacing: 8) {
                cajaFecha("Entrada", alojamiento.entrada)
                cajaFecha("Salida", alojamiento.salida)
            }

            FilaPrecioReserva(reservaId: alojamiento.id)

            HStack(spacing: 8) {
                if !alojamiento.codigoReserva.isEmpty {
                    BotonCopiar(etiqueta: "Ref", valor: alojamiento.codigoReserva)
                }
                if let mapa = urlMapa(consulta: consultaMapa),
                   !(alojamiento.nombre.isEmpty && alojamiento.direccion.isEmpty) {
                    BotonEnlace(titulo: "Cómo llegar", url: mapa, icono: "map.fill")
                }
                if let reserva = urlDesdeTexto(alojamiento.urlReserva) {
                    BotonEnlace(titulo: "Reserva", url: reserva)
                }
            }
        }
        .padding(.vertical, 4)
    }

    /// Caja con el día y la hora de la entrada o de la salida.
    private func cajaFecha(_ titulo: String, _ fecha: Date) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(titulo.uppercased())
                .font(.caption2.weight(.semibold))
                .tracking(1)
                .foregroundStyle(Tema.tintaSuave)
            Text(fecha.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Tema.tinta)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(fecha.formatted(date: .omitted, time: .shortened))
                .font(.cifra(.headline))
                .foregroundStyle(Tema.coral)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Tema.caja, in: RoundedRectangle(cornerRadius: Tema.radioCaja, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// ============================================================================
// PIEZAS DE LAS TARJETAS DE VIAJE
// ============================================================================

/// Trazo discontinuo entre el origen y el destino (a cada lado del avión o del tren).
struct TrazoTrayecto: View {
    var body: some View {
        LineaDiscontinua()
            .stroke(Tema.tintaSuave.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 4]))
            .frame(maxWidth: .infinity)
            .frame(height: 2)
            .accessibilityHidden(true)
    }
}

/// El troquel de un billete: una raya discontinua de lado a lado, antes del localizador.
struct TroquelBillete: View {
    var body: some View {
        LineaDiscontinua()
            .stroke(Tema.tintaSuave.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [6, 5]))
            .frame(maxWidth: .infinity)
            .frame(height: 2)
            .accessibilityHidden(true)
    }
}
