import SwiftUI

struct WeatherArtworkQuery: Encodable, Hashable {
  struct Period: Encodable, Hashable {
    let periodStart: String
    let periodEnd: String
    let symbol: String
    let precipitationMm: Double?
    let precipitationChance: Int?
    let hasPrecipitationChance: Bool?
    init(_ forecast: JobForecast) {
      periodStart = forecast.periodStart
      periodEnd = forecast.periodEnd
      symbol = forecast.symbol
      precipitationMm = forecast.precipitationMm
      precipitationChance = forecast.precipitationChance
      hasPrecipitationChance = forecast.hasPrecipitationChance
    }
  }
  let width: Int
  let height: Int
  let appearance: String
  let startsAt: String
  let endsAt: String
  let periods: [Period]
  init(report: WeatherReport, job: Job, size: CGSize, dark: Bool) {
    width = 480
    height = max(96, min(960, Int((480 * size.height / max(1, size.width) / 16).rounded()) * 16))
    appearance = dark ? "dark" : "light"
    let requested = JobDate.parse(report.forecast.requestedAt) ?? .distantPast
    startsAt = JobDate.string(max(job.plannedDate ?? requested, requested))
    endsAt = job.plannedEnd.map(JobDate.string) ?? report.forecast.periodEnd
    periods = report.periods.map(Period.init)
  }
}
struct WeatherArtwork: Codable, Sendable {
  let version: Int
  let contentType: String
  let width: Int
  let height: Int
  let data: String
  func image(for query: WeatherArtworkQuery) throws -> UIImage {
    guard version == 1, contentType == "image/png", width == query.width, height == query.height,
      data.utf8.count <= 1_000_000, let bytes = Data(base64Encoded: data), bytes.count >= 24,
      Array(bytes.prefix(8)) == [137, 80, 78, 71, 13, 10, 26, 10]
    else { throw ForecastError.unavailable }
    let pngWidth = bytes[16..<20].reduce(0) { $0 * 256 + Int($1) }
    let pngHeight = bytes[20..<24].reduce(0) { $0 * 256 + Int($1) }
    guard pngWidth == width, pngHeight == height, let image = UIImage(data: bytes) else {
      throw ForecastError.unavailable
    }
    return image
  }
}

struct JobWeatherArtworkView: View {
  let job: Job
  let report: WeatherReport
  let store: JobWeatherStore
  let size: CGSize
  @Environment(\.colorScheme) private var colourScheme
  @Environment(\.scenePhase) private var phase
  @State private var rendered: Rendered?
  private struct Request: Equatable {
    let query: WeatherArtworkQuery
    let active: Bool
    let revision: Int
  }
  private struct Rendered {
    let query: WeatherArtworkQuery
    let image: UIImage
  }
  private var query: WeatherArtworkQuery {
    WeatherArtworkQuery(report: report, job: job, size: size, dark: colourScheme == .dark)
  }
  var body: some View {
    ZStack(alignment: .topTrailing) {
      MargaretTheme.surface
      if let rendered, rendered.query == query {
        Image(uiImage: rendered.image).resizable().interpolation(.high)
      } else if let rainy = report.periods.first(where: { JobWeatherScene($0).precipitation }),
        let asset = JobWeatherScene(rainy).asset {
        // Preserve the known rain cue if artwork is delayed or unavailable.
        Image("meteocons-" + asset).resizable().scaledToFit()
          .frame(width: 64, height: 64).opacity(0.85).padding(4)
      }
    }
    .task(id: Request(query: query, active: phase == .active, revision: store.revision)) {
      guard phase == .active else { return }
      let request = query
      do {
        let image = try await store.artwork(request)
        try Task.checkCancellation()
        rendered = Rendered(query: request, image: image)
      } catch is CancellationError {} catch {
        rendered = nil
      }
    }
  }
}
