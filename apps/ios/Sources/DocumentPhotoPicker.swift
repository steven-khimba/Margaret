import ImageIO
import PhotosUI
import SwiftUI
import UIKit

struct DocumentPhotoPicker: View {
  let title: String
  let upload: (Data, String) async throws -> Void
  @State private var item: PhotosPickerItem?
  @State private var camera = false
  @State private var busy = false
  @State private var error: String?
  @State private var pending: Data?
  @State private var pendingOperation = UUID().uuidString.lowercased()
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      PhotosPicker(selection: $item, matching: .images) {
        Label(title, systemImage: "photo.on.rectangle")
      }
      .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
      if UIImagePickerController.isSourceTypeAvailable(.camera) {
        Button("Take a photo", systemImage: "camera") { camera = true }
          .buttonStyle(MargaretButtonStyle(primary: false))
      }
      if busy { ProgressView("Uploading photo…").tint(MargaretTheme.ink) }
      if let error {
        MargaretFeedback(text: error)
        if pending != nil {
          Button("Retry this upload") { Task { await sendPending() } }
            .buttonStyle(MargaretButtonStyle(primary: false))
        }
      }
    }
    .disabled(busy)
    .onChange(of: item) { _, selection in
      Task {
        do {
          guard let data = try await selection?.loadTransferable(type: Data.self) else {
            throw DocumentFailure.invalidPhoto
          }
          try await receive(DocumentImage.thumbnail(data))
        } catch { self.error = error.localizedDescription }
        item = nil
      }
    }
    .margaretSheet(isPresented: $camera) {
      DocumentCamera { image in
        camera = false
        if let image {
          Task { do { try await receive(image) } catch { self.error = error.localizedDescription } }
        }
      }
      .ignoresSafeArea()
    }
  }
  private func receive(_ image: UIImage) async throws {
    pending = try DocumentImage.jpeg(image)
    pendingOperation = UUID().uuidString.lowercased()
    await sendPending()
  }
  private func sendPending() async {
    guard let pending, !busy else { return }
    busy = true
    error = nil
    defer { busy = false }
    do {
      try await upload(pending, pendingOperation)
      self.pending = nil
    } catch is CancellationError {} catch { self.error = error.localizedDescription }
  }
}
enum DocumentImage {
  @MainActor static func thumbnail(_ data: Data) throws -> UIImage {
    guard data.count <= 25_000_000,
      let source = CGImageSourceCreateWithData(
        data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 1280
        ] as CFDictionary)
    else { throw DocumentFailure.invalidPhoto }
    return UIImage(cgImage: image)
  }
  @MainActor static func jpeg(_ image: UIImage) throws -> Data {
    let size = image.size
    guard size.width > 0, size.height > 0 else { throw DocumentFailure.invalidPhoto }
    for maximum in [1280.0, 960, 720, 540] {
      let scale = min(1, maximum / max(size.width, size.height))
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.opaque = true
      let target = CGSize(width: size.width * scale, height: size.height * scale)
      let normalized = UIGraphicsImageRenderer(size: target, format: format).image { context in
        UIColor.white.setFill()
        context.fill(CGRect(origin: .zero, size: target))
        image.draw(in: CGRect(origin: .zero, size: target))
      }
      for quality in [0.8, 0.6, 0.4] {
        if let data = normalized.jpegData(compressionQuality: quality), data.count <= 140_000 {
          return data
        }
      }
    }
    throw DocumentFailure.invalidPhoto
  }
}
struct DocumentCamera: UIViewControllerRepresentable {
  let complete: (UIImage?) -> Void
  func makeCoordinator() -> Coordinator { Coordinator(complete: complete) }
  func makeUIViewController(context: Context) -> UIImagePickerController {
    let picker = UIImagePickerController()
    picker.sourceType = .camera
    picker.delegate = context.coordinator
    return picker
  }
  func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
  final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    let complete: (UIImage?) -> Void
    init(complete: @escaping (UIImage?) -> Void) { self.complete = complete }
    func imagePickerController(
      _ picker: UIImagePickerController,
      didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) { complete(info[.originalImage] as? UIImage) }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { complete(nil) }
  }
}
