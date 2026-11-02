import Foundation
import Observation

@MainActor @Observable final class CustomerDetails {
  private(set) var customer: CustomerRecord?
  private(set) var loading = false
  private(set) var saving = false
  private(set) var requiresReload = false
  var error: String?
  let workspace: MargaretStore
  let job: Job
  private let business: String?
  private let user: String?
  private var revision = 0
  init(workspace: MargaretStore, job: Job) {
    self.workspace = workspace
    self.job = job
    business = workspace.session.businessID
    user = workspace.session.user?.id
  }
  private var role: String? { workspace.session.businesses.first(where: { $0.id == business })?.role }
  var isOwner: Bool { role == "owner" }
  var canEdit: Bool { ["owner", "admin"].contains(role ?? "") && customer?.version != nil }
  private func checkContext() throws {
    try Task.checkCancellation()
    let current = workspace.jobs.first(where: { $0.id == job.id }) ?? job
    guard workspace.session.businessID == business, workspace.session.user?.id == user else {
      throw CancellationError()
    }
    guard current.customerID == job.customerID, current.contextVersion == job.contextVersion,
      job.customerID != nil else { throw PilotError.jobUnavailable }
  }
  private func checkJob() async throws {
    try checkContext()
    let current: Job = try await workspace.session.request(
      "api/jobs/" + job.id, query: LearningSelection.job(job).query)
    try checkContext()
    guard current.customerID == job.customerID, current.contextVersion == job.contextVersion else {
      throw PilotError.jobUnavailable
    }
  }
  func load() async {
    guard !saving else { return }
    revision += 1
    let request = revision
    loading = true
    error = nil
    defer { if revision == request { loading = false } }
    do {
      try await checkJob()
      guard let id = job.customerID else { throw PilotError.jobUnavailable }
      let loaded: CustomerRecord = try await workspace.session.request("api/customers/" + id)
      try checkContext()
      guard request == revision else { return }
      guard loaded.id == id else { throw PilotError.jobUnavailable }
      customer = loaded
      requiresReload = false
    } catch is CancellationError {} catch {
      guard request == revision else { return }
      customer = nil
      self.error = "The customer details couldn’t be loaded. Reopen the job if its customer has changed."
    }
  }
  func save(_ input: CustomerDraft) async -> Bool {
    guard !saving, !loading, !requiresReload, canEdit, let customer else { return false }
    var input = input
    input.name = input.name.trimmingCharacters(in: .whitespacesAndNewlines)
    input.email = input.email.trimmingCharacters(in: .whitespacesAndNewlines)
    input.phone = input.phone.trimmingCharacters(in: .whitespacesAndNewlines)
    input.site = input.site.trimmingCharacters(in: .whitespacesAndNewlines)
    if let validation = input.validation { error = validation; return false }
    guard input.version == customer.version else { return false }
    saving = true
    error = nil
    defer { saving = false }
    do {
      try await checkJob()
      let saved: CustomerRecord = try await workspace.session.request(
        "api/customers/" + customer.id, method: "PATCH", body: input)
      try checkContext()
      guard saved.id == customer.id, saved.version == input.version + 1 else {
        throw PilotError.jobUnavailable
      }
      self.customer = saved
      await workspace.refresh()
      try checkContext()
      return true
    } catch is CancellationError { return false } catch {
      requiresReload = true
      self.error = "The save couldn’t be confirmed. Reload the saved details before editing again."
      return false
    }
  }
}
