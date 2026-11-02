import SwiftUI

struct JobAddressView: View {
  let store: MargaretStore
  let job: Job
  @Environment(\.dismiss) private var dismiss
  @FocusState private var focused: AddressFocus?
  @State private var site = ""
  @State private var snapshot: Job?
  @State private var error: String?
  @State private var saving = false
  @State private var loading = true
  @State private var addressLookup = AddressLookupState()
  var resolver = EircodeLookup()
  private var canEdit: Bool {
    store.session.businesses.first { $0.id == store.session.businessID }?.role != "crew"
  }
  private var changed: Bool { site != snapshot?.site }

  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Job address", close: { dismiss() }, disabled: saving, busy: loading)
      AddressPage(focus: focused, address: site, dismissKeyboard: dismissKeyboard) {
        Text(snapshot?.customer ?? job.customer).font(.title2.weight(.semibold))
        Text(snapshot?.title ?? job.title).foregroundStyle(MargaretTheme.muted)
        if let snapshot {
          if canEdit {
            AddressFields(
              site: $site, identity: snapshot.id + "|" + (snapshot.customerID ?? ""),
              focus: $focused, resolver: resolver, lookup: addressLookup
            )
            .disabled(saving || loading)
            Text("Saved to this job only. Other jobs keep their own address.")
              .font(.footnote).foregroundStyle(MargaretTheme.muted)
          } else {
            Text(site.isEmpty ? "No address saved yet." : site).textSelection(.enabled)
            AddressMapsLink(address: site)
          }
        }
        if let error {
          MargaretFeedback(text: error)
          Button("Reload saved address") { Task { await load() } }
            .buttonStyle(MargaretButtonStyle(primary: false, outlined: true)).disabled(
              saving || loading)
        }
      }
      if canEdit && focused == nil {
        MargaretBottomAction {
          Button {
            Task { await save() }
          } label: {
            MargaretActionLabel(title: "Save address", busy: saving)
          }
          .disabled(
            snapshot == nil || !changed || saving || site.count > 500 || addressLookup.busy
              || loading)
        }
      }
    }
    .background(MargaretTheme.ground).foregroundStyle(MargaretTheme.ink)
    .interactiveDismissDisabled(saving)
    .task { await load() }
  }
  private func dismissKeyboard() { focused = nil }
  private func load() async {
    addressLookup.cancel()
    loading = true
    error = nil
    defer { loading = false }
    do {
      let loaded: Job = try await store.session.request(
        "api/jobs/" + job.id, query: LearningSelection.job(job).query)
      try Task.checkCancellation()
      guard loaded.customerID == job.customerID, loaded.contextVersion == job.contextVersion else {
        throw PilotError.jobUnavailable
      }
      snapshot = loaded
      site = loaded.site
    } catch is CancellationError {} catch {
      snapshot = nil
      self.error = "The address couldn’t be loaded. Reopen this job if its customer has changed."
    }
  }
  private func save() async {
    guard let snapshot else { return }
    saving = true
    focused = nil
    defer { saving = false }
    do {
      try await store.saveAddress(job: snapshot, site: site)
      dismiss()
    } catch is CancellationError {} catch {
      self.error = "The save couldn’t be confirmed. Reload the saved address before trying again."
    }
  }
}
