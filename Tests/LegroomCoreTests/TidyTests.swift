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

    // MARK: Groups

    private func grouped(_ entries: [Grouper.Entry], own: [String] = [], ordinary: Set<String> = []) -> [String: TidyItem.Destination] {
        var found: [String: TidyItem.Destination] = [:]
        for (index, destination) in Grouper.destinations(for: entries, own: own, ordinary: ordinary) { found[entries[index].name] = destination }
        return found
    }
    private func entry(_ name: String, _ place: String = "", _ text: String = "") -> Grouper.Entry { .init(name: name, place: place, text: text) }

    @Test func filesThatShareANameBelongTogether() {
        let found = grouped([entry("North Air - fleet.pdf"), entry("north_air_budget.xlsx", "Spreadsheets"), entry("Crew NORTH AIR.docx", "Work"),
                             entry("Overview.pdf", "PDFs", "A plan for North Air in 2026"), entry("photo.png", "Pictures")])
        #expect(found == ["North Air - fleet": .folder("North Air"), "north_air_budget": .folder("North Air"),
                          "Crew NORTH AIR": .folder("North Air"), "Overview": .folder("North Air")])
    }

    @Test func oneOrdinaryWordIsNoGroup() {
        let files = [entry("a.postman_collection.json"), entry("b_postman_collection.json"), entry("Autumn Collection.pdf"), entry("Collection list.xlsx")]
        #expect(grouped(files, ordinary: ["collection", "autumn", "list", "postman"]).isEmpty)
        // Copies and years of the same file are one file.
        #expect(grouped([entry("Zorbix.pdf"), entry("Zorbix (1).pdf"), entry("Zorbix 2025.pdf")]).isEmpty)
    }

    @Test func aBigGroupGetsFoldersInside() {
        let files = (1...4).map { entry("North Air policy \(["fuel", "crew", "food", "bags"][$0 - 1]).pdf") } + (1...5).map { entry("North Air \(["map", "logo", "fleet", "menu", "seats"][$0 - 1]).pdf") }
        let found = grouped(files, ordinary: ["policy"])
        #expect(found["North Air policy fuel"] == .subfolder("Policy", in: "North Air") && found["North Air map"] == .folder("North Air"))
    }

    @Test func personalPapersStayOutOfTheCompanysFolder() {
        let company = ["fleet", "budget", "crew"].map { entry("North Air \($0).pdf") }
        let found = grouped(company + [entry("contract-signed.pdf", "Work", "Between North Air and you"), entry("Payslip May.pdf", "", "North Air")])
        #expect(found["contract-signed"] == .folder("Personal") && found["Payslip May"] == .folder("Personal"))
        #expect(grouped(company + [entry("contract-signed.pdf", "Work", "Between North Air and you")])["contract-signed"] == nil)
    }

    @Test func aSharedCodeBringsAFileAlong() {
        let found = grouped(["cut", "details", "back"].map { entry("SK27 - Alpine Fleece \($0).jpg", "Pictures") } + [entry("SK27 materials.xlsx", "Work")])
        #expect(found.values.allSatisfy { $0 == found["SK27 materials"] } && found.count == 4)
    }

    @Test func whatWasSortedOnPurposeIsNotSplitUp() {
        let trip = ["hotel", "tickets", "map"]
        #expect(grouped(trip.map { entry("Lisbon \($0).pdf", "Travel") }).isEmpty)
        #expect(grouped(trip.map { entry("Lisbon \($0).pdf", "Travel") } + [entry("Lisbon museum.pdf")]).count == 4)
        #expect(grouped(trip.map { entry("Lisbon \($0).pdf", "PDFs") }).count == 3)
    }

    @Test func oneFileCanJoinAFolderOfYourOwn() {
        #expect(grouped([entry("north air seats.pdf")], own: ["North Air"]) == ["north air seats": .folder("North Air")])
        #expect(grouped([entry("Notes.pdf", "", "a nightjob and a nightjob")], own: ["Nightjob"]).isEmpty)
    }

    @Test func looksInYourOwnFoldersToo() {
        // Spread over folders, so brought together.
        let spread = [entry("Lisbon hotel.pdf", "Trips"), entry("Lisbon map.pdf", "Misc stuff/Old"), entry("Lisbon tickets.pdf", "PDFs"), entry("Lisbon museum.pdf")]
        #expect(grouped(spread).count == 4 && Set(grouped(spread).values) == [.folder("Lisbon")])
        // Together already. With most of them in one folder, the others join it there.
        let trip = ["hotel", "tickets", "map"].map { entry("Lisbon \($0).pdf", "Trips/Portugal") }
        #expect(grouped(trip).isEmpty)
        #expect(grouped(trip + [entry("Lisbon museum.pdf"), entry("Lisbon bus.pdf", "Bus")]) == ["Lisbon museum": .subfolder("Portugal", in: "Trips")])
        // Only its name takes a file out of your folder, not what's in it.
        #expect(grouped([entry("Seats.pdf", "Mine", "north air north air"), entry("Meals.pdf", "", "north air")], own: ["North Air", "Mine"]) == ["Meals": .folder("North Air")])
        #expect(grouped([entry("North Air seats.pdf", "Mine")], own: ["North Air", "Mine"]) == ["North Air seats": .folder("North Air")])
        // What's further inside stays there.
        #expect(grouped([entry("North Air seats.pdf", "North Air/Cabin")], own: ["North Air"]).isEmpty)
        // A folder without a real name doesn't count as one of yours.
        #expect(!Grouper.isOwn("New folder") && !Grouper.isOwn("Files 2") && !Grouper.isOwn("Work") && Grouper.isOwn("Work/Lisbon"))
    }

    @Test func wholeFoldersFindTheirPlace() async throws {
        #expect(grouped([.init(name: "NASA 2025", isFolder: true), .init(name: "Papers for NASA", isFolder: true), .init(name: "Garden", isFolder: true)])
            == ["NASA 2025": .folder("NASA"), "Papers for NASA": .folder("NASA")])

        let home = try TemporaryHome(), folder = home.path + "/Downloads"
        for path in ["Fonts/A.otf", "Grotesk family/B.otf", "Grotesk family/web/C.ttf", "Grotesk family/OFL.txt", "Mixed/D.otf", "Mixed/plan.pdf", "Pictures/a.jpg", "Cat/b.jpg", "wetransfer_x/c.jpg"] { try write(path, folder + "/" + path) }
        let tidier = try Tidier(folder: folder, home: home.path), before = everything(in: folder)
        let items = await Grouper.group([], again: FolderPlanner.filesInFolders(in: tidier), folders: FolderPlanner.folders(in: tidier), in: tidier, existing: tidier.existingFolders())
        // The files in them go along, so they aren't listed.
        #expect(Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.destination) }) == ["Grotesk family": .folder("Fonts"), "wetransfer_x": .folder("Pictures")])
        let (record, outcome) = tidier.apply(items)
        #expect(outcome.done == 2 && contents(folder + "/Fonts/Grotesk family/web/C.ttf") == "Grotesk family/web/C.ttf")
        #expect(Tidier.undo(record).outcome.failures.isEmpty && everything(in: folder) == before)
    }

    @Test func largeFoldersOfYourOwnAreDivided() {
        let policies = ["fleet", "crew", "cargo", "routes"].map { entry("Zephyr \($0).pdf", "North Air") }
        let others = ["a", "b", "c", "d", "e", "f"].map { entry("Note\($0).pdf", "North Air") }
        let result = grouped(policies + others, own: ["North Air"])
        #expect(result.count == 4 && Set(result.values) == [.subfolder("Zephyr", in: "North Air")], "\(result)")
    }

    @Test func foldersInsideAreMadeAndUndone() throws {
        let home = try TemporaryHome(), folder = home.path + "/Downloads"
        try write("a", folder + "/a.pdf"); try write("b", folder + "/PDFs/b.pdf"); try write("c", folder + "/Mine/c.pdf"); try write("d", folder + "/PDFs/deeper/d.pdf")
        let before = everything(in: folder), tidier = try Tidier(folder: folder, home: home.path)
        #expect(FolderPlanner.filesInFolders(in: tidier).map(\.name) == ["c.pdf", "b.pdf", "d.pdf"])
        func item(_ path: String, _ destination: TidyItem.Destination) throws -> TidyItem { var item = try #require(TidyItem(path: folder + path)); item.destination = destination; return item }
        let there = TidyItem.Destination.subfolder("Policy", in: "North Air")
        let (record, outcome) = tidier.apply([try item("/a.pdf", there), try item("/PDFs/b.pdf", there), try item("/Mine/c.pdf", there), try item("/PDFs/deeper/d.pdf", there)])
        #expect(outcome.done == 4 && outcome.failures.isEmpty)
        // All that were left empty, with the inner one first.
        #expect(record.removedFolders == [folder + "/PDFs/deeper", folder + "/Mine", folder + "/PDFs"])
        #expect(contents(folder + "/North Air/Policy/a.pdf") == "a" && contents(folder + "/North Air/Policy/b.pdf") == "b")
        #expect(Tidier.undo(record).left.createdFolders.isEmpty)
        #expect(everything(in: folder) == before)
    }

    @Test func foldersInsideAreCheckedToo() throws {
        let home = try TemporaryHome(), folder = home.path + "/Downloads"
        try write("a", folder + "/a.pdf"); try write("s", folder + "/PDFs/s.pdf"); try write("{}", folder + "/site/package.json"); try write("x", home.path + "/Documents/x")
        try FileManager.default.createDirectory(atPath: folder + "/Real", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: folder + "/Real/Elsewhere", withDestinationPath: home.path + "/Documents")
        let tidier = try Tidier(folder: folder, home: home.path)
        var item = try #require(tidier.looseFiles().first)
        for (name, parent) in [("..", "Real"), ("a", ".."), ("a/b", "Real"), ("a", "b/c"), (".x", "Real"), ("", "Real"), ("Elsewhere", "Real"), ("docs", "site")] {
            item.destination = .subfolder(name, in: parent)
            #expect(tidier.apply([item]).outcome.done == 0, "\(parent)/\(name)")
        }
        // A sorted file never goes to the Bin.
        var sorted = try #require(TidyItem(path: folder + "/PDFs/s.pdf")); sorted.destination = .bin(.oldInstaller)
        #expect(tidier.apply([sorted]).outcome.done == 0)
        #expect(contents(folder + "/a.pdf") == "a" && contents(folder + "/PDFs/s.pdf") == "s" && everything(in: home.path + "/Documents") == ["x"])
    }

    @Test func foldersAreNamedTheWayPeopleWriteThem() {
        #expect(Grouper.title(for: "north air", in: ["North Air a", "north_air b", "North Air c"]) == "North Air")
        #expect(Grouper.title(for: "nasa", in: ["NASA a", "x NASA"]) == "NASA" && Grouper.title(for: "blue moon", in: ["BLUE MOON"]) == "Blue Moon")
    }

    @Test func abbreviationsAreTelling() {
        #expect(Grouper.abbreviations(in: "NASA overview.PDF") == ["nasa"] && Grouper.abbreviations(in: "BLUE MOON.JPG").isEmpty)
    }

    /// With the real dictionary: a made-up name and a code connect files, a word like "collection" doesn't.
    @Test func looksUpWhichWordsAreOrdinary() async throws {
        let home = try TemporaryHome(), folder = home.path + "/Downloads"
        for name in ["superglide tour.json", "Superglide logo.png", "superglide redesign.zip", "a_collection.json", "Autumn collection.pdf", "Collection list.csv"] { try write(name, folder + "/" + name) }
        let tidier = try Tidier(folder: folder, home: home.path)
        let items = await Grouper.group(try tidier.sortedByRules(tidier.looseFiles()), again: [], in: tidier, existing: [])
        #expect(items.count == 6)
        for item in items { #expect((item.destination == .folder("Superglide")) == item.name.lowercased().hasPrefix("superglide"), "\(item.name)") }
    }
}
