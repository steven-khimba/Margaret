import SwiftUI

/// One column, one pair of margins, one surface for native forms and content.
struct MargaretPage<Content: View>: View {
  var keyboardActive = false
  var dismissKeyboard: (() -> Void)?
  @ViewBuilder var content: Content
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: MargaretTheme.gap) { content }
        .frame(maxWidth: MargaretTheme.columnWidth, alignment: .leading)
        .padding(MargaretTheme.margin)
        .frame(maxWidth: .infinity)
    }
    .scrollDismissesKeyboard(.immediately)
    .background(MargaretTheme.ground)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if keyboardActive, let dismissKeyboard {
        HStack {
          Spacer()
          Button("Done", action: dismissKeyboard)
            .accessibilityIdentifier("keyboard-dismiss")
            .font(.body.weight(.medium))
            .buttonStyle(.plain)
            .frame(minWidth: 44, minHeight: 44)
        }
        .foregroundStyle(MargaretTheme.ink)
        .padding(.horizontal, MargaretTheme.margin)
        .background(MargaretTheme.ground)
      }
    }
  }
}

struct MargaretHeader: View {
  let title: String
  var wordmark = false
  var back: (() -> Void)?
  var close: (() -> Void)?
  var closeLabel = "Close"
  var account: (() -> Void)?
  var disabled = false
  var busy: Bool?
  var activityLabel = "Loading"

  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      if let back {
        Button(action: back) { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
          .accessibilityLabel("Back")
      }
      Text(title)
        .font(
          wordmark ? .system(.title, design: .serif, weight: .medium) : .title2.weight(.semibold)
        )
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("screen-title")
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
      if let busy {
        ZStack {
          if busy {
            ProgressView().tint(MargaretTheme.ink)
              .accessibilityLabel(activityLabel)
              .accessibilityIdentifier("screen-loading")
          }
        }
        .frame(width: 24, height: 24)
      }
      if let close {
        Button(action: close) { Image(systemName: "xmark").frame(width: 44, height: 44) }
          .accessibilityLabel(closeLabel)
      }
      if let account {
        Button(action: account) {
          Image(systemName: "person.crop.circle").frame(width: 44, height: 44)
        }
        .accessibilityLabel("Account")
      }
    }
    .buttonStyle(.plain)
    .foregroundStyle(MargaretTheme.ink)
    .disabled(disabled)
    .frame(maxWidth: MargaretTheme.columnWidth)
    .padding(.horizontal, MargaretTheme.margin)
    .padding(.top, 16)
    .padding(.bottom, 4)
    .frame(maxWidth: .infinity)
    .background(MargaretTheme.ground)
  }
}

/// The resting label always measures the button; progress never adds layout space.
struct MargaretActionLabel: View {
  let title: String
  let busy: Bool
  var activityLabel = "Saving…"

  var body: some View {
    Text(title)
      .opacity(busy ? 0 : 1)
      .overlay {
        if busy { ProgressView().tint(MargaretTheme.muted) }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(busy ? activityLabel : title)
  }
}

struct MargaretField<Content: View>: View {
  let title: String
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.subheadline.weight(.medium))
      content
        .font(.body)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: MargaretTheme.controlHeight, alignment: .leading)
        .background(
          MargaretTheme.surface,
          in: RoundedRectangle(cornerRadius: MargaretTheme.fieldRadius))
    }
    .foregroundStyle(MargaretTheme.ink)
  }
}

struct MargaretSection<Content: View>: View {
  let title: String
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(title).font(.headline).accessibilityAddTraits(.isHeader)
      content
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct MargaretFeedback: View {
  let text: String
  var success = false
  var body: some View {
    Label(text, systemImage: success ? "checkmark.circle" : "exclamationmark.circle")
      .font(.callout)
      .foregroundStyle(success ? MargaretTheme.accent : MargaretTheme.ink)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityAddTraits(.updatesFrequently)
  }
}

struct MargaretBottomAction<Content: View>: View {
  @ViewBuilder var content: Content
  var body: some View {
    content
      .buttonStyle(MargaretButtonStyle())
      .frame(maxWidth: MargaretTheme.columnWidth)
      .padding(.horizontal, MargaretTheme.margin)
      .padding(.vertical, 12)
      .frame(maxWidth: .infinity)
      .background(MargaretTheme.ground)
  }
}
