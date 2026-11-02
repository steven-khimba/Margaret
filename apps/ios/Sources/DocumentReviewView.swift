import SwiftUI

struct DocumentReviewView: View {
  let workspace: DocumentWorkspace
  let documentID: String
  let jobs: [Job]
  @State private var document: CommercialDocument?
  @State private var history: [DocumentHistory] = []
  @State private var editor: DocumentEditorItem?
  @State private var preview: DocumentPDFItem?
  @State private var style = false
  @State private var credit = false
  @State private var copying = false
  @State private var nextDocument: DocumentIdentity?
  @State private var busy = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: document?.number ?? "Review document", back: { dismiss() }, busy: busy)
      MargaretPage {
        if let document {
          DocumentReviewContents(document: document, api: workspace.api)
          if document.status == "draft" { draftActions(document) }
          if document.status == "approved" { approvedActions(document) }
          if document.status == "approved" {
            MargaretSection(title: "Approval record") {
              Text("Approved by \(document.approvedBy ?? "owner") · \(document.approvedAt ?? "")")
              Text("Version \(document.version) · PDF SHA-256")
              Text(document.pdfHash ?? "").font(.caption.monospaced()).textSelection(.enabled)
              if document.credited {
                MargaretFeedback(text: "This invoice has a full credit note.", success: true)
              }
            }
          }
          if !history.isEmpty {
            MargaretSection(title: "Draft history") {
              ForEach(history, id: \.version) { entry in
                Text(
                  "Version \(entry.version) · \(String(entry.createdAt.prefix(10))) · \(entry.createdBy)"
                )
                .font(.footnote).foregroundStyle(MargaretTheme.muted)
              }
            }
          }
        }
        if document == nil, let error { MargaretFeedback(text: error) }
      }
      if let document { actions(document) }
    }
    .foregroundStyle(MargaretTheme.ink).tint(MargaretTheme.ink).background(MargaretTheme.ground)
    .toolbar(.hidden, for: .navigationBar)
    .task { await reload() }
    .sheet(item: $preview) { DocumentPDFView(data: $0.data, filename: $0.filename) }
    .sheet(item: $editor) { item in
      DocumentEditorView(
        workspace: workspace, job: item.job, editing: copying ? nil : document,
        saved: { result in
          if copying { nextDocument = DocumentIdentity(id: result.id) } else { document = result }
          editor = nil
          Task { await reload() }
        }, input: item.input)
    }
    .navigationDestination(item: $nextDocument) { identity in
      DocumentReviewView(workspace: workspace, documentID: identity.id, jobs: jobs)
    }
    .sheet(isPresented: $credit) {
      if let document {
        DocumentCreditView(workspace: workspace, invoice: document) { result in
          credit = false
          nextDocument = DocumentIdentity(id: result.id)
        }
      }
    }
    .sheet(isPresented: $style) {
      NavigationStack {
        DocumentTemplateView(workspace: workspace, documentID: documentID) { preference in
          Task { await applyStyle(preference) }
        }
      }
    }
  }
  private func actions(_ document: CommercialDocument) -> some View {
    MargaretBottomAction {
      VStack(alignment: .leading, spacing: 12) {
        if let error { MargaretFeedback(text: error) }
        Button(
          document.status == "approved" ? "View original PDF" : "View draft PDF",
          systemImage: "doc.richtext"
        ) {
          Task { await openPDF() }
        }
        .buttonStyle(
          MargaretButtonStyle(
            primary: document.status != "draft", outlined: document.status == "draft")
        )
        .accessibilityIdentifier("document-view-pdf")
        .disabled(busy)
        if document.status == "draft" {
          Button("Approve document") { Task { await approve(document) } }
            .disabled(busy || !workspace.owner || !document.templateConfirmed)
        }
      }
    }
  }
  private func approvedActions(_ document: CommercialDocument) -> some View {
    VStack(spacing: 12) {
      if ["estimate", "quote"].contains(document.snapshot.kind) {
        Button("Create invoice from this document") { copyInvoice(document) }
          .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
      }
      if document.snapshot.kind == "invoice", !document.credited, workspace.owner {
        Button("Create full credit note") { credit = true }
          .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
      }
    }
  }
  private func copyInvoice(_ document: CommercialDocument) {
    do {
      guard let job = jobs.first(where: { $0.id == document.snapshot.context.jobId }),
        let profile = workspace.profile
      else { throw DocumentFailure.changed }
      let context = try DocumentContext(job: job)
      guard context.customerId == document.snapshot.context.customerId,
        context.contextVersion == document.snapshot.context.contextVersion
      else { throw DocumentFailure.changed }
      var input = DocumentWrite(document: document, profile: profile, context: context)
      input.kind = "invoice"
      input.sourceDocumentId = document.id
      input.issueDate = DocumentDisplay.today
      input.supplyDate = nil
      input.dueDate = nil
      input.photos = []
      input.templateId = nil
      copying = true
      editor = DocumentEditorItem(job: job, input: input)
    } catch { self.error = error.localizedDescription }
  }
  private func draftActions(_ document: CommercialDocument) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      if !document.templateConfirmed {
        MargaretFeedback(
          text: "Your first PDF: preview the layout and choose ‘Use this style’ before approval.")
      }
      if workspace.owner {
        Button("Customize PDF style") { style = true }
          .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
      }
      if document.snapshot.kind != "credit_note" {
        Button("Edit draft") { edit(document) }.buttonStyle(MargaretButtonStyle(primary: false))
      }
      Text(
        workspace.owner
          ? "Approval fixes this customer, text, prices, photos and template. Edits require a new document."
          : "The business owner must approve this document."
      )
      .font(.footnote).foregroundStyle(MargaretTheme.muted)
    }.disabled(busy)
  }
  private func edit(_ document: CommercialDocument) {
    copying = false
    do {
      guard let job = jobs.first(where: { $0.id == document.snapshot.context.jobId }),
        let profile = workspace.profile
      else { throw DocumentFailure.changed }
      let context = try DocumentContext(job: job)
      guard context.customerId == document.snapshot.context.customerId,
        context.contextVersion == document.snapshot.context.contextVersion
      else { throw DocumentFailure.changed }
      editor = DocumentEditorItem(
        job: job, input: DocumentWrite(document: document, profile: profile, context: context))
    } catch { self.error = error.localizedDescription }
  }
  private func reload() async {
    await perform {
      document = try await workspace.api.request("api/documents/\(documentID)")
      history = try await workspace.api.request("api/documents/\(documentID)/history")
      try await workspace.settings()
    }
  }
  private func applyStyle(_ preference: DocumentPreference) async {
    await perform {
      guard let document, document.status == "draft", document.snapshot.kind != "credit_note",
        let job = jobs.first(where: { $0.id == document.snapshot.context.jobId }),
        let profile = workspace.profile
      else { throw DocumentFailure.changed }
      var input = DocumentWrite(
        document: document, profile: profile, context: try DocumentContext(job: job))
      input.templateId = preference.template.id
      self.document = try await workspace.save(input, editing: document)
    }
  }
  private func approve(_ current: CommercialDocument) async {
    await perform {
      document = try await workspace.api.request(
        "api/documents/\(documentID)/approve", method: "POST",
        body: DocumentApproval(version: current.version, contentHash: current.contentHash))
      let result: CommercialDocument = try await workspace.api.request(
        "api/documents/\(documentID)")
      document = result
    }
  }
  private func openPDF() async {
    await perform {
      guard let document else { return }
      let data = try await workspace.api.pdf(
        "api/documents/\(documentID)/pdf", hash: document.pdfHash)
      preview = DocumentPDFItem(data: data, filename: document.number ?? "Margaret-draft")
    }
  }
  private func perform(_ action: () async throws -> Void) async {
    guard !busy else { return }
    busy = true
    error = nil
    defer { busy = false }
    do { try await action() } catch is CancellationError {} catch {
      self.error = error.localizedDescription
    }
  }
}
struct DocumentReviewContents: View {
  let document: CommercialDocument
  let api: DocumentAPI
  private var snapshot: CommercialSnapshot { document.snapshot }
  var body: some View {
    VStack(alignment: .leading, spacing: MargaretTheme.gap) {
      MargaretSection(
        title: DocumentDisplay.title(snapshot.kind) + " · " + document.status.capitalized
      ) {
        Text(snapshot.jobTitle).font(.title3.weight(.semibold))
        Text(snapshot.customer.name)
        Text(snapshot.customer.address).foregroundStyle(MargaretTheme.muted)
        if !snapshot.customer.vatNumber.isEmpty { Text("VAT: " + snapshot.customer.vatNumber) }
        Text("Issued \(snapshot.issueDate)")
        if let supply = snapshot.supplyDate { Text("Supply date \(supply)") }
        if let due = snapshot.dueDate { Text("Due \(due)") }
      }
      if !snapshot.workDescription.isEmpty {
        MargaretSection(title: "Work to be done") { Text(snapshot.workDescription) }
      }
      MargaretSection(title: "Line items") {
        ForEach(Array(snapshot.lines.enumerated()), id: \.offset) { _, line in
          VStack(alignment: .leading, spacing: 8) {
            Text(line.description)
            Text(
              "\(DocumentDisplay.decimal(line.quantityMilli, places: 3)) × "
                + DocumentDisplay.money(line.unitMinor, currency: snapshot.currency)
                + " · VAT \(DocumentDisplay.decimal(line.taxBps, places: 2))%"
            )
            .font(.footnote).foregroundStyle(MargaretTheme.muted)
            Text(DocumentDisplay.money(line.net + line.tax, currency: snapshot.currency))
          }
        }
        Divider()
        amount("Subtotal", value: snapshot.net)
        amount("VAT", value: snapshot.tax)
        amount("Total", value: snapshot.total).font(.headline)
      }
      ForEach(snapshot.photos) { photo in
        DocumentAssetView(api: api, id: photo.id)
        if !photo.caption.isEmpty { Text(photo.caption) }
      }
      if !snapshot.notes.isEmpty {
        MargaretSection(title: "Notes and terms") { Text(snapshot.notes) }
      }
      MargaretSection(title: "From") {
        Text(snapshot.seller.legalName)
        Text(snapshot.seller.address)
        if !snapshot.seller.paymentDetails.isEmpty { Text(snapshot.seller.paymentDetails) }
        Text(
          snapshot.template.customized
            ? "Customized template v\(snapshot.template.version)" : "Margaret standard v1"
        )
        .font(.footnote).foregroundStyle(MargaretTheme.muted)
      }
    }
  }
  private func amount(_ label: String, value: Int) -> some View {
    HStack {
      Text(label)
      Spacer()
      Text(DocumentDisplay.money(value, currency: snapshot.currency))
    }
  }
}
