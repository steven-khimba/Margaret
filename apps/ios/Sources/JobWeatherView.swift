import SwiftUI

struct JobWeatherView: View {
  let job: Job
  let store: JobWeatherStore
  var compact = false
  @State var expanded = false
  @Environment(\.scenePhase) private var phase
  private struct Request: Equatable {
    let key: JobWeatherKey
    let active: Bool
    let revision: Int
  }
  private var key: JobWeatherKey { JobWeatherKey(job) }
  var body: some View {
    if job.plannedDate != nil && !job.site.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        if let report = store.reports[key] {
          HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: report.forecast.icon).accessibilityHidden(true)
            if compact {
              Text("\(Int(report.forecast.temperatureC.rounded()))°")
            } else {
              Text(report.forecast.summary)
            }
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("Forecast: " + report.forecast.summary)
          if !compact {
            DisclosureGroup("Forecast details", isExpanded: $expanded) {
              VStack(alignment: .leading, spacing: 8) {
                Text("Wind \(Int(report.forecast.windKmh.rounded())) km/h")
                if let start = JobDate.parse(report.forecast.periodStart),
                  let end = JobDate.parse(report.forecast.periodEnd) {
                  Text(
                    "Forecast period: " + JobDate.label(start, zone: job.zone) + " – " + time(end))
                }
                Text("Near " + report.location.replacingOccurrences(of: "\n", with: ", "))
                if let updated = JobDate.parse(report.forecast.updatedAt) {
                  Text("Updated " + JobDate.label(updated, zone: job.zone))
                }
                Text("Forecasts can change. Check again before outdoor work.")
              }.padding(.top, 8)
            }
            ForecastAttribution()

          }
        } else if store.loading.contains(key) {
          HStack(spacing: 10) {
            ProgressView()
            if !compact { Text("Checking the forecast…") }
          }
          .accessibilityLabel("Checking the forecast")
        } else if let error = store.errors[key] {
          Label(compact ? "Forecast unavailable" : error, systemImage: "questionmark.circle")
        }
      }
      .font(compact ? .footnote : .callout)
      .foregroundStyle(MargaretTheme.muted)
      .task(id: Request(key: key, active: phase == .active, revision: store.revision)) {
        if phase == .active { await store.refresh(job) }
      }
    }
  }
  private func time(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.timeStyle = .short
    formatter.timeZone = TimeZone(identifier: job.zone)
    return formatter.string(from: date)
  }
}

struct ForecastAttribution: View {
  var body: some View {
    if let url = URL(string: "https://creativecommons.org/licenses/by/4.0/") {
      Link("Weather: MET Norway · CC BY 4.0", destination: url)
        .font(.footnote).foregroundStyle(MargaretTheme.muted)
    }
  }
}
