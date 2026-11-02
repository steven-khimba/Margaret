import SwiftUI

struct CallEircodeView: View {
  let item: CallEircodeState.Item
  @State var expanded = false
  @Environment(\.dynamicTypeSize) private var typeSize
  var body: some View {
    VStack(spacing: 8) {
      Text("Eircode · \(item.customer)").font(.callout).foregroundStyle(MargaretTheme.muted)
      if let code = item.eircode {
        Text(
          verbatim: typeSize.isAccessibilitySize
            ? code.replacingOccurrences(of: " ", with: "\n") : code
        )
        .font(.system(.largeTitle, design: .monospaced).weight(.semibold))
        .tracking(2).textSelection(.enabled)
        .accessibilityIdentifier("call-eircode")
        .accessibilityLabel(CheckedEircode(eircode: code).readBack)
      }
      Text(message).font(.callout).foregroundStyle(MargaretTheme.muted)
        .accessibilityIdentifier("call-eircode-status")
      if let address = item.address {
        DisclosureGroup("Matched address", isExpanded: $expanded) {
          Text(verbatim: address).font(.callout).textSelection(.enabled).multilineTextAlignment(
            .leading
          )
          .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
        }
        .tint(MargaretTheme.ink)
      }
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .foregroundStyle(MargaretTheme.ink)
  }
  private var message: String {
    switch item.status {
    case .check: "Is this correct? Tell Margaret."
    case .invalid: "Please spell the seven characters again."
    case .lookingUp: "Looking up the address…"
    case .found: "Check the address with Margaret."
    case .manual: "I couldn’t find a full address. You can say it instead."
    case .limited: "Please give Margaret the full address instead."
    }
  }
}
