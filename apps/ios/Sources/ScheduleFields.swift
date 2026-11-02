import SwiftUI

struct ScheduleFields: View {
  @Binding var planned: Bool
  @Binding var date: Date
  @Binding var durationMinutes: Int?
  var zone = "Europe/Dublin"
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Toggle("Add a planned date and time", isOn: $planned)
        .accessibilityIdentifier("job-planned-toggle")
      if planned {
        MargaretField(title: "Date") {
          DatePicker("Date", selection: $date, displayedComponents: .date)
            .datePickerStyle(.compact).labelsHidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("job-planned-date")
        }
        MargaretField(title: "Time") {
          DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
            .datePickerStyle(.compact).labelsHidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("job-planned-time")
        }
        MargaretField(title: "Duration") {
          MargaretChoice(
            title: "Duration",
            value: durationMinutes.map { minutes in
              minutes.isMultiple(of: 60)
                ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(minutes % 60) min"
            } ?? "Not set"
          ) {
            Button("Not set") { durationMinutes = nil }
            ForEach(1...24, id: \.self) { hours in
              Button("\(hours) hr") { durationMinutes = hours * 60 }
            }
          }.accessibilityIdentifier("job-duration")
        }
        Text("Time zone: " + zone).font(.footnote).foregroundStyle(MargaretTheme.muted)
        Text("An internal plan. This doesn’t book an appointment or notify the customer.")
          .font(.footnote).foregroundStyle(MargaretTheme.muted)
      }
    }
    .environment(\.timeZone, TimeZone(identifier: zone) ?? .gmt)
    .tint(MargaretTheme.ink)
  }
}
struct JobScheduleView: View {
  let store: MargaretStore
  let job: Job
  @Environment(\.dismiss) private var dismiss
  @State private var snapshot: Job?
  @State private var planned = false
  @State private var date = Date()
  @State private var durationMinutes: Int?
  @State private var error: String?
  @State private var saving = false
  @State private var loading = true
  private var canEdit: Bool {
    store.session.businesses.first { $0.id == store.session.businessID }?.role != "crew"
  }
  private var changed: Bool {
    guard let snapshot else { return false }
    return planned != (snapshot.plannedDate != nil)
      || (planned && durationMinutes != snapshot.durationMinutes)
      || (planned && JobDate.string(date) != snapshot.plannedDate.map { JobDate.string($0) })
  }
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Planned time", close: { dismiss() }, disabled: saving, busy: loading)
      MargaretPage {
        Text(snapshot?.customer ?? job.customer).font(.title2.weight(.semibold))
        Text(snapshot?.title ?? job.title).foregroundStyle(MargaretTheme.muted)
        if let snapshot {
          if canEdit {
            ScheduleFields(
              planned: $planned, date: $date, durationMinutes: $durationMinutes, zone: snapshot.zone
            ).disabled(saving)
          } else {
            Text(
              snapshot.plannedLabel
                ?? "No planned time yet.")
          }
        }
        if let error {
          MargaretFeedback(text: error)
          Button("Reload planned time") { Task { await load() } }
            .buttonStyle(MargaretButtonStyle(primary: false, outlined: true)).disabled(
              saving || loading)
        }
      }
      if canEdit {
        MargaretBottomAction {
          Button {
            Task { await save() }
          } label: {
            MargaretActionLabel(title: "Save planned time", busy: saving)
          }
          .disabled(!changed || saving || loading)
        }
      }
    }
    .background(MargaretTheme.ground).foregroundStyle(MargaretTheme.ink)
    .interactiveDismissDisabled(saving)
    .task { await load() }
  }
  private func load() async {
    loading = true
    error = nil
    defer { loading = false }
    do {
      let saved: Job = try await store.session.request(
        "api/jobs/" + job.id, query: LearningSelection.job(job).query)
      try Task.checkCancellation()
      guard saved.customerID == job.customerID && saved.contextVersion == job.contextVersion else {
        throw PilotError.jobUnavailable
      }
      snapshot = saved
      planned = saved.plannedDate != nil
      date = saved.plannedDate ?? Date()
      durationMinutes = saved.durationMinutes
    } catch is CancellationError {} catch {
      snapshot = nil
      self.error = "The planned time couldn’t be loaded. Reopen this job if its customer changed."
    }
  }
  private func save() async {
    guard let snapshot else { return }
    saving = true
    defer { saving = false }
    do {
      try await store.saveSchedule(
        job: snapshot, date: planned ? date : nil, durationMinutes: durationMinutes)
      dismiss()
    } catch is CancellationError {} catch {
      self.error = "The save couldn’t be confirmed. Reload the planned time before trying again."
    }
  }
}
