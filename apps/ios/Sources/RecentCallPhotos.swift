import Photos
import SwiftUI

struct RecentCallPhoto: Identifiable {
  let id: String
  let thumbnail: UIImage?
  let createdAt: Date?
  var label: String {
    createdAt.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Recent photo"
  }
}
@MainActor @Observable final class RecentCallPhotos {
  enum Access { case permissionRequired, ready, limited, denied }
  private(set) var access: Access = .permissionRequired
  private(set) var items: [RecentCallPhoto] = []
  private(set) var loading = false
  private var generation = UUID()
  private let previewItems: [RecentCallPhoto]?
  init(previewItems: [RecentCallPhoto]? = nil, previewAccess: Access? = nil) {
    self.previewItems = previewAccess == nil ? previewItems : previewItems ?? []
    self.items = previewItems ?? []
    if previewItems != nil { access = .ready }
    if let previewAccess { access = previewAccess }
  }
  func load(requestAccess: Bool = false) async {
    if previewItems != nil { return }
    generation = UUID()
    let token = generation
    var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    if status == .notDetermined && requestAccess {
      status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }
    guard token == generation else { return }
    guard updateAccess(status) else { items = []; return }
    loading = true
    items = []
    defer { if token == generation { loading = false } }
    let options = PHFetchOptions()
    options.fetchLimit = 5
    options.includeHiddenAssets = false
    options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
    let assets = PHAsset.fetchAssets(with: .image, options: options)
    for index in 0..<assets.count {
      let asset = assets.object(at: index)
      let data: Data? = await withCheckedContinuation { continuation in
        let request = PHImageRequestOptions()
        request.deliveryMode = .highQualityFormat
        request.isNetworkAccessAllowed = false
        PHImageManager.default().requestImage(for: asset,
          targetSize: CGSize(width: 240, height: 240), contentMode: .aspectFill, options: request
        ) { image, info in
          if info?[PHImageResultIsDegradedKey] as? Bool == true { return }
          continuation.resume(returning: image?.jpegData(compressionQuality: 0.7))
        }
      }
      guard token == generation, !Task.isCancelled else { return }
      let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
      guard current == .authorized || current == .limited else { items = []; return }
      items.append(RecentCallPhoto(id: asset.localIdentifier, thumbnail: data.flatMap(UIImage.init(data:)),
        createdAt: asset.creationDate))
    }
  }
  private func updateAccess(_ status: PHAuthorizationStatus) -> Bool {
    switch status {
    case .authorized: access = .ready
    case .limited: access = .limited
    case .notDetermined: access = .permissionRequired
    default: access = .denied
    }
    return status == .authorized || status == .limited
  }
  func file(_ id: String) async throws -> LoadedNoteFile {
    guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
      throw NoteFileFailure.unavailable
    }
    let data: Data? = await withCheckedContinuation { continuation in
      let options = PHImageRequestOptions()
      options.deliveryMode = .highQualityFormat
      options.isNetworkAccessAllowed = true
      PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
        continuation.resume(returning: data)
      }
    }
    guard let data, data.count <= 25_000_000 else { throw NoteFileFailure.limit }
    return LoadedNoteFile(name: "Photo-" + UUID().uuidString.prefix(8) + ".jpg",
      contentType: "image/jpeg", data: data)
  }
}
