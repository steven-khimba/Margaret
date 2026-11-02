import Contacts
import CoreLocation
import Foundation
import MapKit

enum Eircode {
  private static let pattern = #"\b(?:[AC-FHKNPRTV-Y][0-9]{2}|D6W)\s?[0-9AC-FHKNPRTV-Y]{4}\b"#
  static func normalize(_ text: String) -> String? {
    let compact = text.filter { !$0.isWhitespace }.uppercased()
    guard compact.count == 7,
      compact.range(
        of: "^(?:[AC-FHKNPRTV-Y][0-9]{2}|D6W)[0-9AC-FHKNPRTV-Y]{4}$", options: .regularExpression)
        != nil
    else { return nil }
    return String(compact.prefix(3)) + " " + compact.suffix(4)
  }
  static func find(in text: String) -> String? {
    let uppercase = text.uppercased()
    guard let range = uppercase.range(of: pattern, options: .regularExpression) else { return nil }
    return normalize(String(uppercase[range]))
  }
  static func mapsURL(address: String) -> URL? {
    let value = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty, value.count <= 500 else { return nil }
    var url = URLComponents()
    url.scheme = "https"
    url.host = "maps.apple.com"
    url.queryItems = [
      URLQueryItem(name: "daddr", value: value), URLQueryItem(name: "dirflg", value: "d")
    ]
    return url.url
  }
}

struct AddressMatch: Equatable, Sendable {
  let eircode: String
  let address: String
  var latitude: Double?
  var longitude: Double?
}
struct AddressCandidate: Sendable {
  let address: String
  let countryCode: String?
  var latitude: Double?
  var longitude: Double?
}
enum AddressLookupError: LocalizedError {
  case invalidCode, noMatch, unavailable
  var errorDescription: String? {
    switch self {
    case .invalidCode: "Check the Eircode. It should have seven letters and numbers, like D02 XR20."
    case .noMatch: "I couldn’t match that Eircode to a full address. Enter the address below."
    case .unavailable: "The address lookup couldn’t connect. Try again, or enter the address below."
    }
  }
}

@MainActor struct EircodeLookup {
  var fetch: (String) async throws -> [AddressCandidate] = appleCandidates
  func resolve(_ raw: String) async throws -> AddressMatch {
    guard let code = Eircode.normalize(raw) else { throw AddressLookupError.invalidCode }
    try Task.checkCancellation()
    let candidates = try await fetch(code)
    try Task.checkCancellation()
    let addresses = Set(
      candidates.compactMap { candidate -> String? in
        let text = candidate.address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard candidate.countryCode == "IE", text.count <= 500, Eircode.find(in: text) == code
        else { return nil }
        let parts = text.components(separatedBy: CharacterSet(charactersIn: "\n,"))
          .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
          .filter { !$0.isEmpty && Eircode.normalize($0) == nil && $0.lowercased() != "ireland" }
        guard parts.count >= 2 else { return nil }
        return text
      })
    guard addresses.count == 1, let address = addresses.first else {
      throw AddressLookupError.noMatch
    }
    let candidate = candidates.first {
      $0.address.trimmingCharacters(in: .whitespacesAndNewlines) == address
        && $0.countryCode == "IE"
    }
    return AddressMatch(
      eircode: code, address: address, latitude: candidate?.latitude,
      longitude: candidate?.longitude)
  }

  func weatherPlace(_ address: String) async throws -> WeatherPlace {
    if let code = Eircode.find(in: address) {
      let match = try await resolve(code)
      guard let latitude = match.latitude, let longitude = match.longitude else {
        throw ForecastError.location
      }
      return WeatherPlace(address: match.address, latitude: latitude, longitude: longitude)
    }
    let candidates = try await fetch(address)
    try Task.checkCancellation()
    let places = candidates.compactMap { candidate -> WeatherPlace? in
      guard candidate.countryCode != nil, !candidate.address.isEmpty,
        candidate.address.count <= 500, let lat = candidate.latitude,
        let lon = candidate.longitude,
        lat.isFinite, lon.isFinite, abs(lat) <= 90, abs(lon) <= 180
      else { return nil }
      return WeatherPlace(address: candidate.address, latitude: lat, longitude: lon)
    }
    guard let first = places.first, places.allSatisfy({ $0 == first }) else {
      throw ForecastError.location
    }
    return first
  }

  private static func appleCandidates(_ code: String) async throws -> [AddressCandidate] {
    if #available(iOS 26, *) {
      guard
        let request = MKGeocodingRequest(
          addressString: Eircode.normalize(code) != nil ? code + ", Ireland" : code)
      else {
        throw AddressLookupError.unavailable
      }
      request.preferredLocale = Locale(identifier: "en_IE")
      let cancellation = LookupCancellation { request.cancel() }
      let timeout = Task {
        try? await Task.sleep(for: .seconds(20))
        if !Task.isCancelled { cancellation.cancel() }
      }
      defer { timeout.cancel() }
      return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { continuation in
          request.getMapItems { items, error in
            if let error {
              continuation.resume(throwing: error)
              return
            }
            let candidates = (items ?? []).compactMap { item -> AddressCandidate? in
              guard
                let address = item.addressRepresentations?.fullAddress(
                  includingRegion: true, singleLine: false) ?? item.address?.fullAddress
              else { return nil }
              return AddressCandidate(
                address: address, countryCode: item.addressRepresentations?.region?.identifier,
                latitude: item.location.coordinate.latitude,
                longitude: item.location.coordinate.longitude)
            }
            continuation.resume(returning: candidates)
          }
        }
      } onCancel: {
        Task { @MainActor in cancellation.cancel() }
      }
    } else {
      return try await legacyCandidates(code)
    }
  }

  @available(iOS, introduced: 17, obsoleted: 26)
  private static func legacyCandidates(_ code: String) async throws -> [AddressCandidate] {
    let geocoder = CLGeocoder()
    let cancellation = LookupCancellation { geocoder.cancelGeocode() }
    let timeout = Task {
      try? await Task.sleep(for: .seconds(20))
      if !Task.isCancelled { cancellation.cancel() }
    }
    defer { timeout.cancel() }
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        geocoder.geocodeAddressString(
          Eircode.normalize(code) != nil ? code + ", Ireland" : code, in: nil,
          preferredLocale: Locale(identifier: "en_IE")
        ) { places, error in
          if let error {
            continuation.resume(throwing: error)
            return
          }
          let candidates = (places ?? []).compactMap { place -> AddressCandidate? in
            guard let address = place.postalAddress else { return nil }
            return AddressCandidate(
              address: CNPostalAddressFormatter.string(from: address, style: .mailingAddress),
              countryCode: place.isoCountryCode, latitude: place.location?.coordinate.latitude,
              longitude: place.location?.coordinate.longitude)
          }
          continuation.resume(returning: candidates)
        }
      }
    } onCancel: {
      Task { @MainActor in cancellation.cancel() }
    }
  }
}

/// Keep SDK cancellation on the owning actor; no SDK object crosses a task boundary.
@MainActor private final class LookupCancellation {
  private let action: () -> Void
  init(_ action: @escaping () -> Void) { self.action = action }
  func cancel() { action() }
}
