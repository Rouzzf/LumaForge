import SwiftUI

struct StudioIconButton: View {
    let systemImage: String
    var size: CGFloat = 28
    var isActive: Bool = false
    var activeColor: Color = .accentColor
    var helpText: String = ""
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size >= 28 ? 12.5 : 11, weight: .medium))
                .foregroundStyle(isActive ? activeColor : .primary)
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(
                            isActive
                                ? activeColor.opacity(0.20)
                                : (isHovered ? Color.primary.opacity(0.10) : Color.primary.opacity(0.04))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isActive ? activeColor.opacity(0.55) : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

struct StudioPillButton: View {
    let title: String
    let systemImage: String?
    var height: CGFloat = 26
    var tint: Color? = nil
    var gradient: LinearGradient? = nil
    var isActive: Bool = false
    var helpText: String = ""
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 9)
            .frame(height: height)
            .foregroundStyle(tint != nil ? .white : .primary)
            .background(backgroundShape)
            .overlay(
                Capsule()
                    .stroke(isActive ? Color.purple.opacity(0.7) : Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
    }

    @ViewBuilder
    private var backgroundShape: some View {
        if let gradient {
            Capsule().fill(gradient)
        } else if let tint {
            Capsule().fill(isHovered ? tint.opacity(0.88) : tint)
        } else {
            Capsule().fill(isHovered ? Color.primary.opacity(0.13) : Color.primary.opacity(0.07))
        }
    }
}
