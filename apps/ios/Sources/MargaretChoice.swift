import SwiftUI

/// A menu whose selected value can grow with accessibility text instead of clipping.
struct MargaretChoice<Options: View>: View {
  let title: String
  let value: String
  @ViewBuilder var options: Options
  var body: some View {
    Menu {
      options
    } label: {
      HStack(alignment: .center, spacing: 12) {
        Text(value).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 8)
        Image(systemName: "chevron.up.chevron.down").font(.caption)
      }
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .foregroundStyle(MargaretTheme.ink)
    .accessibilityLabel(title)
    .accessibilityValue(value)
  }
}
