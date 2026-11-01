import SwiftUI

/// The Ionic iOS 27 reference expressed with native, adaptive materials.
/// Content uses system grouped surfaces; the OS supplies glass to navigation.
enum MargaretTheme {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.58, green: 0.84, blue: 0.68, alpha: 1)
            : UIColor(red: 0.16, green: 0.36, blue: 0.26, alpha: 1)
    })
    static let onAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.07, green: 0.16, blue: 0.11, alpha: 1)
            : .white
    })
}

struct MargaretPrimaryButton: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(MargaretTheme.accent)
                .foregroundStyle(MargaretTheme.onAccent)
        } else {
            content
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(MargaretTheme.accent)
                .foregroundStyle(MargaretTheme.onAccent)
        }
    }
}

struct JobStatus: View {
    let status: String
    var body: some View {
        Text(status.replacingOccurrences(of: "_", with: " ").capitalized)
            .font(.caption.weight(.medium))
            .foregroundStyle(MargaretTheme.accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(MargaretTheme.accent.opacity(0.12), in: Capsule())
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct JobRow: View {
    let job: Job
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if !typeSize.isAccessibilitySize {
                Text(String(job.customer.prefix(1)).uppercased())
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(MargaretTheme.accent)
                    .frame(width: 40, height: 40)
                    .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text(job.title).font(.headline).foregroundStyle(.primary)
                Text(job.customer).font(.subheadline).foregroundStyle(.secondary)
                JobStatus(status: job.status)
            }
        }
        .padding(.vertical, 8)
    }
}

struct PilotNotice: View {
    let text: String
    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "internaldrive")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .labelStyle(.titleAndIcon)
        .padding(.vertical, 4)
    }
}
