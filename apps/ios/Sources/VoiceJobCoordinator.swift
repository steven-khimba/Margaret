import Foundation
import Observation

/// Owns confirmation state separately from the audio lifecycle.
@MainActor @Observable final class VoiceJobCoordinator {
  private(set) var proposal: VoiceJobProposal?
  private(set) var saving = false
  private(set) var error: String?
  private var attempted = false
  private var seen: Set<String> = []
  private let api: VoiceAPI
  private let transport: any VoiceTransport
  init(api: VoiceAPI, transport: any VoiceTransport) {
    self.api = api
    self.transport = transport
  }
  func receive(_ job: VoiceJobProposal) {
    guard !seen.contains(job.id) else { return }
    seen.insert(job.id)
    guard proposal == nil else {
      reply(job.id, status: "busy_reviewing_another_job")
      return
    }
    attempted = false
    error = nil
    proposal = job
  }
  func save() async {
    guard let job = proposal, !saving else { return }
    saving = true
    attempted = true
    error = nil
    defer { saving = false }
    do {
      let saved = try await api.saveJob(job)
      // Report success only after a committed server reply. Retry retains the same operation.
      reply(job.id, status: "saved", jobID: saved.id)
      proposal = nil
    } catch {
      self.error =
        "The save couldn’t be confirmed. Try Save job again safely, or check your jobs after the call."
    }
  }
  func cancel() {
    guard let job = proposal, !saving else { return }
    reply(job.id, status: attempted ? "save_outcome_unknown_check_jobs" : "cancelled")
    proposal = nil
    error = nil
  }
  private func reply(_ callID: String, status: String, jobID: String? = nil) {
    do {
      try transport.toolResult(
        callID: callID, output: VoiceToolOutput(status: status, jobID: jobID))
    } catch { self.error = "The call couldn’t receive the result. Check your jobs after the call." }
  }
}
