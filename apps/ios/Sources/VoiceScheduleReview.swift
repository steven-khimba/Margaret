import SwiftUI

struct VoiceScheduleReview: View {
  @Bindable var coordinator: VoiceScheduleCoordinator
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Planned time", close: { coordinator.cancel() },
        disabled: coordinator.saving, busy: coordinator.loading)
      MargaretPage {
        if let job = coordinator.selected {
          Text(job.customer).font(.title2.weight(.semibold))
          Text(job.title).foregroundStyle(MargaretTheme.muted)
          ScheduleFields(planned: $coordinator.planned, date: $coordinator.date,
            durationMinutes: $coordinator.durationMinutes, zone: coordinator.zone)
            .disabled(coordinator.attempted)
        } else if !coordinator.loading {
          MargaretSection(title: "Choose a job") {
            ForEach(coordinator.jobs) { job in
              Button { Task { await coordinator.choose(job) } } label: {
                VStack(alignment: .leading, spacing: 8) {
                  Text(job.title).font(.headline)
                  Text(job.customer).foregroundStyle(MargaretTheme.muted)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
              }.buttonStyle(.plain)
            }
            if coordinator.jobs.isEmpty { Text("No matching jobs are available.").foregroundStyle(MargaretTheme.muted) }
          }
        }
        if let error = coordinator.error { MargaretFeedback(text: error) }
      }
      MargaretBottomAction {
        Button { Task { await coordinator.save() } } label: {
          MargaretActionLabel(title: "Save planned time", busy: coordinator.saving)
        }.disabled(!coordinator.canSave)
      }
    }
    .background(MargaretTheme.ground).foregroundStyle(MargaretTheme.ink)
    .interactiveDismissDisabled()
    .task { await coordinator.load() }
  }
}
