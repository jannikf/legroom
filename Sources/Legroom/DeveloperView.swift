import LegroomCore
import SwiftUI

struct DeveloperView: View {
    let model: AppModel
    @State private var erasing: Simulator?
    @State private var pruning: Docker.Prune?

    var body: some View {
        LoadingPage(state: model.developer, message: "Asking Xcode and Docker…", load: model.loadDeveloper) { data in
            VStack(alignment: .leading, spacing: 28) {
                if !data.simulators.isEmpty {
                    SimulatorSection(simulators: data.simulators.filter { $0.bytes >= 100_000_000 }, busy: model.isMoving) { erasing = $0 }
                }
                if !data.projects.isEmpty { ProjectSection(model: model, projects: data.projects) }
                if !data.docker.isEmpty || data.dockerNote != nil {
                    DockerSection(usage: data.docker, note: data.dockerNote, busy: model.isMoving) { pruning = $0 }
                }
                if data.simulators.isEmpty, data.projects.isEmpty, data.docker.isEmpty, data.dockerNote == nil {
                    ContentUnavailableView("No developer tools", systemImage: "hammer",
                                           description: Text("Legroom didn’t find simulators, Docker or JavaScript projects."))
                }
            }
        }
        .confirmationDialog(erasing.map { "Erase \($0.name)?" } ?? "",
                            isPresented: Binding(get: { erasing != nil }, set: { if !$0 { erasing = nil } }), presenting: erasing) { simulator in
            Button("Erase", role: .destructive) { model.erase(simulator) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("The simulator stays, but its apps and test data are deleted. This can’t be undone.") }
        .confirmationDialog(pruning == .images ? "Remove unused images?" : "Clear the build cache?",
                            isPresented: Binding(get: { pruning != nil }, set: { if !$0 { pruning = nil } }), presenting: pruning) { what in
            Button(what == .images ? "Remove images" : "Clear cache", role: .destructive) { model.prune(what) }
            Button("Cancel", role: .cancel) {}
        } message: { what in
            Text(what == .images
                 ? "Every image without a container is deleted. Images you built yourself and never published have to be built again. This can’t be undone."
                 : "The next build of each image takes longer. This can’t be undone.")
        }
    }
}

private struct SimulatorSection: View {
    let simulators: [Simulator]
    let busy: Bool
    let erase: (Simulator) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PageHeading(title: "Simulators", text: "Erasing one makes it like new: it stays, but its apps and test data go.",
                        bytes: simulators.reduce(0) { $0 + $1.bytes })
            RowsCard(items: simulators) { simulator in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(simulator.name)
                        Text(simulator.system).font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if simulator.isRunning {
                        Text("Running").font(.callout).foregroundStyle(.secondary)
                    } else if let used = simulator.lastUsed {
                        Text("Used \(used.agoText)").font(.callout).foregroundStyle(.secondary)
                    }
                    Text(simulator.bytes.sizeText).monospacedDigit().frame(minWidth: 70, alignment: .trailing)
                    Button("Erase…") { erase(simulator) }.disabled(busy || simulator.isRunning)
                }
            }
        }
    }
}

private struct ProjectSection: View {
    let model: AppModel
    let projects: [ProjectDependencies]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PageHeading(title: "Project dependencies",
                        text: "The `node_modules` folder of each JavaScript project. `npm install` brings one back when you return to the project.",
                        bytes: projects.reduce(0) { $0 + $1.bytes })
            RowsCard(items: projects) { item in
                ItemRow(model: model, path: item.path, bytes: item.bytes, title: (item.project as NSString).lastPathComponent,
                        remark: String(localized: "Worked on \(item.lastWorkedOn.agoText)"))
            }
        }
    }
}

private struct DockerSection: View {
    let usage: [DockerUsage]
    let note: String?
    let busy: Bool
    let prune: (Docker.Prune) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PageHeading(title: "Docker", text: "Volumes and containers can hold data, such as databases, so Legroom only shows those.")
            if let note { Text(note).card() }
            if !usage.isEmpty {
                RowsCard(items: usage) { item in
                    HStack(spacing: 12) {
                        Text(item.kind).frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(item.reclaimable) unused").font(.callout).foregroundStyle(.secondary)
                        Text(item.size).monospacedDigit().frame(minWidth: 70, alignment: .trailing)
                        switch item.kind {
                        case "Images": Button("Remove unused…") { prune(.images) }.disabled(busy)
                        case "Build Cache": Button("Clear…") { prune(.buildCache) }.disabled(busy)
                        default: EmptyView()
                        }
                    }
                }
            }
        }
    }
}
