import LegroomCore
import SwiftUI

struct OverviewView: View {
    let model: AppModel
    let showClear: () -> Void

    var body: some View {
        ResultsScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let breakdown = model.breakdown, let usage = model.usage {
                    DiskCard(breakdown: breakdown, usage: usage)
                    if breakdown[.unread] > 1_000_000_000 || !model.blocked.isEmpty {
                        UnreadCard(bytes: breakdown[.unread], blocked: model.blocked, hasAccess: model.hasFullDiskAccess) {
                            model.openFullDiskAccessSettings()
                        }
                    }
                }
                if !model.records.isEmpty { GrowthCard(model: model) }
                if !model.snapshots.isEmpty { SnapshotsCard(model: model) }
                if !model.findings.isEmpty {
                    LargestCard(findings: Array(model.findings.prefix(6)),
                                purgeablePhotos: model.breakdown?.purgeablePhotos ?? 0, showClear: showClear)
                }
            }
        }
    }
}

private struct DiskCard: View {
    let breakdown: Breakdown
    let usage: VolumeUsage

    private var explanation: LocalizedStringKey {
        let clearable = usage.purgeable.sizeText
        return breakdown.purgeablePhotos > usage.purgeable / 2
            ? "\(usage.free.sizeText) is free right now. macOS clears the other \(clearable) when something needs it, mostly photos and videos that are also in iCloud."
            : "\(usage.free.sizeText) is free right now. macOS clears the other \(clearable) when something needs it."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("What’s on board").font(.title2.bold())
                Spacer()
                Text("\((usage.total - usage.available).sizeText) used of \(usage.total.sizeText)").foregroundStyle(.secondary)
            }
            if usage.purgeable > 100_000_000 {
                Text(explanation).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            DiskBar(breakdown: breakdown)
            let visible = Breakdown.Part.allCases.filter { breakdown[$0] > 0 }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 265), spacing: 28)], spacing: 10) {
                ForEach(visible) { part in
                    LegendRow(part: part, bytes: breakdown[part])
                }
            }
        }
        .card()
    }
}

private struct DiskBar: View {
    let breakdown: Breakdown

    var body: some View {
        GeometryReader { geometry in
            let parts = Breakdown.Part.allCases.filter { breakdown[$0] > 0 }
            let sum = max(1, parts.reduce(0) { $0 + breakdown[$1] })
            let room = geometry.size.width - CGFloat(parts.count - 1) * 3
            HStack(spacing: 3) {
                ForEach(parts) { part in
                    RoundedRectangle(cornerRadius: 5)
                        .fill(part.color)
                        .frame(width: max(0, room * CGFloat(breakdown[part]) / CGFloat(sum)))
                        .help(Text(part.title) + Text(verbatim: ": " + breakdown[part].sizeText))
                }
            }
        }
        .frame(height: 29)
        .accessibilityHidden(true)
    }
}

private struct LegendRow: View {
    let part: Breakdown.Part
    let bytes: Int64

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 3).fill(part.color).frame(width: 12, height: 12)
            Text(part.title)
            Spacer(minLength: 4)
            Text(bytes.sizeText).foregroundStyle(.secondary).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct UnreadCard: View {
    let bytes: Int64
    let blocked: [String]
    let hasAccess: Bool
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                CabinIcon(symbol: "eye.slash", color: Theme.marigold)
                VStack(alignment: .leading, spacing: 4) {
                    Text(bytes > 0 ? "\(bytes.sizeText) couldn’t be identified" : "Some folders couldn’t be read")
                        .font(.headline)
                    Text(hasAccess
                         ? "Some system data and local snapshots can stay hidden even with Full Disk Access."
                         : "Turn on Full Disk Access and scan again to include protected folders like Mail and Photos.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if !hasAccess { Button("Open System Settings…", action: openSettings).controlSize(.large) }
            }
            if !blocked.isEmpty {
                DisclosureGroup(blocked.count == 1 ? "1 folder couldn’t be read" : "\(blocked.count) folders couldn’t be read") {
                    ScrollView {
                        Text(blocked.map { ($0 as NSString).abbreviatingWithTildeInPath }.joined(separator: "\n"))
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 140)
                }
            }
        }
        .padding(16)
        .background(Theme.marigold.opacity(0.16), in: .rect(cornerRadius: 18))
    }
}

private struct LargestCard: View {
    let findings: [Finding]
    let purgeablePhotos: Int64
    let showClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Heaviest carry-ons").font(.title2.bold())
                Spacer()
                Button("Review all", systemImage: "arrow.right", action: showClear).buttonStyle(CabinButtonStyle())
            }
            ForEach(findings) { finding in
                HStack(spacing: 10) {
                    CabinIcon(symbol: finding.rule.symbol, color: finding.rule.action.tint)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(finding.rule.title).font(.headline)
                        Text(finding.rule.id == "photos" && purgeablePhotos > 0
                             ? String(localized: "Your photos and videos. macOS clears up to \(purgeablePhotos.sizeText) of it when needed.")
                             : finding.rule.what).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(finding.bytes.sizeText).font(.headline).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }
}
