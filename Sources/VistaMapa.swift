import SwiftUI
import MapKit

// ============================================================================
// MAPA: chinchetas de todas las escapadas con coordenadas.
// Las sorpresas aún ocultas para ti no aparecen ni en el mapa ni en la lista.
// ============================================================================

struct MapaView: View {
    @Environment(Almacen.self) var almacen
    @EnvironmentObject var sesion: Sesion

    @State private var camara: MapCameraPosition = .automatic

    private var visibles: [Escapada] {
        almacen.escapadas
            .filter { !$0.sorpresaOculta(para: sesion.miId) }
            .sorted { $0.fechaInicio > $1.fechaInicio }
    }

    private var conCoordenadas: [Escapada] {
        visibles.filter { $0.latitud != nil && $0.longitud != nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            Map(position: $camara) {
                ForEach(conCoordenadas) { e in
                    Marker(
                        "\(e.icono) \(e.titulo)",
                        coordinate: CLLocationCoordinate2D(
                            latitude: e.latitud ?? 0,
                            longitude: e.longitud ?? 0
                        )
                    )
                    // Coral las que están por venir y verde las ya vividas.
                    .tint(e.yaVivida ? Tema.salvia : Tema.coral)
                }
            }
            .frame(height: 300)

            List {
                if visibles.isEmpty {
                    ContentUnavailableView(
                        "Todavía no hay escapadas",
                        systemImage: "map",
                        description: Text("Cuando añadáis viajes, aparecerán aquí.")
                    )
                } else {
                    Section {
                        ForEach(visibles) { e in
                            NavigationLink(value: e.id) {
                                HStack(spacing: 12) {
                                    // Miniatura con la foto del destino, como en Próximas.
                                    PortadaDestino(destino: e.destino, pais: e.paisCodigo, emoji: e.icono, tamanoEmoji: 20)
                                        .frame(width: 44, height: 44)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(e.titulo)
                                            .font(.titular(.headline))
                                            .foregroundStyle(Tema.tinta)
                                            .lineLimit(1)
                                        Text(e.destino)
                                            .font(.caption)
                                            .foregroundStyle(Tema.tintaSuave)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if e.latitud == nil || e.longitud == nil {
                                        Image(systemName: "mappin.slash")
                                            .font(.caption)
                                            .foregroundStyle(Tema.tintaSuave)
                                    } else {
                                        // El mismo color que su chincheta del mapa.
                                        Circle()
                                            .fill(e.yaVivida ? Tema.salvia : Tema.coral)
                                            .frame(width: 10, height: 10)
                                            .accessibilityLabel(e.yaVivida ? "Ya vivida" : "Por venir")
                                    }
                                }
                            }
                        }
                    } header: {
                        CabeceraSeccion(titulo: "Todas las escapadas")
                    } footer: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("En el mapa, en coral las escapadas que están por venir y en verde las ya vividas.")
                            if conCoordenadas.count < visibles.count {
                                Text("Las escapadas con el icono tachado no tienen ubicación exacta: edítalas y elige el destino de la lista de sugerencias.")
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .fondoPapel()
        }
        .navigationDestination(for: String.self) { id in
            DetalleEscapadaView(escapadaId: id)
        }
    }
}
