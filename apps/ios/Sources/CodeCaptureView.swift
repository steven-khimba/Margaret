import SwiftUI

struct CodeCaptureView: View {
  let codes: VoiceCaptureCoordinator
  @Environment(\.dynamicTypeSize) private var typeSize
  var body: some View {
    VStack(spacing: 12) {
      if let capture = codes.capture {
        Text("\(capture.kind.title) · \(capture.customer)")
          .font(.subheadline.weight(.medium)).foregroundStyle(MargaretTheme.muted)
        if let item = codes.readback {
          value(item.value, kind: item.kind)
          if item.confirmed {
            Label("Confirmed", systemImage: "checkmark.circle")
              .font(.headline).foregroundStyle(MargaretTheme.accent)
          } else {
            Text(item.needsConfirmation ? "Is this correct?" : "Read-back").font(.headline)
          }
          if item.needsConfirmation {
            Text("Checks these details only. Nothing is saved.")
              .font(.footnote).foregroundStyle(MargaretTheme.muted)
            Button("Confirm") { codes.confirm(item.id) }
              .buttonStyle(MargaretButtonStyle())
              .accessibilityIdentifier("readback-confirm")
          }
          Button("Try again") { codes.correct(item.id) }
            .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
            .accessibilityIdentifier("readback-correct")
        } else {
          preview(capture)
          if !capture.kind.presets.isEmpty {
            Menu("Choose \(capture.kind.title.lowercased())") {
              ForEach(capture.kind.presets, id: \.self) { preset in
                Button(preset) { codes.choosePreset(preset) }
              }
            }
            .buttonStyle(MargaretButtonStyle(primary: false, outlined: true))
          }
        }
      }
      if let notice = codes.notice { MargaretFeedback(text: notice) }
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .foregroundStyle(MargaretTheme.ink)
  }
  @ViewBuilder private func preview(_ capture: VoiceCaptureCoordinator.Capture) -> some View {
    if let parsed = CodeValue.preview(capture.raw, kind: capture.kind), !parsed.isEmpty {
      value(parsed, kind: capture.kind, tentative: true)
      Text(capture.ready ? "Live read-back · still listening" : "Read-back paused · start again")
        .font(.footnote).foregroundStyle(MargaretTheme.muted)
    } else if !capture.raw.isEmpty {
      Text(verbatim: capture.raw).font(.title3).fixedSize(horizontal: false, vertical: true)
      Text("Heard so far · repeat or start again if unclear")
        .font(.footnote).foregroundStyle(MargaretTheme.muted)
    } else {
      Text(capture.ready ? "Listening…" : codes.notice == nil ? "Getting ready to listen…" : "Live text unavailable")
        .font(.title2.weight(.semibold))
      Text(
        capture.kind == .eircode
          ? "Say each letter and number clearly." : "Take your time. Say one detail at a time."
      )
      .font(.callout).foregroundStyle(MargaretTheme.muted)
    }
  }
  private func value(_ text: String, kind: CodeKind, tentative: Bool = false) -> some View {
    let compact = text.filter { !$0.isWhitespace }
    let code = compact + (tentative && kind == .eircode ? String(repeating: "·", count: max(0, 7 - compact.count)) : "")
    let display =
      kind == .eircode
      ? String(code.prefix(3)) + (code.count > 3 ? (typeSize.isAccessibilitySize ? "\n" : " ") : "")
        + String(code.dropFirst(3)) : text
    return Text(verbatim: display)
      .font(
        kind == .eircode
          ? .system(.largeTitle, design: .monospaced, weight: .medium) : .title2.weight(.medium)
      )
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityLabel(kind == .eircode ? CheckedEircode(eircode: text).readBack : text)
      .accessibilityIdentifier("readback-value")
  }
}

struct CodeCaptureMenu: View {
  let codes: VoiceCaptureCoordinator
  var body: some View {
    Menu {
      ForEach(CodeKind.allCases, id: \.self) { kind in
        Button(kind.title) { codes.override(kind) }
      }
      if codes.capture != nil {
        Button("Start again") { codes.restart() }
        Button("Stop read-back") { codes.stop() }
      }
    } label: {
      Label(
        codes.capture == nil
          ? "Check a detail" : "Change listening mode",
        systemImage: "text.cursor"
      )
      .font(.callout).frame(minHeight: 44)
    }
    .buttonStyle(.plain).foregroundStyle(MargaretTheme.ink)
    .accessibilityIdentifier("capture-mode")
  }
}
