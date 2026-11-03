import Observation
import SwiftUI

enum AddressFocus { case customer, title, eircode, address }

@MainActor @Observable final class AddressLookupState {
  private(set) var busy = false
  private(set) var feedback: String?
  private(set) var found = false
  private var task: Task<Void, Never>?
  private var generation = 0

  func cancel() {
    generation += 1
    task?.cancel()
    task = nil
    busy = false
    found = false
    feedback = nil
  }
  func start(code: String, resolver: EircodeLookup, apply: @escaping (AddressMatch) -> Void) {
    cancel()
    let request = generation
    busy = true
    task = Task {
      do {
        let match = try await resolver.resolve(code)
        guard !Task.isCancelled, generation == request else { return }
        busy = false
        found = true
        feedback = "Address found. Check before saving."
        apply(match)
      } catch is CancellationError {} catch {
        guard !Task.isCancelled, generation == request else { return }
        busy = false
        feedback =
          (error as? AddressLookupError)?.localizedDescription
          ?? AddressLookupError.unavailable.localizedDescription
      }
    }
  }
}

struct AddressFields: View {
  @Binding var site: String
  let identity: String
  var focus: FocusState<AddressFocus?>.Binding
  var resolver = EircodeLookup()
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var eircode = ""
  let lookup: AddressLookupState
  var saving = false
  var canSave = false
  var save: (() -> Void)?

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      MargaretField(title: "Eircode") {
        if typeSize.isAccessibilitySize {
          VStack(alignment: .leading, spacing: 8) {
            codeField
            lookupButton
          }
        } else {
          HStack(spacing: 12) {
            codeField
            lookupButton
          }
        }
      }
      .id("eircode-field")
      if let feedback = lookup.feedback { MargaretFeedback(text: feedback, success: lookup.found) }
      MargaretField(title: "Address") {
        if typeSize.isAccessibilitySize {
          VStack(alignment: .leading, spacing: 8) {
            addressField
            saveButton
          }
        } else {
          HStack(alignment: .top, spacing: 12) {
            addressField
            saveButton
          }
        }
      }
      .id("full-address")
      AddressMapsLink(address: site)
    }
    .onAppear { eircode = Eircode.find(in: site) ?? "" }
    .onChange(of: site) { _, value in eircode = Eircode.find(in: value) ?? "" }
    .onChange(of: identity) { _, _ in
      lookup.cancel()
      eircode = Eircode.find(in: site) ?? ""
    }
    .onDisappear { lookup.cancel() }
  }

  private var addressField: some View {
    TextField(
      "Street, town, county",
      text: Binding(
        get: { site },
        set: {
          lookup.cancel()
          site = $0
          eircode = Eircode.find(in: $0) ?? ""
        }), axis: .vertical
    )
    .textContentType(.fullStreetAddress)
    .lineLimit(focus.wrappedValue == .address ? 1...2 : 3...6)
    .accessibilityLabel("Site address (optional)")
    .focused(focus, equals: .address)
  }

  @ViewBuilder private var saveButton: some View {
    if let save {
      Button(action: save) {
        MargaretActionLabel(title: "Save", busy: saving)
      }
      .buttonStyle(MargaretButtonStyle(primary: false, compact: true))
      .fixedSize(horizontal: true, vertical: false)
      .accessibilityLabel(saving ? "Saving address" : "Save address")
      .disabled(!canSave || saving || lookup.busy)
    }
  }

  private var codeField: some View {
    TextField(
      "D02 XR20",
      text: Binding(
        get: { eircode },
        set: {
          eircode = $0
          lookup.cancel()
        })
    )
    .textInputAutocapitalization(.characters).autocorrectionDisabled()
    .textContentType(.postalCode).accessibilityLabel("Eircode")
    .focused(focus, equals: .eircode)
  }

  private var lookupButton: some View {
    Button {
      focus.wrappedValue = nil
      lookup.start(code: eircode, resolver: resolver) { match in site = match.address }
    } label: {
      MargaretActionLabel(title: "Find", busy: lookup.busy, activityLabel: "Looking up address")
    }
    .buttonStyle(MargaretButtonStyle(primary: false, compact: true))
    .fixedSize(horizontal: true, vertical: false)
    .accessibilityLabel(lookup.busy ? "Looking up address" : "Look up address")
    .disabled(lookup.busy || eircode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
  }

}

struct AddressMapsLink: View {
  let address: String
  var body: some View {
    if let url = Eircode.mapsURL(address: address) {
      Link(destination: url) { Label("Open in Maps", systemImage: "map") }
        .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
        .accessibilityHint("Opens driving directions to this address in Apple Maps")
    }
  }
}

/// Keep the active address field above the keyboard and the page's bottom action.
struct AddressPage<Content: View>: View {
  let focus: AddressFocus?
  let address: String
  private struct Revision: Equatable {
    let focus: AddressFocus?
    let address: String
  }
  let dismissKeyboard: () -> Void
  @ViewBuilder let content: Content
  var body: some View {
    ScrollViewReader { proxy in
      MargaretPage(keyboardActive: focus != nil, dismissKeyboard: dismissKeyboard) { content }
        .task(id: Revision(focus: focus, address: address)) {
          guard focus == .address || focus == .eircode else { return }
          do {
            try await Task.sleep(for: .milliseconds(350))
            try Task.checkCancellation()
            withAnimation {
              proxy.scrollTo(focus == .address ? "full-address" : "eircode-field", anchor: .bottom)
            }
          } catch {}
        }
    }
  }
}
