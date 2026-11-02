import SwiftUI

/// Forecast data belongs to the job's backdrop, with no separate forecast row or section.
struct JobWeatherView: View {
  let job: Job
  let store: JobWeatherStore
  var compact = false
  var visibleHeight: CGFloat?
  @Environment(\.scenePhase) private var phase
  private struct Request: Equatable {
    let key: JobWeatherKey
    let active: Bool
    let revision: Int
  }
  private var key: JobWeatherKey { JobWeatherKey(job) }
  private var eligible: Bool {
    job.plannedDate != nil && !job.site.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
  var body: some View {
    GeometryReader { geometry in
      if eligible {
        if let report = store.reports[key] {
          sky(report, size: geometry.size)
        } else {
          MargaretTheme.surface
          Image(systemName: store.loading.contains(key) ? "ellipsis" : "questionmark.circle")
            .font(.title2).foregroundStyle(MargaretTheme.muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(16)
        }
      }
    }
    .clipped()
    .allowsHitTesting(false)
    .accessibilityHidden(true)
    .task(id: Request(key: key, active: phase == .active, revision: store.revision)) {
      if phase == .active && eligible { await store.refresh(job) }
    }
  }
  private func sky(_ report: WeatherReport, size: CGSize) -> some View {
    ZStack(alignment: .topTrailing) {
      JobWeatherArtworkView(job: job, report: report, store: store, size: size)
      if job.plannedEnd == nil {
        Image(systemName: "clock.badge.questionmark")
          .font(.caption).foregroundStyle(MargaretTheme.muted)
          .padding(10)
          .frame(width: size.width, height: visibleHeight ?? size.height, alignment: .bottomTrailing)
      } else if !report.complete {
        Image(systemName: "questionmark.circle")
          .font(.title3).foregroundStyle(MargaretTheme.muted)
          .padding(12)
          .frame(width: size.width, height: visibleHeight ?? size.height, alignment: .bottomTrailing)
      }
    }
  }
}

struct ForecastAttribution: View {
  @Environment(\.dynamicTypeSize) private var typeSize
  var body: some View {
    Group {
      if typeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 8) { links }
      } else {
        HStack { links }
      }
    }.font(.caption).foregroundStyle(MargaretTheme.muted)
      .multilineTextAlignment(.leading)
  }
  private var links: some View {
    Group {
      if let url = URL(string: "https://www.met.no/") {
        Link("MET Norway · CC BY 4.0", destination: url)
      }
      if let url = URL(string: "https://meteocons.com") { Link("Meteocons", destination: url) }
    }
  }
}

extension JobWeatherStore {
  func accessibilitySummary(for job: Job) -> String {
    let key = JobWeatherKey(job)
    if let report = reports[key] { return report.accessibilitySummary(for: job) }
    if loading.contains(key) { return "Checking the forecast." }
    return errors[key] ?? ""
  }
}
