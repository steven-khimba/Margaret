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

struct MargaretHeaderAction: Identifiable {
  let title: String
  let systemImage: String
  var disabled = false
  let perform: () -> Void
  var id: String { title }
}

struct MargaretOptionsMenu: View {
  let actions: [MargaretHeaderAction]
  let label: String
  var identifier = "header-options"

  var body: some View {
    Menu {
      ForEach(actions) { action in
        Button(action.title, systemImage: action.systemImage, action: action.perform)
          .disabled(action.disabled)
      }
    } label: {
      Image(systemName: "ellipsis").frame(width: 44, height: 44)
    }
    .buttonStyle(.plain)
    .foregroundStyle(MargaretTheme.ink)
    .accessibilityLabel(label)
    .accessibilityIdentifier(identifier)
  }
}

struct MargaretHeader: View {
  @ScaledMetric(relativeTo: .body) private var activitySize = 24
  let title: String
  var wordmark = false
  var back: (() -> Void)?
  var close: (() -> Void)?
  var closeLabel = "Close"
  var account: (() -> Void)?
  var actions: [MargaretHeaderAction] = []
  var actionsLabel = "More options"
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
        .frame(width: activitySize, height: activitySize)
      }
      if let close {
        Button(action: close) { Image(systemName: "xmark").frame(width: 44, height: 44) }
          .accessibilityLabel(closeLabel)
      }
      if let account {
        Button(action: account) {
          Image(systemName: "gearshape").frame(width: 44, height: 44)
        }
        .accessibilityLabel("Settings")
      }
      if !actions.isEmpty {
        MargaretOptionsMenu(actions: actions, label: actionsLabel)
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
  var contentPadding: CGFloat = 16
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.subheadline.weight(.medium))
      content
        .font(.body)
        .padding(contentPadding)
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
  var actionTitle: String?
  var action: (() -> Void)?
  var actionDisabled = false
  var menuActions: [MargaretHeaderAction] = []
  var menuLabel = "More options"
  var menuIdentifier = "section-options"
  @ViewBuilder var content: Content
  @Environment(\.dynamicTypeSize) private var typeSize
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      if let actionTitle, let action {
        if typeSize.isAccessibilitySize {
          VStack(alignment: .leading, spacing: 0) {
            sectionHeading
            sectionAction(actionTitle, action: action)
          }
        } else {
          HStack(spacing: 16) {
            heading
            Spacer(minLength: 0)
            sectionAction(actionTitle, action: action)
            optionsMenu
          }
        }
      } else {
        sectionHeading
      }
      content
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var heading: some View {
    Text(title).font(.headline).accessibilityAddTraits(.isHeader)
  }

  @ViewBuilder private var sectionHeading: some View {
    if menuActions.isEmpty {
      heading
    } else {
      HStack(spacing: 16) {
        heading
        Spacer(minLength: 0)
        optionsMenu
      }
    }
  }

  @ViewBuilder private var optionsMenu: some View {
    if !menuActions.isEmpty {
      MargaretOptionsMenu(actions: menuActions, label: menuLabel, identifier: menuIdentifier)
    }
  }

  private func sectionAction(_ title: String, action: @escaping () -> Void) -> some View {
    Button(title, systemImage: "plus", action: action)
      .buttonStyle(MargaretButtonStyle(primary: false, compact: true))
      .disabled(actionDisabled)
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
