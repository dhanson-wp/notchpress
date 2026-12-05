import NPCore
import SwiftUI

extension PostFormat {
    var label: String {
        switch self {
        case .standard: "Post"
        case .status: "Status"
        case .link: "Link"
        case .gallery: "Gallery"
        case .image: "Image"
        case .video: "Video"
        case .quote: "Quote"
        case .aside: "Aside"
        case .audio: "Audio"
        case .chat: "Chat"
        }
    }
    var symbol: String {
        switch self {
        case .standard: "doc.text"
        case .status: "text.bubble"
        case .link: "link"
        case .gallery: "square.grid.2x2"
        case .image: "photo"
        case .video: "play.rectangle"
        case .quote: "quote.opening"
        case .aside: "text.alignleft"
        case .audio: "waveform"
        case .chat: "bubble.left.and.bubble.right"
        }
    }
}

/// The row of post formats. The highlight slides between them; the selected one shows its name.
struct FormatRail: View {
    var formats: [PostFormat]
    var selection: PostFormat
    var onSelect: (PostFormat) -> Void
    @Namespace private var pill
    @State private var hovered: PostFormat?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(formats) { format in
                let selected = format == selection
                Button { onSelect(format) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: format.symbol).font(.system(size: 11.5, weight: .semibold))
                        if selected {
                            Text(format.label).font(Theme.font(12, .semibold))
                                .fixedSize()
                                .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.06)), removal: .opacity.animation(.easeIn(duration: 0.06))))
                        }
                    }
                    .foregroundStyle(selected ? Theme.text : (hovered == format ? Theme.text : Theme.textSecondary))
                    .padding(.horizontal, selected ? 11 : 9)
                    .frame(height: 28)
                    .background {
                        if selected {
                            Capsule().fill(Theme.fillStrong).matchedGeometryEffect(id: "pill", in: pill)
                        } else if hovered == format {
                            Capsule().fill(Theme.fill)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle(scale: 0.95))
                .onHover { hovered = $0 ? format : (hovered == format ? nil : hovered) }
                .help(format.label)
                .accessibilityLabel(format.label)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .animation(Motion.snap, value: selection)
        .animation(Motion.micro, value: hovered)
    }
}
