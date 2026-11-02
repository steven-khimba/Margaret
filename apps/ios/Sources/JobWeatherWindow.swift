import Foundation

extension WeatherLookup {
  /// Walk every provider period, rather than sampling morning/noon/evening and missing showers.
  func window(for job: Job) async throws -> WeatherReport {
    guard let start = job.plannedDate else { throw ForecastError.missing }
    let end = job.plannedEnd
    if let end, end <= now() { throw ForecastError.past }
    let requested = end == nil ? start : max(start, now())
    var report = try await get(address: job.site, at: requested, zone: job.zone)
    guard let end else { return report }
    let place = WeatherPlace(
      address: report.location, latitude: report.forecast.latitude,
      longitude: report.forecast.longitude)
    var cursor = JobDate.parse(report.forecast.periodEnd) ?? requested
    // A work window is at most 24 hours, with one extra partial opening hour.
    while cursor < end && report.periods.count < 25 {
      do {
        try Task.checkCancellation()
        let next = try await forecast(at: cursor, zone: job.zone, place: place)
        guard let nextEnd = JobDate.parse(next.periodEnd), nextEnd > cursor else {
          throw ForecastError.unavailable
        }
        report.following.append(next)
        cursor = nextEnd
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        // Retain a known rainy period even if a later period is unavailable.
        report.complete = false
        return report
      }
    }
    report.complete = cursor >= end
    return report
  }
}

struct JobWeatherScene: Equatable {
  enum Sky { case clear, cloud, wet, snow, night, unknown }
  let sky: Sky
  let asset: String?
  let precipitation: Bool
  init(_ forecast: JobForecast) {
    let code = forecast.symbol.components(separatedBy: "_").first ?? ""
    let night = forecast.symbol.hasSuffix("_night")
    precipitation =
      forecast.hasPrecipitationChance == true || (forecast.precipitationChance ?? 0) > 0
      || (forecast.precipitationMm ?? 0) > 0
      || code.contains("rain") || code.contains("sleet") || code.contains("snow")
      || code.contains("thunder")
    if code.contains("thunder") {
      sky = .wet
      asset = "thunderstorms-rain"
    } else if code.contains("snow") || code.contains("sleet") {
      sky = .snow
      asset = code.contains("sleet") ? "sleet" : "snow"
    } else if precipitation {
      sky = .wet
      asset =
        ["clearsky", "fair", "partlycloudy"].contains(code)
        ? (night ? "partly-cloudy-night-rain" : "partly-cloudy-day-rain") : "rain"
    } else {
      switch code {
      case "clearsky", "fair":
        sky = night ? .night : .clear
        asset = night ? "clear-night" : "clear-day"
      case "partlycloudy":
        sky = night ? .night : .clear
        asset = night ? "partly-cloudy-night" : "partly-cloudy-day"
      case "cloudy":
        sky = .cloud
        asset = "overcast"
      case "fog":
        sky = .cloud
        asset = "fog"
      default:
        sky = .unknown
        asset = nil
      }
    }
  }
}

struct JobWeatherSpan: Identifiable {
  let id: Int
  let scene: JobWeatherScene
  var fraction: Double
}

extension WeatherReport {
  func spans(for job: Job) -> [JobWeatherSpan] {
    let requested = JobDate.parse(forecast.requestedAt) ?? .distantPast
    let start = max(job.plannedDate ?? requested, requested)
    let end = job.plannedEnd ?? JobDate.parse(forecast.periodEnd) ?? start
    let duration = max(1, end.timeIntervalSince(start))
    var spans: [JobWeatherSpan] = []
    for item in periods {
      guard let from = JobDate.parse(item.periodStart), let until = JobDate.parse(item.periodEnd)
      else { continue }
      let fraction = max(0, min(end, until).timeIntervalSince(max(start, from))) / duration
      guard fraction > 0 else { continue }
      let scene = JobWeatherScene(item)
      if let last = spans.last, last.scene == scene {
        spans[spans.count - 1].fraction += fraction
      } else {
        spans.append(JobWeatherSpan(id: spans.count, scene: scene, fraction: fraction))
      }
    }
    return spans
  }
  func accessibilitySummary(for job: Job) -> String {
    let inProgress =
      (JobDate.parse(forecast.requestedAt) ?? .distantPast) > (job.plannedDate ?? .distantFuture)
    let scope =
      job.plannedEnd == nil
      ? "Forecast at the planned start. Duration not set."
      : inProgress ? "Forecast for the remaining job." : "Forecast through the job."
    let details = periods.map { item in
      let start =
        JobDate.parse(item.periodStart).map { JobDate.label($0, zone: job.zone) }
        ?? item.periodStart
      return start + ": " + item.summary
        + (item.precipitationChance == nil ? ". Precipitation probability unavailable." : "")
    }.joined(separator: " ")
    return scope + " " + details
      + (complete ? "" : " Forecast incomplete; later conditions are unknown.")
  }
}
