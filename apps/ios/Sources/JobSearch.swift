import SwiftUI

enum JobSearch {
  static func results(in jobs: [Job], query: String) -> [Job] {
    let terms = normalized(query).split(whereSeparator: \.isWhitespace).map(String.init)
    guard !terms.isEmpty else { return jobs }
    return jobs.filter { job in
      let fields = [job.title, job.customer, job.site].map(normalized)
      let compactFields = fields.map { $0.filter { !$0.isWhitespace } }
      return terms.allSatisfy { term in
        fields.contains { $0.contains(term) } || compactFields.contains { $0.contains(term) }
      }
    }
  }

  private static func normalized(_ value: String) -> String {
    value.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
  }
}

struct MargaretJobSearch: View {
  @Binding var query: String
  let focused: FocusState<Bool>.Binding
  var title = "Search jobs"
  var identifier = "jobs-search"
  @Environment(\.dynamicTypeSize) private var typeSize
  private var placeholder: String {
    typeSize.isAccessibilitySize ? "Search" : "Job, customer or address"
  }

  var body: some View {
    MargaretField(title: title, contentPadding: 8) {
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass")
          .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
          .foregroundStyle(MargaretTheme.muted)
          .frame(width: 28).accessibilityHidden(true)
        TextField(
          placeholder, text: $query,
          prompt: Text(placeholder).foregroundStyle(MargaretTheme.muted))
          .textInputAutocapitalization(.never).autocorrectionDisabled()
          .focused(focused).submitLabel(.search)
          .onSubmit { focused.wrappedValue = false }
          .accessibilityLabel(title).accessibilityIdentifier(identifier)
          .accessibilityHint("Search by job, customer or address.")
        Button {
          query = ""
        } label: {
          Image(systemName: "xmark.circle.fill").frame(width: 44)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .buttonStyle(MargaretButtonStyle(primary: false, compact: true))
        .accessibilityLabel("Clear search").accessibilityIdentifier(identifier + "-clear")
        .opacity(query.isEmpty ? 0 : 1).disabled(query.isEmpty).accessibilityHidden(query.isEmpty)
      }
    }
  }
}

struct JobSearchEmpty: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("No matching jobs.").font(.headline)
      Text("Try a different job, customer or address.").foregroundStyle(MargaretTheme.muted)
    }
    .accessibilityElement(children: .combine)
  }
}
