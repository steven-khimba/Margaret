import SwiftUI

struct JobSummaryView: View {
  let job: Job
  let weather: JobWeatherStore
  @Binding var expanded: Bool
  var customer: () -> Void
  var address: () -> Void
  var schedule: () -> Void
  @ScaledMetric(relativeTo: .body) private var detailIconWidth: CGFloat = 22
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    jobSummary(expanded: expanded)
      .background {
        if !job.isArchived {
          GeometryReader { visible in
            jobSummary(expanded: true)
              .hidden().accessibilityHidden(true)
              .fixedSize(horizontal: false, vertical: true)
              .background {
                JobWeatherView(job: job, store: weather, visibleHeight: visible.size.height)
              }
          }
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: MargaretTheme.fieldRadius))
      .accessibilityElement(children: .contain)
      .disabled(job.isArchived)
  }

  private func jobSummary(expanded: Bool) -> some View {
    VStack(alignment: .leading, spacing: 18) {
      Text(job.title).font(.title.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(weather.accessibilitySummary(for: job))
        .padding(.horizontal, 16).padding(.top, 20).padding(.trailing, 36)
      jobDetails(expanded: expanded)
    }
  }

  private func jobDetails(expanded: Bool) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      detailRow(
        "Customer and address", icon: "person", identifier: "job-customer-disclosure",
        label: "Customer and address", chevron: expanded ? "chevron.up" : "chevron.down"
      ) { self.expanded.toggle() }
      .accessibilityValue(expanded ? "Expanded" : "Collapsed")
      .accessibilityHint(
        expanded ? "Hide customer and job address" : "Show customer and job address")
      if expanded {
        detailRow(
          job.customer, icon: "person", identifier: "job-customer",
          label: "Customer: \(job.customer)"
        ) { customer() }
        detailRow(
          job.site.isEmpty ? "Add an address or Eircode" : job.site,
          icon: "mappin.and.ellipse", identifier: "job-address",
          label:
            "Job address: \(job.site.isEmpty ? "Add an address or Eircode" : job.site)"
        ) { address() }
      }
      let plannedTime =
        job.plannedLabel
        ?? "Add a date and time"
      detailRow(
        plannedTime, icon: "calendar", identifier: "job-schedule",
        label: "Planned time: \(plannedTime)"
      ) { schedule() }
    }

    .accessibilityElement(children: .contain)
  }

  private func detailRow(
    _ value: String, icon: String, identifier: String, label: String,
    chevron: String = "chevron.right",
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(alignment: .firstTextBaseline, spacing: 14) {
        if !typeSize.isAccessibilitySize {
          Image(systemName: icon).foregroundStyle(MargaretTheme.muted)
            .frame(width: detailIconWidth).accessibilityHidden(true)
        }
        Text(value).frame(maxWidth: .infinity, alignment: .leading)
          .fixedSize(horizontal: false, vertical: true)
        Image(systemName: chevron).font(.callout)
          .foregroundStyle(MargaretTheme.muted).accessibilityHidden(true)
      }
      .padding(16)
      .frame(minHeight: MargaretTheme.controlHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(identifier)
    .accessibilityLabel(label)
  }
}
