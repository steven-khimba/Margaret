import Foundation
import Observation

@MainActor @Observable final class MargaretStore {
    var jobs: [Job] = []
    var error: String?
    var loading = false
    let session: AuthSession
    init(session: AuthSession) { self.session = session }
    var modeDescription: String { "Email integrations, accounting and live voice are not connected." }
    private struct Workspace: Decodable { let jobs: [Job] }
    private struct JobDetail: Decodable { let notes: [SiteNote] }
    func refresh() async {
        loading = true; error = nil
        defer { loading = false }
        do {
            let workspace: Workspace = try await session.request("api/bootstrap")
            jobs = workspace.jobs
        } catch { self.error = error.localizedDescription }
    }
    func createEnquiry(customer: String, title: String, site: String) async throws {
        let _: Job = try await session.request("api/jobs", method: "POST", body: ["customer": customer, "title": title, "site": site, "trade": "painting"])
    }
    func notes(jobID: String) async throws -> [SiteNote] {
        let detail: JobDetail = try await session.request("api/jobs/" + jobID)
        return detail.notes
    }
    func saveNote(jobID: String, text: String) async throws {
        let _: SiteNote = try await session.request("api/jobs/" + jobID + "/notes", method: "POST", body: ["text": text])
    }
}
