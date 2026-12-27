import Foundation
import Testing
@testable import LegroomCore

@Suite struct TidyTests {
    private func contents(_ path: String) -> String? { try? String(contentsOfFile: path, encoding: .utf8) }
    private func write(_ text: String, _ path: String, daysOld: Double = 0) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try text.write(toFile: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-daysOld * 86_400)], ofItemAtPath: path)
    }
    private func everything(in folder: String) -> [String] { (FileManager.default.enumerator(atPath: folder)?.allObjects as? [String] ?? []).sorted() }

    @Test func movesLooseFilesWithoutOverwritingAndPutsThemBack() throws {
        let home = try TemporaryHome(), folder = home.path + "/Downloads"
        try write("new", folder + "/ticket.pdf"); try write("old", folder + "/Travel/ticket.pdf"); try write("pay", folder + "/pay.pdf")
        let before = everything(in: folder), tidier = try Tidier(folder: folder, home: home.path)
        var items = try tidier.looseFiles()
        #expect(items.map(\.name) == ["pay.pdf", "ticket.pdf"])
        items[0].destination = .folder("Finance"); items[1].destination = .folder("Travel")
        let (record, outcome) = tidier.apply(items)
        #expect(outcome.done == 2 && outcome.failures.isEmpty)
        #expect(contents(folder + "/Travel/ticket.pdf") == "old" && contents(folder + "/Travel/ticket 2.pdf") == "new")
        #expect(contents(folder + "/Finance/pay.pdf") == "pay")
        let undone = Tidier.undo(record)
        #expect(undone.outcome.failures.isEmpty && undone.left.moves.isEmpty)
        #expect(everything(in: folder) == before)
    }

    @Test func undoNeverOverwritesAndRemembersWhatIsLeft() throws {
        let home = try TemporaryHome(), folder = home.path + "/Downloads"
        try write("mine", folder + "/a.txt")
        let tidier = try Tidier(folder: folder, home: home.path)
        var items = try tidier.looseFiles(); items[0].destination = .folder("Notes")
        let record = tidier.apply(items).record
        try write("another", folder + "/a.txt")
        let undone = Tidier.undo(record)
        #expect(undone.left.moves == record.moves && undone.outcome.done == 0)
        #expect(contents(folder + "/a.txt") == "another" && contents(folder + "/Notes/a.txt") == "mine")
    }

    @Test func leavesAnythingThatChangedOrPointsElsewhere() throws {
        let home = try TemporaryHome(), folder = home.path + "/Downloads"
        try write("one", folder + "/a.txt"); try write("two", folder + "/b.txt"); try write("x", home.path + "/Documents/x")
        try FileManager.default.createSymbolicLink(atPath: folder + "/Elsewhere", withDestinationPath: home.path + "/Documents")
        let tidier = try Tidier(folder: folder, home: home.path)
        var items = try tidier.looseFiles()
        #expect(items.count == 2 && tidier.existingFolders().isEmpty)
        try write("changed since", folder + "/a.txt")
        items[0].destination = .folder("Notes"); items[1].destination = .folder("Elsewhere")
        #expect(tidier.apply(items).outcome.failures.count == 2)
        for name in ["../Documents", "..", "", ".hidden", "a/b", "Thing.app"] {
            items[1].destination = .folder(name)
            #expect(tidier.apply([items[1]]).outcome.done == 0, "\(name)")
        }
        #expect(contents(folder + "/b.txt") == "two")
        #expect(everything(in: home.path + "/Documents") == ["x"])
        #expect(!FileManager.default.fileExists(atPath: folder + "/Notes"))
    }

    @Test func refusesProjectsLibraryAndTheHomeFolderItself() throws {
        let home = try TemporaryHome()
        try write("", home.path + "/Projects/app/Package.swift"); try write("", home.path + "/Library/a"); try write("", home.path + "/Projects/app/docs/a")
        try write("", home.path + "/.config/a")
        func refusal(_ folder: String) -> Tidier.Refusal? { do { _ = try Tidier(folder: folder, home: home.path); return nil } catch { return error } }
        #expect(refusal(home.path + "/Projects/app") == .project && refusal(home.path + "/Projects/app/docs") == .project)
        for folder in ["", "/Library", "/.config", "/Projects/../Library", "/nothing"] { #expect(refusal(home.path + folder) == .notAllowed, "\(folder)") }
        #expect(refusal("/Applications") == .notAllowed && refusal(home.path + "/Projects") == nil)
    }

    @Test func onlyRulesSuggestTheBin() throws {
        let home = try TemporaryHome(), folder = home.path + "/Downloads"
        try write("same", folder + "/Report.pdf"); try write("same", folder + "/Report (1).pdf"); try write("else", folder + "/Report (2).pdf")
        try write("i", folder + "/Old.dmg", daysOld: 40); try write("ii", folder + "/New.dmg"); try write("p", folder + "/Screenshot 1.png"); try write("half", folder + "/film.crdownload")
        let tidier = try Tidier(folder: folder, home: home.path)
        var sorted: [String: TidyItem.Destination] = [:]
        for item in try tidier.sortedByRules(tidier.looseFiles()) { sorted[item.name] = item.destination }
        #expect(sorted == ["Report.pdf": .stay, "Report (1).pdf": .bin(.copy(of: "Report.pdf")), "Report (2).pdf": .stay,
                           "Old.dmg": .bin(.oldInstaller), "New.dmg": .stay, "Screenshot 1.png": .folder("Screenshots")])
    }

    @Test func typesThatSayItAllNeedNoGuessing() throws {
        let home = try TemporaryHome(), folder = home.path + "/Downloads"
        for name in ["Sans-Bold.otf", "a1b2.woff2", "Bank box.3mf", "Novel.epub", "Trip.zip", "Other.zip", "SCR-2026.png", "Plan.pdf"] { try write(name, folder + "/" + name) }
        try write("x", folder + "/Trip/ticket.txt")
        let tidier = try Tidier(folder: folder, home: home.path)
        var sorted: [String: TidyItem.Destination] = [:]
        for item in try tidier.sortedByRules(tidier.looseFiles()) { sorted[item.name] = item.destination }
        #expect(sorted == ["Sans-Bold.otf": .folder("Fonts"), "a1b2.woff2": .folder("Fonts"), "Bank box.3mf": .folder("3D models"),
                           "Novel.epub": .folder("Books"), "Trip.zip": .folder("Archives"), "Other.zip": .stay,
                           "SCR-2026.png": .folder("Screenshots"), "Plan.pdf": .stay])
    }

    @Test func projectsAreNotPlacesToPutThings() throws {
        let home = try TemporaryHome(), folder = home.path + "/Downloads"
        try write("{}", folder + "/site/package.json"); try write("x", folder + "/Travel/x")
        #expect(try Tidier(folder: folder, home: home.path).existingFolders() == ["Travel"])
    }

    @Test func ownFoldersHaveToFitTheFile() {
        let own = ["Architecture, components and roadmap", "Brown Fonts", "Lisbon", "Travel"]
        #expect(Sorter.ownFolders(own, fitting: "Coat components.xlsx").isEmpty)
        #expect(Sorter.ownFolders(own, fitting: "Architecture roadmap.pdf") == ["Architecture, components and roadmap"])
        #expect(Sorter.ownFolders(own, fitting: "Hotel.pdf Your stay in LISBON") == ["Lisbon"])
        // One of the usual subjects, so it's always a choice already.
        #expect(Sorter.ownFolders(own, fitting: "Travel plan.pdf").isEmpty)
    }

    @Test func aSeriesStaysTogether() {
        func item(_ name: String, _ folder: String?) -> TidyItem { TidyItem(path: "/d/" + name, bytes: 1, destination: folder.map { .folder($0) } ?? .stay) }
        func sorted(_ items: TidyItem...) -> [TidyItem.Destination] { Sorter.keepingSeriesTogether(items).map(\.destination) }
        #expect(sorted(item("Policy for a.pdf", "Work"), item("Policy_for_b.pdf", "Work"), item("Policy for c.docx", "Finance"), item("Policy for d.pdf", nil))
                == Array(repeating: .folder("Work"), count: 4))
        // An even split settles nothing, and one shared word isn't a series.
        #expect(sorted(item("Trip to a.pdf", "Travel"), item("Trip to b.pdf", "Food")) == [.folder("Travel"), .folder("Food")])
        #expect(sorted(item("Policy a.pdf", "Work"), item("Policy.pdf", nil)) == [.folder("Work"), .stay])
    }

    /// Nothing here reaches the real Bin: every case is refused before that.
    @Test func aCopyStaysWhenItsOriginalIsNotTheSameAnyMore() throws {
        let home = try TemporaryHome(), folder = home.path + "/Downloads"
        try write("same", folder + "/Report.pdf"); try write("same", folder + "/Report (1).pdf")
        let tidier = try Tidier(folder: folder, home: home.path)
        var items = try tidier.sortedByRules(tidier.looseFiles())
        try write("edit", folder + "/Report.pdf")
        #expect(tidier.apply(items).outcome.done == 0)
        try write("same", folder + "/Report.pdf")
        items = try tidier.looseFiles().map { var item = $0; item.destination = .bin(.copy(of: item.name == "Report.pdf" ? "Report (1).pdf" : "Report.pdf")); return item }
        #expect(tidier.apply(items).outcome.done == 0)
        #expect(everything(in: folder).count == 2)
    }

    @Test func aNewFolderNeedsMoreThanOneFile() {
        func item(_ name: String, _ folder: String) -> TidyItem { TidyItem(path: "/d/" + name, bytes: 1, destination: .folder(folder)) }
        let sorted = Sorter.withoutLonelyFolders([item("a", "Food"), item("b", "Travel"), item("c", "Work"), item("d", "Work")], existing: ["travel"])
        #expect(sorted.map(\.destination) == [.stay, .folder("Travel"), .folder("Work"), .folder("Work")])
    }
}
