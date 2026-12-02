import SwiftUI

// ============================================================================
// TRANSICIÓN ZOOM (Próximas → ficha del viaje)
// En iOS 18 la tarjeta del viaje «crece» hasta convertirse en su ficha, y al
// volver se encoge a su sitio. En iOS 17 la app sigue igual, con el paso
// lateral de siempre: estos modificadores no hacen nada.
// ============================================================================

extension View {
    /// La tarjeta desde la que sale el zoom (`id` = el de la escapada).
    @ViewBuilder
    func origenZoom(_ id: String, en espacio: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            self.matchedTransitionSource(id: id, in: espacio) { origen in
                origen.clipShape(RoundedRectangle(cornerRadius: Tema.radioTarjeta, style: .continuous))
            }
        } else {
            self
        }
    }

    /// La pantalla a la que llega el zoom (misma `id` que su tarjeta).
    @ViewBuilder
    func destinoZoom(_ id: String, en espacio: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            self.navigationTransition(.zoom(sourceID: id, in: espacio))
        } else {
            self
        }
    }
}
