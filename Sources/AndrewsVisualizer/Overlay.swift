import SwiftUI

final class OverlayModel: ObservableObject {
    @Published var track = Track()
    @Published var status = ""
    @Published var notice = ""
    @Published var visible = false
    /// How grown the garden is, shown under the artist after pressing I.
    @Published var garden = ""
}

/// Song title in the corner. Appears on a new song or mouse movement, then gets out of the way.
struct Overlay: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !model.status.isEmpty {
                Text(model.status)
                    .font(.system(size: 14, weight: .medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.6), in: Capsule())
                    .frame(maxWidth: .infinity, alignment: .topTrailing)
            }
            Spacer()
            if !model.notice.isEmpty {
                Text(model.notice)
                    .font(.system(size: 15, weight: .medium))
                    .frame(maxWidth: 460, alignment: .leading)
                    .padding(.bottom, 10)
            }
            Group {
                Text(model.track.title)
                    .font(.system(size: 30, weight: .bold).width(.expanded))
                Text(model.track.artist)
                    .font(.system(size: 17, weight: .medium).width(.expanded))
                    .opacity(0.8)
                if !model.garden.isEmpty {
                    Text(model.garden)
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .opacity(0.8)
                }
            }
            .lineLimit(1)
            .opacity(model.visible ? 1 : 0)
            .animation(.easeInOut(duration: model.visible ? 0.3 : 1.2), value: model.visible)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.7), radius: 10)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .allowsHitTesting(false)
    }
}
