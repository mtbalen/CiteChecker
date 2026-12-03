import AppKit
import CiteKit
import SwiftUI

/// The report: the citations in a list on the left, the one chosen in full on the right, as Inkling shows results
/// beside a preview.
struct ReportView: View {
    @ObservedObject var model: AuthoritiesModel

    var body: some View {
        HSplitView {
            list
                .frame(minWidth: 320, idealWidth: 460)
            detail
                .frame(minWidth: 320, idealWidth: 440, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor).opacity(0.6))
        }
    }

    private var list: some View {
        List(selection: $model.selected) {
            ForEach(model.shown) { result in
                ReportRow(result: result)
                    .tag(result.id)
                    .contextMenu { RowActions(model: model, result: result) }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .overlay {
            if model.results.isEmpty, model.working != nil {
                ProgressView().controlSize(.small)
            } else if model.results.isEmpty, model.working == nil, model.error == nil {
                Text("No citations were found.").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if let id = model.selected, let result = model.results.first(where: { $0.id == id }) {
            ScrollView {
                ResultDetail(model: model, result: result)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "text.magnifyingglass")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(.tertiary)
                Text(model.results.isEmpty ? "" : "Choose a citation to see what was found.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// One citation in the list: its worst mark, the case and citation, where it is and the first thing to look at.
struct ReportRow: View {
    let result: AuthorityResult

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            MarkIcon(mark: result.worst, pending: result.pending)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                // The name gives way before the citation does: "Triple Point Technology, Inc v P… [2021] UKSC 29".
                HStack(spacing: 5) {
                    if !result.listName.isEmpty {
                        Text(result.listName).lineLimit(1).truncationMode(.tail)
                    }
                    Text(result.listCitation).lineLimit(1).fixedSize().foregroundStyle(.primary.opacity(0.75))
                }
                HStack(spacing: 6) {
                    Text(result.citing.place).monospacedDigit()
                    if let note = result.headline {
                        Text("·")
                        Text(note).lineLimit(1).truncationMode(.tail)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }
}

/// A citation in full: the four checks, the quotations with the judgment's words beside them, and what can be done.
struct ResultDetail: View {
    @ObservedObject var model: AuthoritiesModel
    let result: AuthorityResult

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(result.citing.shortForm ? result.citing.written : (result.citing.name.isEmpty
                     ? (result.citing.citation?.text ?? result.citing.report ?? "") : result.citing.name))
                    .font(.title3.weight(.semibold))
                    .textSelection(.enabled)
                HStack(spacing: 6) {
                    if let cited = result.citing.citation?.text ?? result.citing.report {
                        Chip { Text(cited).font(.callout).textSelection(.enabled) }
                    }
                    if !result.citing.pinpoints.isEmpty {
                        Chip { Text("at " + result.citing.pinpointText).font(.callout) }
                    }
                    Chip { Label(result.citing.place, systemImage: "text.alignleft").font(.callout) }
                }
            }
            if result.pending {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Asking Find Case Law…").foregroundStyle(.secondary)
                }
            } else {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 8) {
                    finding("Exists", result.exists)
                    if result.judgment != nil {
                        finding("Name", result.name)
                        finding("Paragraphs", result.paragraphs)
                    }
                }
                ForEach(Array(result.quotes.enumerated()), id: \.offset) { _, quote in
                    QuoteCard(quote: quote)
                }
            }
            HStack(spacing: 4) {
                RowActions(model: model, result: result)
            }
            .buttonStyle(.quiet)
            .padding(.leading, -6)
            if result.judgment != nil {
                Text(AuthorityReport.attribution).font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }

    private func finding(_ label: String, _ finding: Finding) -> some View {
        GridRow {
            MarkIcon(mark: finding.mark)
            Text(label).foregroundStyle(.secondary)
            Text(finding.note.isEmpty ? "–" : finding.note)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A quotation from the skeleton, what was found, and the judgment's own words.
struct QuoteCard: View {
    let quote: QuoteFinding

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                MarkIcon(mark: quote.mark)
                VStack(alignment: .leading, spacing: 4) {
                    Text("“\(quote.quote)”").italic().textSelection(.enabled)
                    Text(quote.note).font(.callout).foregroundStyle(.secondary)
                }
            }
            if let passage = quote.passage {
                Text((quote.paragraph.map { "[\($0)]  " } ?? "") + passage)
                    .font(.callout)
                    .lineLimit(12)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.corner).fill(Theme.desk))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.corner).strokeBorder(Theme.stroke))
    }
}

/// What can be done with one citation: in the detail pane as quiet buttons, and on its row's context menu.
struct RowActions: View {
    @ObservedObject var model: AuthoritiesModel
    let result: AuthorityResult

    var body: some View {
        Button { model.showInSkeleton(result) } label: { Label("Show in Skeleton", systemImage: "doc.text") }
        if result.judgment != nil {
            Button { model.openJudgment(result) } label: { Label("Open on Find Case Law", systemImage: "safari") }
            Button { model.download(result) } label: { Label("Download…", systemImage: "arrow.down.doc") }
                .disabled(model.working != nil)
        }
    }
}

extension AuthorityResult {
    /// As the list shows it: the case and its citation, or a short mention as written.
    var title: String {
        let c = citing
        if c.shortForm { return c.written }
        var text = c.name.isEmpty ? "" : c.name + " "
        text += c.citation?.text ?? c.report ?? c.written
        if !c.pinpoints.isEmpty { text += " at " + c.pinpointText }
        return text
    }

    /// The list's two parts: the name (which gives way) and the citation with its pinpoints (which doesn't).
    var listName: String { citing.shortForm ? citing.written : citing.name }
    var listCitation: String {
        let c = citing
        var text = c.citation?.text ?? c.report ?? (c.shortForm ? "" : c.written)
        if !c.shortForm, !c.pinpoints.isEmpty { text += " at " + c.pinpointText }
        return text
    }

    /// The first thing to look at, under the title.
    var headline: String? {
        if pending { return nil }
        let findings = [exists, name, paragraphs].filter { $0.mark >= .look }
        let worst = findings.max { $0.mark < $1.mark }
        if let quote = quotes.max(by: { $0.mark < $1.mark }), quote.mark > (worst?.mark ?? .none), quote.mark >= .look {
            return quote.note
        }
        if let worst { return worst.note }
        if citing.citation == nil || exists.mark == .none { return exists.note }
        return citing.shortForm ? citing.citation?.text : nil
    }
}
