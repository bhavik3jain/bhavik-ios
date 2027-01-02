import Core
import SwiftUI

/// The Summary's "<Month> in brief", under the net-worth card: the review's
/// headline, how many things went well, are worth watching and are worth
/// trying, and the way into the review and the full report — with a ••• menu
/// to write the review again, saying when it was written.
///
/// Which card, if any, is `FinanceAdvisorAvailability.reviewCardStyle`'s
/// call (tested there): Apple Intelligence's card with its sparkle where the
/// model can run, the plain "<Month> check" — same counts, same buttons, the
/// check's own headline — where it can't, and nothing where the person
/// turned it off.
struct MonthBriefCard: View {
    let model: ReportReviewModel
    let availability: FinanceAdvisorAvailability
    let readReview: () -> Void
    let openReport: () -> Void

    @Environment(\.moduleLayout) private var layout

    var body: some View {
        switch availability.reviewCardStyle {
        case .hidden:
            EmptyView()
        case .assistant:
            content(isAssistant: true)
        case .plainCheck:
            content(isAssistant: false)
        }
    }

    private func content(isAssistant: Bool) -> some View {
        let name = model.scope.shortTitle
        return VStack(alignment: .leading, spacing: 12) {
            AcrossRow(spacing: 6) {
                if isAssistant {
                    Image(systemName: "sparkles")
                        .foregroundStyle(ReviewStyle.intelligence)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(isAssistant ? "\(name) in brief" : "\(name) check")
                        .font(.headline)
                    // Across from it on a phone the name broke in two.
                    if isAssistant, layout == .tabs { source }
                }
                Spacer()
                if isAssistant {
                    if layout == .sidebar { source }
                    // A menu, not a third button beside Read Review and Open
                    // Report. Borderless, so in a list row it's its own tap
                    // target rather than the row's.
                    Menu {
                        WriteReviewAgainSection(model: model)
                    } label: {
                        Image(systemName: layout.moreSymbol)
                            .imageScale(.large)
                            .foregroundStyle(.secondary)
                            .contentShape(.rect)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.borderless)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .tint(layout == .tabs ? Look.secondary : nil)
                    .accessibilityLabel("Review Options")
                }
            }

            if let headline = headline(isAssistant: isAssistant) {
                Text(headline)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            } else {
                ReviewPlaceholderRow(lines: [0.95, 0.85, 0.4])
            }

            let counts = model.counts
            if counts.total > 0 {
                ChipFlow(spacing: 6) {
                    chip(counts.wentWell, "went well", color: ReviewStyle.color(for: .wentWell))
                    chip(counts.watch, "to watch", color: ReviewStyle.color(for: .watch))
                    chip(counts.tryNext, "to try", color: ReviewStyle.color(for: .tryNext))
                }
            }

            // Bordered styles, so in a list row each button is its own tap
            // target instead of the row firing both.
            // One above the other where "Open Report" would be cut short.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { buttons }
                VStack(spacing: 10) { buttons }
            }
            .controlSize(.large)
            .moduleTint()
        }
        .animation(.default, value: model.review.headline)
    }

    private var source: some View {
        Text("Apple Intelligence")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var buttons: some View {
        Button(action: readReview) {
            Text("Read Review")
                .fontWeight(.semibold)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .moduleProminentAction()
        .moduleTint()
        Button(action: openReport) {
            // One line: at large sizes the label wrapped under its
            // icon and the button stood taller than Read Review.
            // No icon on the phone, where the two side by side read
            // "Open Rep…".
            Group {
                if layout == .sidebar {
                    Label("Open Report", systemImage: "doc.text")
                } else {
                    Text("Open Report")
                }
            }
                .fontWeight(.semibold)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .moduleSecondaryAction()
    }

    /// The model's headline once it has one, the check's otherwise; nil —
    /// placeholders — only while the model is writing its first words.
    private func headline(isAssistant: Bool) -> String? {
        guard isAssistant else { return model.plainReview.headline }
        let review = model.review
        if model.isWriting, !review.isHeadlineWrittenByModel { return nil }
        return review.headline
    }

    @ViewBuilder
    private func chip(_ count: Int, _ label: String, color: LayoutColor) -> some View {
        if count > 0 {
            Text("\(count) \(label)")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(color.opacity(0.14), in: Capsule())
                .foregroundStyle(color)
                .lineLimit(1)
        }
    }
}
