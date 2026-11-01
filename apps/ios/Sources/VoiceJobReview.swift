import SwiftUI

struct VoiceJobReview: View {
  let proposal: VoiceJobProposal
  @Bindable var call: VoiceSession
  var body: some View {
    VStack(spacing: 0) {
      MargaretHeader(title: "Review job", close: { call.cancelJob() }, disabled: call.savingJob)
      MargaretPage {
        Text("Check what Margaret heard before saving.").foregroundStyle(MargaretTheme.muted)
        MargaretField(title: "Customer") { Text(proposal.details.customer) }
        MargaretField(title: "Job") { Text(proposal.details.title) }
        MargaretField(title: "Site") {
          Text(proposal.details.site.isEmpty ? "Not specified" : proposal.details.site)
        }
        MargaretField(title: "Trade") { Text(proposal.details.tradeLabel) }
        if let error = call.jobError { MargaretFeedback(text: error) }
      }
      MargaretBottomAction {
        Button {
          Task { await call.saveJob() }
        } label: {
          MargaretActionLabel(title: "Save job", busy: call.savingJob, activityLabel: "Saving job")
        }
        .disabled(call.savingJob)
        .accessibilityIdentifier("voice-save-job")
      }
    }
    .background(MargaretTheme.ground)
    .interactiveDismissDisabled()
  }
}
