import SwiftUI

struct JobView: View {
  var store: MargaretStore
  let job: Job
  @State private var notes: [SiteNote] = []
  @State private var notesContext: NoteDraftContext?
  @State private var error: String?
  @State private var loading = true
  @State private var loadGeneration = 0
  @State private var showCustomerLink = false
  @State private var showAddress = false
  @State private var showSchedule = false
  @State var customerExpanded = false
  private struct JobCall: Identifiable {
    let id = UUID()
    let api: VoiceAPI
    let label: String
  }
  private struct NoteEditor: Identifiable { let id = UUID() }
  @State private var activeCall: JobCall?
  @State private var activeEditor: NoteEditor?
  @ScaledMetric(relativeTo: .body) private var detailIconWidth: CGFloat = 22
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var typeSize

  private var currentJob: Job { store.jobs.first { $0.id == job.id } ?? job }
  private var context: NoteDraftContext? {
    guard let customerId = currentJob.customerID, let version = currentJob.contextVersion else {
      return nil
    }
    return NoteDraftContext(customerId: customerId, contextVersion: version)
  }
  private struct LoadKey: Hashable {
    let customerId: String?
    let version: Int?
    let save: UUID?
  }
  private var hasDraft: Bool { !(store.memory.notes[job.id] ?? "").isEmpty }
  private var visibleNotes: [SiteNote] { notesContext == context ? notes : [] }

  private func load() async {
    let selected = currentJob
    let expected = context
    loadGeneration += 1
    let generation = loadGeneration
    loading = true
    defer { if generation == loadGeneration && expected == context { loading = false } }
    do {
      let loaded = try await store.notes(job: selected)
      guard generation == loadGeneration && expected == context && !Task.isCancelled else { return }
      notes = loaded
      notesContext = expected
      error = nil
    } catch is CancellationError {} catch {
      guard generation == loadGeneration && expected == context && !Task.isCancelled else { return }
      self.error = "I couldn’t load the saved notes. Try again when you’re connected."
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(
        title: "Job", back: { dismiss() }, busy: loading,
        activityLabel: "Getting your notes")
      MargaretPage {
        jobSummary(expanded: customerExpanded)
        .background {
          GeometryReader { visible in
            // Lay out the sky at the expanded size; the visible panel only crops it.
            jobSummary(expanded: true)
              .hidden().accessibilityHidden(true)
              .fixedSize(horizontal: false, vertical: true)
              .background {
                JobWeatherView(
                  job: currentJob, store: store.weather, visibleHeight: visible.size.height)
              }
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: MargaretTheme.fieldRadius))
        .accessibilityElement(children: .contain)
        Button("Call Margaret", systemImage: "phone") {
          var api = store.session.voiceAPI()
          api.context = .job(currentJob)
          activeCall = JobCall(api: api, label: "\(currentJob.customer) · \(currentJob.title)")
        }
        .accessibilityIdentifier("call-about-job")
        .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
        if store.session.businesses.first(where: { $0.id == store.session.businessID })?.role
          != "crew" {
          NavigationLink("Documents") { DocumentsView(store: store, job: currentJob) }
            .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
        }
        MargaretSection(title: "Notes") {
          if let error {
            MargaretFeedback(text: error)
            Button("Try again") { Task { await load() } }
              .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
              .disabled(loading)
          }
          if !visibleNotes.isEmpty {
            VStack(alignment: .leading, spacing: 20) {
              ForEach(visibleNotes) { note in
                VStack(alignment: .leading, spacing: 8) {
                  if let date = note.savedDate {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                      .font(.callout).foregroundStyle(MargaretTheme.muted)
                  }
                  Text(note.body).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
              }
            }
          } else if !loading && error == nil {
            Text("No notes yet. Add anything you need to remember about this job.")
              .foregroundStyle(MargaretTheme.muted)
          }
        }
        if let warning = store.memory.storageWarning { MargaretFeedback(text: warning) }
      }
      MargaretBottomAction {
        VStack(alignment: .leading, spacing: 12) {
          if hasDraft {
            Text("You have an unfinished note.")
              .font(.callout).foregroundStyle(MargaretTheme.muted)
          }
          Button(hasDraft ? "Continue note" : "Add note", systemImage: "square.and.pencil") {
            activeEditor = NoteEditor()
          }
          .accessibilityIdentifier("open-note-editor")
        }
      }
    }
    .foregroundStyle(MargaretTheme.ink)
    .background(MargaretTheme.ground)
    .fullScreenCover(
      item: $activeCall, onDismiss: { Task { await load() } },
      content: { snapshot in
        CallView(api: snapshot.api, contextLabel: snapshot.label)
      })
    .toolbar(.hidden, for: .navigationBar)
    .sheet(isPresented: $showSchedule) {
      JobScheduleView(store: store, job: currentJob).presentationDetents([.large])
    }
    .sheet(isPresented: $showAddress) {
      JobAddressView(store: store, job: currentJob).presentationDetents([.large])
    }
    .sheet(
      isPresented: $showCustomerLink, onDismiss: { Task { await load() } },
      content: { CustomerRecordView(store: store, job: currentJob) }
    )
    .sheet(
      item: $activeEditor, onDismiss: { Task { await load() } },
      content: { editor in
        NoteEditorView(store: store, job: currentJob) {
          // A late save must not close an editor opened after the request began.
          if activeEditor?.id == editor.id {
            activeEditor = nil
          }
        }
        .presentationDetents([.large])
      }
    )
    .task(
      id: LoadKey(
        customerId: currentJob.customerID, version: currentJob.contextVersion,
        save: store.completedNoteSaves[job.id])
    ) {
      store.memory.lastJobID = job.id
      await load()
    }
  }

  private func jobSummary(expanded: Bool) -> some View {
    VStack(alignment: .leading, spacing: 18) {
      Text(currentJob.title).font(.title.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(store.weather.accessibilitySummary(for: currentJob))
        .padding(.horizontal, 16).padding(.top, 20).padding(.trailing, 36)
      jobDetails(expanded: expanded)
    }
  }

  private func jobDetails(expanded: Bool) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      detailRow(
        "Customer and address", icon: "person", identifier: "job-customer-disclosure",
        label: "Customer and address", chevron: expanded ? "chevron.up" : "chevron.down"
      ) { customerExpanded.toggle() }
      .accessibilityValue(expanded ? "Expanded" : "Collapsed")
      .accessibilityHint(
        expanded ? "Hide customer and job address" : "Show customer and job address")
      if expanded {
        detailRow(
          currentJob.customer, icon: "person", identifier: "job-customer",
          label: "Customer: \(currentJob.customer)"
        ) { showCustomerLink = true }
        detailRow(
          currentJob.site.isEmpty ? "Add an address or Eircode" : currentJob.site,
          icon: "mappin.and.ellipse", identifier: "job-address",
          label:
            "Job address: \(currentJob.site.isEmpty ? "Add an address or Eircode" : currentJob.site)"
        ) { showAddress = true }
      }
      let plannedTime =
        currentJob.plannedLabel
        ?? "Add a date and time"
      detailRow(
        plannedTime, icon: "calendar", identifier: "job-schedule",
        label: "Planned time: \(plannedTime)"
      ) { showSchedule = true }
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
