import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct CallSourceButtons: View {
  let coordinator: CallAttachmentCoordinator
  @Environment(\.dynamicTypeSize) private var size
  @State private var photos: [PhotosPickerItem] = []
  @State private var showPhotos = false
  @State private var camera = false
  @State private var files = false
  private var layout: AnyLayout {
    size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
  }
  var body: some View {
    layout {
      source("Camera", icon: "camera") { camera = true }
        .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
      source("Photos", icon: "photo.on.rectangle") { showPhotos = true }
      source("Files", icon: "folder") { files = true }
    }
    .disabled(coordinator.saving || coordinator.importing)
    .photosPicker(isPresented: $showPhotos, selection: $photos, maxSelectionCount: 5, matching: .images)
    .onChange(of: showPhotos) { _, open in if !open { coordinator.choosingSource = false } }
    .onChange(of: photos) { _, items in
      guard !items.isEmpty else { return }
      coordinator.open()
      Task {
        for item in items {
          await coordinator.add(sourcePhotoID: item.itemIdentifier) {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw NoteFileFailure.unavailable }
            return LoadedNoteFile(name: "Photo-" + UUID().uuidString.prefix(8) + ".jpg",
              contentType: "image/jpeg", data: data)
          }
        }
        photos = []
      }
    }
    .margaretSheet(isPresented: $camera) {
      DocumentCamera { image in
        camera = false
        coordinator.choosingSource = false
        guard let image else { return }
        coordinator.open()
        Task { await coordinator.add {
          LoadedNoteFile(name: "Photo-" + UUID().uuidString.prefix(8) + ".jpg", contentType: "image/jpeg",
            data: try DocumentImage.jpeg(image))
        } }
      }.ignoresSafeArea()
    }
    .onChange(of: camera) { _, open in if !open { coordinator.choosingSource = false } }
    .fileImporter(isPresented: $files, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
      coordinator.choosingSource = false
      if case .failure(let error) = result, (error as NSError).code == NSUserCancelledError { return }
      coordinator.open()
      Task {
        do {
          for url in try result.get() { await coordinator.add { try await CallFileLoader.read(url) } }
        } catch { await coordinator.add { throw error } }
      }
    } onCancellation: { coordinator.choosingSource = false }
  }
  private func source(_ title: String, icon: String, perform: @escaping () -> Void) -> some View {
    Button {
      if coordinator.beginSource() { perform() }
    } label: {
      VStack(spacing: 4) { Image(systemName: icon); Text(title).font(.callout) }
        .frame(maxWidth: .infinity, minHeight: 44)
    }
    .buttonStyle(MargaretButtonStyle(primary: false, compact: true))
    .accessibilityLabel(title)
  }
}
