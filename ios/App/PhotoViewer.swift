import SwiftUI

/// The full-screen photo: pinch to zoom, drag to pan, double tap to toggle. The photo sits on
/// black like the system viewer, the close button is glass.
struct PhotoViewer: View {
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject var s: Store
  let image: UIImage
  @State private var scale: CGFloat = 1
  @State private var settled: CGFloat = 1
  @State private var offset = CGSize.zero
  @State private var dragged = CGSize.zero

  var body: some View {
    ZStack(alignment: .topTrailing) {
      Color.black.ignoresSafeArea()
      Image(uiImage: image).resizable().scaledToFit()
        .scaleEffect(scale).offset(offset)
        .gesture(
          MagnifyGesture()
            .onChanged { scale = max(1, min(6, settled * $0.magnification)) }
            .onEnded { _ in
              settled = scale
              if scale == 1 { reset() }
            }
        )
        .simultaneousGesture(
          DragGesture()
            .onChanged { if scale > 1 { offset = pan($0.translation) } }
            .onEnded { _ in dragged = offset }
        )
        .onTapGesture(count: 2) {
          withAnimation { if scale > 1 { reset() } else { scale = 2.5; settled = 2.5 } }
        }
        .accessibilityLabel(s.t("Photo", "Фото"))
        .accessibilityAddTraits(.isImage)
      Button {
        dismiss()
      } label: {
        Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
      }
      .glassCapsule(interactive: true).padding(Metrics.gap)
      .accessibilityLabel(s.t("Close", "Закрыть"))
    }
  }

  private func pan(_ translation: CGSize) -> CGSize {
    CGSize(width: dragged.width + translation.width, height: dragged.height + translation.height)
  }

  private func reset() {
    scale = 1
    settled = 1
    offset = .zero
    dragged = .zero
  }
}
