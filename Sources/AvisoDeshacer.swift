import SwiftUI

// ============================================================================
// DESHACER AL BORRAR: al borrar un plan, un gasto, una tarea… sale abajo unos
// segundos «Plan borrado · Deshacer». Lo borrado ya se ha ido de la nube (y del
// otro iPhone); «Deshacer» lo vuelve a crear tal cual (Almacen.borrarConDeshacer).
// ============================================================================

struct AvisoDeshacer: View {
    @Environment(Almacen.self) var almacen

    var body: some View {
        ZStack {
            if let b = almacen.ultimoBorrado {
                HStack(spacing: 12) {
                    Image(systemName: "trash")
                        .foregroundStyle(Color.white.opacity(0.8))
                    Text(b.texto)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.white)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { almacen.deshacerBorrado() }
                    } label: {
                        Text("Deshacer")
                            .font(.subheadline.bold())
                            .foregroundStyle(Tema.coral)
                    }
                    .accessibilityHint("Vuelve a crear lo que acabas de borrar")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: Color.black.opacity(0.2), radius: 10, x: 0, y: 4)
                .padding(.horizontal, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                // Se va solo pasados unos segundos (si llega otro borrado, cuenta de nuevo).
                .task(id: b.id) {
                    try? await Task.sleep(nanoseconds: UInt64(Almacen.segundosDeshacer * 1_000_000_000))
                    if Task.isCancelled { return }
                    withAnimation(.easeInOut(duration: 0.2)) { almacen.olvidarBorrado(b.id) }
                }
                .onAppear {
                    UIAccessibility.post(notification: .announcement, argument: "\(b.texto). Puedes deshacerlo.")
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: almacen.ultimoBorrado?.id)
    }
}
