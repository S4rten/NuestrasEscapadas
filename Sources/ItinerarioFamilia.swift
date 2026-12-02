import SwiftUI
import UIKit

// ============================================================================
// ITINERARIO PARA LA FAMILIA (menú ⋯ de la escapada): un texto con las fechas,
// los vuelos y trenes, dónde dormís, el plan de cada día y el teléfono de
// emergencias del país, listo para mandarlo por WhatsApp o Mensajes.
// No lleva localizadores, asientos ni precios: solo dónde y cuándo estaréis.
// Sin asteriscos ni formatos raros, para que se lea bien en cualquier app.
// ============================================================================

extension Almacen {
    /// Texto del itinerario de una escapada para mandarlo a la familia.
    func itinerarioFamilia(_ e: Escapada, conPlan: Bool) -> String {
        let calendario = Calendar.current

        /// "vie, 12 dic" (en la zona indicada: los vuelos, en la de su aeropuerto).
        func dia(_ fecha: Date, zona: TimeZone = .current) -> String {
            var estilo = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
            estilo.timeZone = zona
            return fecha.formatted(estilo)
        }

        var lineas: [String] = []

        // Cabecera: título, destino y fechas.
        lineas.append("\(e.icono) \(e.titulo)")
        let destino = e.destino.recortado
        if !destino.isEmpty && HorarioOSM.normalizar(destino) != HorarioOSM.normalizar(e.titulo) {
            lineas.append("📍 \(destino)")
        }
        if calendario.isDate(e.fechaInicio, inSameDayAs: e.fechaFin) {
            lineas.append("🗓️ \(e.fechaInicio.formatted(date: .long, time: .omitted))")
        } else {
            lineas.append("🗓️ Del \(e.fechaInicio.formatted(date: .long, time: .omitted)) al \(e.fechaFin.formatted(date: .long, time: .omitted)) (\(e.totalDias) días)")
        }

        // Vuelos, en la hora local de cada aeropuerto (como en el billete).
        let vuelos = vuelosDe(e.id)
        if !vuelos.isEmpty {
            lineas.append("")
            lineas.append("✈️ Vuelos (hora local de cada aeropuerto)")
            for v in vuelos {
                let desde = v.ciudadOrigen.isEmpty ? v.origen : "\(v.ciudadOrigen) (\(v.origen))"
                let hasta = v.ciudadDestino.isEmpty ? v.destino : "\(v.ciudadDestino) (\(v.destino))"
                var partes = ["• \(dia(v.fechaHoraSalida, zona: v.zonaDeSalida)): \(desde) → \(hasta)"]
                let vuelo = [v.numeroVuelo, v.aerolinea].filter { !$0.isEmpty }.joined(separator: " ")
                if !vuelo.isEmpty { partes.append(vuelo) }
                partes.append("sale a las \(v.horaSalidaLocal) y llega a las \(v.horaLlegadaLocal)")
                lineas.append(partes.joined(separator: " · "))
            }
        }

        // Trenes.
        let trenes = trenesDe(e.id)
        if !trenes.isEmpty {
            lineas.append("")
            lineas.append("🚆 Trenes")
            for t in trenes {
                var partes = ["• \(dia(t.fechaHoraSalida)): \(t.estacionOrigen) → \(t.estacionDestino)"]
                if !t.operadora.isEmpty { partes.append(t.operadora) }
                let sale = t.fechaHoraSalida.formatted(date: .omitted, time: .shortened)
                let llega = t.fechaHoraLlegada.formatted(date: .omitted, time: .shortened)
                partes.append("sale a las \(sale) y llega a las \(llega)")
                lineas.append(partes.joined(separator: " · "))
            }
        }

        // Dónde dormís (con la dirección, por si hiciera falta).
        let alojamientos = alojamientosDe(e.id)
        if !alojamientos.isEmpty {
            lineas.append("")
            lineas.append("🏨 Dónde dormimos")
            for h in alojamientos {
                let nombre = h.nombre.recortado.isEmpty ? "Alojamiento" : h.nombre.recortado
                lineas.append("• \(nombre) · del \(dia(h.entrada)) al \(dia(h.salida))")
                let direccion = h.direccion.recortado
                if !direccion.isEmpty { lineas.append("   \(direccion)") }
            }
        }

        // Plan de cada día (planes y entradas con fecha, sin repetir).
        if conPlan {
            var dias: [String] = []
            for d in 1...e.totalDias {
                let fecha = e.fechaParaDia(d)
                let planes = UbicadorPlanes.ordenadas(almacen: self, escapada: e, dia: d)
                var cosas: [String] = []
                for a in planes {
                    if let h = a.hora, !a.todoElDia {
                        cosas.append("\(a.nombreSitio) (\(h.formatted(date: .omitted, time: .shortened)))")
                    } else {
                        cosas.append(a.nombreSitio)
                    }
                }
                for en in entradasDe(e.id) where en.conFecha && calendario.isDate(en.fecha, inSameDayAs: fecha) {
                    if planes.contains(where: { Entrada.mismoSitio($0.nombreSitio, en.nombre) }) { continue }
                    cosas.append(en.conHora
                                 ? "\(en.nombreVisible) (\(en.fecha.formatted(date: .omitted, time: .shortened)))"
                                 : en.nombreVisible)
                }
                if !cosas.isEmpty {
                    dias.append("• Día \(d), \(dia(fecha)): \(cosas.joined(separator: ", "))")
                }
            }
            if !dias.isEmpty {
                lineas.append("")
                lineas.append("🗺️ Plan")
                lineas.append(contentsOf: dias)
            }
        }

        // Teléfono de emergencias del país (de la Ficha del país; en España, el 112).
        let iso = e.paisCodigo.uppercased()
        let telefono: String? = iso == "ES" ? "112" : FichasPaises.datos[iso]?.emergencias
        if let telefono = telefono {
            lineas.append("")
            lineas.append("🆘 Emergencias en \(iso == "ES" ? "España" : Paises.nombre(iso)): \(telefono)")
        }

        return lineas.joined(separator: "\n")
    }
}

/// Ventana para ver el itinerario y mandarlo.
struct ItinerarioFamiliaView: View {
    @Environment(Almacen.self) var almacen
    @Environment(\.dismiss) private var dismiss
    let escapada: Escapada

    @AppStorage("escapadas_itinerario_con_plan") private var conPlan = true
    @State private var copiado = false

    private var texto: String {
        almacen.itinerarioFamilia(escapada, conPlan: conPlan)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Incluir el plan de cada día", isOn: $conPlan)
                } footer: {
                    Text("Sin localizadores, asientos ni precios: solo dónde y cuándo estaréis, para que en casa estén tranquilos.")
                }

                if escapada.esSorpresa {
                    Section {
                        Label("Es una sorpresa: pedidles que no digan nada 🤫", systemImage: "gift.fill")
                            .font(.subheadline)
                            .foregroundStyle(Tema.coral)
                    }
                }

                Section {
                    Text(texto)
                        .font(.callout)
                        .textSelection(.enabled)
                } header: {
                    Text("Así se verá")
                }

                Section {
                    ShareLink(item: texto) {
                        Label("Enviar por WhatsApp, Mensajes…", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        UIPasteboard.general.string = texto
                        copiado = true
                    } label: {
                        Label(copiado ? "Copiado" : "Copiar el texto", systemImage: copiado ? "checkmark" : "doc.on.doc")
                    }
                }
            }
            .fondoPapel()
            .navigationTitle("Itinerario para la familia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .onChange(of: conPlan) { _, _ in copiado = false }
        }
    }
}
