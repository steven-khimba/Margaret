import Foundation
import Observation

struct JobArchiveSubmission: Codable, Equatable {
  let operation: String
  let customerId: String
  let contextVersion: Int
  let version: Int
  let archived: Bool
}

@MainActor @Observable final class JobArchiveModel {
  let api: DocumentAPI
  var busy = false
  var error: String?
  var blocked = false
  private(set) var pending: JobArchiveSubmission?
  private var jobID: String?
  init(api: DocumentAPI) { self.api = api }

  func targetArchived(for job: Job) -> Bool { pending?.archived ?? !job.isArchived }

  func save(job: Job) async -> Job? {
    guard !busy, !blocked else { return nil }
    guard let customerID = job.customerID, let contextVersion = job.contextVersion,
      let version = job.version, version > 0, version < Int.max,
      jobID == nil || jobID == job.id
    else {
      error = "Go back and refresh your jobs before trying again."
      blocked = true
      return nil
    }
    let input =
      pending
      ?? JobArchiveSubmission(
        operation: UUID().uuidString.lowercased(), customerId: customerID,
        contextVersion: contextVersion, version: version, archived: !job.isArchived)
    pending = input
    jobID = job.id
    busy = true
    error = nil
    defer { busy = false }
    do {
      let saved: Job = try await api.request(
        "api/jobs/" + job.id + "/archive", method: "POST", body: input)
      guard saved.id == job.id, saved.customerID == input.customerId,
        saved.contextVersion == input.contextVersion, saved.version == input.version + 1,
        saved.isArchived == input.archived
      else { throw SessionError.request }
      pending = nil
      return saved
    } catch is CancellationError {} catch let failure as DocumentServiceFailure
      where [400, 403, 404, 409].contains(failure.status) {
      blocked = true
      error =
        "This job changed or is unavailable. Go back and refresh your jobs before trying again."
    } catch {
      self.error =
        "Couldn’t confirm the change. Try again to retry safely, or go back and refresh your jobs."
    }
    return nil
  }
}

@MainActor @Observable final class ArchivedJobsModel {
  let api: DocumentAPI
  var busy = false
  var error: String?
  init(api: DocumentAPI) { self.api = api }
  func load(into store: MargaretStore) async {
    guard !busy else { return }
    busy = true
    error = nil
    defer { busy = false }
    let revision = store.archiveRevision
    do {
      let jobs: [Job] = try await api.request(
        "api/jobs", query: [URLQueryItem(name: "archived", value: "true")])
      guard jobs.allSatisfy(\.isArchived) else { throw SessionError.request }
      guard revision == store.archiveRevision else { return }
      store.archivedJobs = jobs
    } catch is CancellationError {} catch {
      self.error = "Couldn’t load archived jobs. Check your connection and try again."
    }
  }
}

extension MargaretStore {
  func applyArchiveChange(_ saved: Job) {
    if let current = (jobs + archivedJobs).first(where: { $0.id == saved.id }),
      current.customerID != saved.customerID || current.contextVersion != saved.contextVersion
        || (current.version ?? 0) > (saved.version ?? 0) {
      return
    }
    jobs.removeAll { $0.id == saved.id }
    archiveRevision += 1
    archivedJobs.removeAll { $0.id == saved.id }
    if saved.isArchived { archivedJobs.insert(saved, at: 0) } else { jobs.insert(saved, at: 0) }
    weather.invalidate(jobID: saved.id)
  }
}
