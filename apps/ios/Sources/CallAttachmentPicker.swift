import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct CallAttachmentPicker: View {
  @Bindable var coordinator: CallAttachmentCoordinator
  @State private var recent = RecentCallPhotos()
  @State private var photos: [PhotosPickerItem] = []
  @State private var camera = false
  @State private var importing = false
  @State private var preview: URL?
  @State private var previewError: String?
  @ScaledMetric(relativeTo: .body) private var thumbnailSize = 84
  @FocusState private var editing: Bool
  init(coordinator: CallAttachmentCoordinator, recent: RecentCallPhotos = RecentCallPhotos()) {
    self.coordinator = coordinator
    _recent = State(initialValue: recent)
  }
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Photos and files", close: { coordinator.dismiss() }, busy: coordinator.loading)
      MargaretPage(keyboardActive: editing, dismissKeyboard: { editing = false }, content: {
        if let job = coordinator.job {
          MargaretSection(title: job.title) { Text(job.customer).foregroundStyle(MargaretTheme.muted) }
          if coordinator.canChooseAnotherJob {
            Button("Choose another job") { Task { await coordinator.chooseAnotherJob() } }
              .buttonStyle(MargaretButtonStyle(primary: false, compact: true))
          }
          destination
          if !coordinator.frozen {
            recentPhotos
            sources
          }
          selectedFiles
          MargaretField(title: "Note · optional") {
            TextField("What should Margaret know?", text: $coordinator.caption, axis: .vertical)
              .focused($editing).disabled(coordinator.frozen)
              .accessibilityIdentifier("call-attachment-note")
          }
          if coordinator.savedNote != nil {
            Text(coordinator.target == "next" && coordinator.estimateReady
              ? "Saved on the job and ready for your next estimate."
              : coordinator.target == "note" ? "Saved in the job note." : "Saved on the job.")
              .foregroundStyle(MargaretTheme.muted)
          }
          if let reading = coordinator.reading, reading.status != "ready" {
            Text("The files are saved. Margaret couldn’t read their contents yet.")
              .foregroundStyle(MargaretTheme.muted)
          }
          if coordinator.savedNote != nil {
            Button("Attach more files") { coordinator.attachMore() }
              .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
              .disabled(coordinator.saving || coordinator.importing)
          }
        } else if !coordinator.loading {
          MargaretSection(title: "Choose the job") {
            ForEach(coordinator.jobs) { job in
              Button { Task { await coordinator.choose(job) } } label: {
                DocumentJobChoiceRow(job: job, jobs: coordinator.jobs)
              }.buttonStyle(.plain)
            }
            if coordinator.jobs.isEmpty { Text("Save a job before attaching photos or files.") }
          }
        }
        if coordinator.importing { ProgressView("Adding attachment…") }
        if coordinator.saving {
          Text("You can close this panel and keep talking.").font(.callout).foregroundStyle(MargaretTheme.muted)
        }
        if let error = coordinator.error ?? previewError {
          MargaretFeedback(text: error)
          if coordinator.savedNote != nil, !coordinator.estimateReady, coordinator.target != "note" {
            Button("Discuss saved note") { Task { await coordinator.discussSavedNote() } }
              .buttonStyle(MargaretButtonStyle(primary: false, outlined: true)).disabled(coordinator.saving)
          }
        }
      })
      MargaretBottomAction {
        if coordinator.delivered {
          Button("Back to call") { coordinator.dismiss() }
        } else {
          Button { editing = false; Task { await coordinator.save() } } label: {
            MargaretActionLabel(title: coordinator.attempted ? "Retry safely" : "Save and discuss",
              busy: coordinator.saving, activityLabel: "Saving and reading files")
          }.disabled(!coordinator.canSave).accessibilityIdentifier("call-save-attachments")
        }
      }
    }
    .foregroundStyle(MargaretTheme.ink).background(MargaretTheme.ground).tint(MargaretTheme.ink)
    .interactiveDismissDisabled()
    .quickLookPreview($preview)
    .task { await coordinator.load(); await recent.load() }
    .onChange(of: coordinator.target) { _, _ in coordinator.didChooseDestination() }
    .onChange(of: photos) { _, selected in
      Task {
        for item in selected {
          await coordinator.add(sourcePhotoID: item.itemIdentifier) {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw NoteFileFailure.unavailable }
            return LoadedNoteFile(name: "Photo-" + UUID().uuidString.prefix(8) + ".jpg",
              contentType: "image/jpeg", data: data)
          }
        }
        photos = []
      }
    }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
      Task {
        do {
          for url in try result.get() { await coordinator.add { try await CallFileLoader.read(url) } }
        } catch { previewError = error.localizedDescription }
      }
    }
    .margaretSheet(isPresented: $camera) {
      DocumentCamera { image in
        camera = false
        if let image {
          Task { await coordinator.add {
            LoadedNoteFile(name: "Photo-" + UUID().uuidString.prefix(8) + ".jpg", contentType: "image/jpeg",
              data: try DocumentImage.jpeg(image))
          } }
        }
      }.ignoresSafeArea()
    }
  }
  private var destination: some View {
    MargaretField(title: "Save as") {
      Menu {
        Picker("Save as", selection: $coordinator.target) {
          Text("Job note").tag("note")
          if coordinator.canUseEstimates {
            Text("Part of the next estimate").tag("next")
            ForEach(coordinator.estimates) { estimate in
              Text(estimateLabel(estimate)).tag(estimate.id)
            }
          }
        }
      } label: {
        HStack(alignment: .top, spacing: 12) {
          Text(destinationLabel).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: "chevron.up.chevron.down")
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).disabled(coordinator.frozen)
        .accessibilityLabel("Save as").accessibilityValue(destinationLabel)
      if coordinator.target != "note" {
        Text("Photos appear in the estimate PDF. Other files stay with the estimate and job note.")
          .font(.callout).foregroundStyle(MargaretTheme.muted)
      }
    }
  }
  private var destinationLabel: String {
    if coordinator.target == "next" { return "Part of the next estimate" }
    if let estimate = coordinator.estimates.first(where: { $0.id == coordinator.target }) {
      return estimateLabel(estimate)
    }
    return coordinator.target == "note" ? "Job note" : "Selected estimate unavailable"
  }
  private func estimateLabel(_ estimate: DocumentSummary) -> String {
    if let number = estimate.number { return number }
    let date = JobDate.parse(estimate.createdAt).map {
      JobDate.label($0, zone: coordinator.job?.zone ?? "Europe/Dublin")
    }
    return ["Draft estimate", DocumentDisplay.money(estimate.total, currency: estimate.currency), date]
      .compactMap { $0 }.joined(separator: " · ")
  }
  private var sources: some View {
    VStack(spacing: 12) {
      PhotosPicker(selection: $photos, maxSelectionCount: 5, matching: .images) {
        Label("Choose photos", systemImage: "photo.on.rectangle")
      }.buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
      Button("Take a photo", systemImage: "camera") { camera = true }
        .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
        .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
      Button("Browse files", systemImage: "folder") { importing = true }
        .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
      Text("Up to five photos or files, 5 MB in total. Photos are resized.")
        .font(.callout).foregroundStyle(MargaretTheme.muted)
    }.disabled(coordinator.importing || coordinator.files.count >= 5)
  }
  private var recentPhotos: some View {
    MargaretSection(title: "Recent photos") {
      if recent.access == .permissionRequired {
        Button("Show recent photos") { Task { await recent.load(requestAccess: true) } }
          .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
      } else if recent.access == .denied {
        Text("Use Choose photos to share specific pictures.").foregroundStyle(MargaretTheme.muted)
      } else {
        if recent.access == .limited {
          Text("Showing the photos you’ve allowed.").font(.callout).foregroundStyle(MargaretTheme.muted)
        }
        if recent.loading { ProgressView("Loading recent photos…") }
        ScrollView(.horizontal) {
          HStack(alignment: .top, spacing: 12) {
            ForEach(recent.items) { photo in
              Button {
                Task { await coordinator.add(sourcePhotoID: photo.id) { try await recent.file(photo.id) } }
              } label: {
                VStack(alignment: .leading, spacing: 8) {
                  if let thumbnail = photo.thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                      .frame(width: thumbnailSize, height: thumbnailSize).clipped()
                  } else {
                    Image(systemName: "photo").frame(width: thumbnailSize, height: thumbnailSize)
                      .foregroundStyle(MargaretTheme.muted)
                  }
                  Text(photo.label).font(.caption).multilineTextAlignment(.leading)
                }.frame(width: thumbnailSize, alignment: .leading)
              }.buttonStyle(.plain).accessibilityLabel("Attach photo from " + photo.label)
                .disabled(coordinator.files.contains { $0.sourcePhotoID == photo.id })
                .accessibilityValue(coordinator.files.contains { $0.sourcePhotoID == photo.id } ? "Selected" : "")
            }
          }
        }.disabled(coordinator.importing || coordinator.files.count >= 5)
        if recent.items.isEmpty && !recent.loading {
          Text("No recent photos are available here.").foregroundStyle(MargaretTheme.muted)
        }
      }
    }
  }
  private var selectedFiles: some View {
    MargaretSection(title: "Selected files") {
      ForEach(coordinator.files) { file in
        HStack(alignment: .top, spacing: 12) {
          Button(file.file.name, systemImage: file.file.contentType.hasPrefix("image/") ? "photo" : "doc") {
            let meta = NoteFile(id: file.id, name: file.file.name, contentType: file.file.contentType,
              byteCount: file.file.data.count, hash: NoteFile.fingerprint(file.file.data))
            do { preview = try CallFileLoader.preview(meta, data: file.file.data) } catch {
              previewError = error.localizedDescription
            }
          }.buttonStyle(MargaretButtonStyle(primary: false, compact: true))
          if !coordinator.frozen {
            Button { coordinator.remove(file.id) } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
              .buttonStyle(.plain).accessibilityLabel("Remove " + file.file.name)
          }
        }
      }
      if coordinator.files.isEmpty { Text("Choose a photo or file to attach.").foregroundStyle(MargaretTheme.muted) }
    }
  }
}
