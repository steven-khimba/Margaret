import SwiftUI

/// Shared roles for every native screen. Colour signals an outcome, not navigation.
enum MargaretTheme {
  static let ground = Color(uiColor: .systemBackground)
  static let surface = Color(uiColor: .secondarySystemBackground)
  static let ink = Color(uiColor: .label)
  static let muted = Color(uiColor: .label).opacity(0.68)
  static let controlOutline = Color(uiColor: .label).opacity(0.45)
  static let accent = Color(
    uiColor: UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.58, green: 0.84, blue: 0.68, alpha: 1)
        : UIColor(red: 0.16, green: 0.36, blue: 0.26, alpha: 1)
    })
  static let danger = Color(
    uiColor: UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor(red: 1, green: 0.54, blue: 0.50, alpha: 1)
        : UIColor(red: 0.71, green: 0.14, blue: 0.09, alpha: 1)
    })
  static let margin: CGFloat = 24
  static let gap: CGFloat = 28
  static let controlHeight: CGFloat = 54
  static let fieldRadius: CGFloat = 12
  static let columnWidth: CGFloat = 600
}

struct MargaretButtonStyle: ButtonStyle {
  var primary = true
  var outlined = false
  var compact = false
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.body.weight(.semibold))
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, compact ? 0 : 20)
      .padding(.vertical, compact ? 10 : 16)
      .frame(
        maxWidth: compact ? nil : .infinity, minHeight: compact ? 44 : MargaretTheme.controlHeight
      )
      .foregroundStyle(
        primary && isEnabled
          ? MargaretTheme.ground
          : (outlined && isEnabled ? MargaretTheme.ink : MargaretTheme.muted)
      )
      .background(
        primary ? (isEnabled ? MargaretTheme.ink : MargaretTheme.surface) : .clear,
        in: RoundedRectangle(cornerRadius: MargaretTheme.fieldRadius)
      )
      .overlay {
        if outlined && !primary {
          RoundedRectangle(cornerRadius: MargaretTheme.fieldRadius)
            .strokeBorder(
              isEnabled ? MargaretTheme.controlOutline : MargaretTheme.surface, lineWidth: 1)
        }
      }
      .contentShape(Rectangle())
      .opacity(configuration.isPressed ? 0.65 : 1)
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.99 : 1)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
  }
}

struct JobStatus: View {
  let status: String
  var body: some View {
    Text(status.replacingOccurrences(of: "_", with: " ").capitalized)
      .font(.caption.weight(.medium))
      .foregroundStyle(MargaretTheme.muted)
  }
}

struct JobRow: View {
  let job: Job
  var weather: JobWeatherStore?
  var body: some View {
    HStack(alignment: .center, spacing: 16) {
      VStack(alignment: .leading, spacing: 6) {
        Text(job.title).font(.headline).foregroundStyle(MargaretTheme.ink)
        Text(job.customer).font(.subheadline).foregroundStyle(MargaretTheme.muted)
        if job.status != "enquiry" { JobStatus(status: job.status) }
        if let planned = job.plannedLabel {
          Text(planned).font(.footnote).foregroundStyle(MargaretTheme.muted)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Image(systemName: "chevron.right")
        .font(.footnote.weight(.medium)).foregroundStyle(MargaretTheme.muted)
    }
    .padding(16)
    .background {
      if let weather { JobWeatherView(job: job, store: weather, compact: true) }
    }
    .clipShape(RoundedRectangle(cornerRadius: MargaretTheme.fieldRadius))
    .accessibilityElement(children: .combine)
    .accessibilityValue(weather?.accessibilitySummary(for: job) ?? "")
    .contentShape(Rectangle())
  }
}
