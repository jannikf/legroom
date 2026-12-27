import LegroomCore
import SwiftUI

struct OverviewView: View {
    let model: AppModel
    let showClear: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let breakdown = model.breakdown, let usage = model.usage {
                    DiskCard(breakdown: breakdown, usage: usage)
                    if breakdown[.unread] > 1_000_000_000 {
                        UnreadCard(bytes: breakdown[.unread], blocked: model.blocked, hasAccess: model.hasFullDiskAccess) {
                            model.openFullDiskAccessSettings()
                        }
                    }
                }
                if !model.records.isEmpty { GrowthCard(model: model) }
                if !model.snapshots.isEmpty { SnapshotsCard(model: model) }
                LargestCard(findings: Array(model.findings.prefix(6)), purgeablePhotos: model.breakdown?.purgeablePhotos ?? 0, showClear: showClear)
            }
            .padding(24)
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
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(usage.available.sizeText) available").font(.system(size: 34, weight: .bold))
                Text("of \(usage.total.sizeText)").foregroundStyle(.secondary)
            }
            if usage.purgeable > 100_000_000 {
                Text(explanation).fixedSize(horizontal: false, vertical: true)
            }
            DiskBar(breakdown: breakdown)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 20, alignment: .leading)], alignment: .leading, spacing: 10) {
                ForEach(Breakdown.Part.allCases) { part in
                    if breakdown[part] > 0 { LegendRow(part: part, bytes: breakdown[part]) }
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
            let room = geometry.size.width - CGFloat(parts.count - 1) * 2
            HStack(spacing: 2) {
                ForEach(parts) { part in
                    part.color
                        .frame(width: max(0, room * CGFloat(breakdown[part]) / CGFloat(sum)))
                        .help(Text(part.title) + Text(verbatim: ": " + breakdown[part].sizeText))
                }
            }
        }
        .frame(height: 26)
        .clipShape(.rect(cornerRadius: 6))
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
            Label("macOS is hiding \(bytes.sizeText) from Legroom", systemImage: "eye.slash").font(.headline)
            Text(hasAccess
                 ? "This is space macOS keeps to itself, such as system databases and local snapshots."
                 : "It’s probably in Photos, Messages, Mail or device backups. Turn on Full Disk Access, then scan again to see it.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !hasAccess { Button("Open System Settings…", action: openSettings) }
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
        .card()
    }
}

private struct LargestCard: View {
    let findings: [Finding]
    let purgeablePhotos: Int64
    let showClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Largest things Legroom recognises").font(.headline)
                Spacer()
                Button("See all", action: showClear)
            }
            ForEach(findings) { finding in
                HStack(spacing: 10) {
                    Image(systemName: finding.rule.symbol).foregroundStyle(Theme.accent).frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(finding.rule.title)
                        Text(finding.rule.id == "photos" && purgeablePhotos > 0
                             ? String(localized: "Your photos and videos. macOS clears up to \(purgeablePhotos.sizeText) of it when needed.")
                             : finding.rule.what).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(finding.bytes.sizeText).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }
}
