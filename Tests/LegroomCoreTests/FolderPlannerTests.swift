import Foundation
import Testing
@testable import LegroomCore

/// Nothing here uses the network: answers are made up.
@Suite struct FolderPlannerTests {
    /// Kept here, because its files are deleted with it.
    private let home: TemporaryHome
    init() throws { home = try TemporaryHome() }

    private func write(_ text: String, _ path: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try text.write(toFile: path, atomically: true, encoding: .utf8)
    }
    private func everything(in folder: String) -> [String] { (FileManager.default.enumerator(atPath: folder)?.allObjects as? [String] ?? []).sorted() }
    private func reply(_ folders: [(String, String, [Int])], finish: String = "stop") throws -> Data {
        let plan = try JSONSerialization.data(withJSONObject: ["folders": folders.map { ["about": "x", "main": $0.0, "subfolder": $0.1, "things": $0.2] }])
        return try JSONSerialization.data(withJSONObject: ["choices": [["finish_reason": finish, "message": ["content": String(decoding: plan, as: UTF8.self)]]], "usage": ["cost": 0.03]])
    }
    private func response(_ code: Int) -> URLResponse { HTTPURLResponse(url: URL(string: "https://openrouter.ai")!, statusCode: code, httpVersion: nil, headerFields: nil)! }

    /// Loose files, sorted ones, whole folders, code, and folders in use.
    private func example() throws -> (String, Tidier) {
        let folder = home.path + "/Downloads"
        for path in ["seats.pdf", "Old.dmg", "Work/budget.xlsx", "Fonts/Sans.otf", "Airport papers/permits.pdf", "North Air/fleet.pdf", "site/package.json", "incomplete/film.mkv"] {
            try write("secret contents of \(path)", folder + "/" + path)
        }
        return (folder, try Tidier(folder: folder, home: home.path))
    }

    @Test func listsWhatCouldBeSent() throws {
        let (_, tidier) = try example()
        let entries = FolderPlanner.entries(for: try tidier.sortedByRules(tidier.looseFiles()), in: tidier)
        #expect(entries.map(\.line) == ["seats.pdf", "Airport papers/ [folder]", "Airport papers/permits.pdf", "Fonts/Sans.otf", "North Air/ [folder]", "North Air/fleet.pdf",
                                        "site/ [folder, contents not listed]", "Work/budget.xlsx"])
        #expect(entries.filter(\.isDelicate).map(\.item.name) == ["site"])
    }

    @Test func sendsOnlyTheChosenNamesAndOnlyToServicesThatKeepNothing() async throws {
        let (folder, tidier) = try example()
        let entries = FolderPlanner.entries(for: try tidier.looseFiles(), in: tidier).filter { !$0.line.hasPrefix("Airport") }
        let data = try reply([("North Air", "", [1, 6])]), homePath = home.path
        let answer = try await FolderPlanner.plan(entries, existing: [], model: "some/model", key: "k3y", language: "English") { request in
            #expect(request.url?.absoluteString == "https://openrouter.ai/api/v1/chat/completions" && request.value(forHTTPHeaderField: "Authorization") == "Bearer k3y")
            let text = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            for hidden in ["Airport papers", "permits", "secret", "k3y", homePath, folder, NSUserName(), "Old.dmg", "film"] { #expect(!text.contains(hidden), "\(hidden)") }
            let body = try #require(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
            let provider = try #require(body["provider"] as? [String: Any])
            #expect(provider["zdr"] as? Bool == true && provider["data_collection"] as? String == "deny" && body["model"] as? String == "some/model")
            return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        #expect(answer.items.map(\.name) == ["seats.pdf", "budget.xlsx"] && answer.cost == 0.03)
    }

    @Test func anOddAnswerMovesNothingItShouldNot() throws {
        let (_, tidier) = try example()
        let entries = FolderPlanner.entries(for: try tidier.looseFiles().filter { $0.name != "Old.dmg" }, in: tidier)
        func placed(_ folders: (String, String, [Int])...) throws -> [String: TidyItem.Destination] {
            let items = try FolderPlanner.answer(from: reply(folders), for: entries, existing: ["North Air", "Work"]).items
            return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.destination) })
        }
        // 1 seats, 2 Airport papers, 3 permits, 4 Sans, 5 North Air, 6 fleet, 7 site, 8 budget.
        // Existing folders keep their spelling, and don't move while others go into them.
        #expect(try placed(("north air", "Permits", [1, 2]), ("Other", "", [5])) == ["seats.pdf": .subfolder("Permits", in: "North Air"), "Airport papers": .subfolder("Permits", in: "North Air")])
        #expect(try placed(("north air", "", [1]), ("Other", "", [5, 6])) == ["seats.pdf": .folder("North Air"), "fleet.pdf": .folder("Other")])
        // What's in a folder that moves goes along, unless it goes somewhere else. What's in place stays.
        #expect(try placed(("Main", "", [2, 3])) == ["Airport papers": .folder("Main")])
        #expect(try placed(("Main", "", [2]), ("Other", "", [3])) == ["Airport papers": .folder("Main"), "permits.pdf": .folder("Other")])
        #expect(try placed(("A", "", [1]), ("North Air", "", [6]), ("work", "", [8])) == ["seats.pdf": .folder("A")])
        // Unknown and repeated numbers, and impossible names.
        #expect(try placed(("A", "", [1, 1, 0, -4, 99]), ("B", "", [1]), ("../..", "", [3]), ("incomplete", "", [2])) == ["seats.pdf": .folder("A")])
        #expect(try placed(("A", "../x", [1])) == ["seats.pdf": .folder("A")])
        // Everything can already be fine.
        #expect(try placed(("Work", "", [8])).isEmpty)
        for data in [Data(), Data("{}".utf8), try reply([]), try reply([("A", "", [1])], finish: "length")] {
            #expect(throws: FolderPlanner.Failure.unreadable) { try FolderPlanner.answer(from: data, for: entries, existing: []) }
        }
    }

    /// The answer is written in the order of the form, so a folder has to be named before it's filled.
    @Test func theFormAsksForTheFolderBeforeItsContents() throws {
        let body = String(decoding: try #require(FolderPlanner.request(for: [], model: "m", key: "k", language: "English").httpBody), as: UTF8.self)
        let form = try #require(body.range(of: #""properties":{"about""#)).lowerBound
        let places = try ["about", "main", "subfolder", "things"].map { try #require(body.range(of: "\"\($0)\":{", range: form..<body.endIndex)).lowerBound }
        #expect(places == places.sorted())
    }

    @Test func saysWhatWentWrong() async throws {
        for (code, failure) in [(401, FolderPlanner.Failure.key), (402, .credit), (403, .blocked), (404, .noService), (429, .busy), (500, .other(500)), (302, .other(302))] {
            let answer = response(code)
            await #expect(throws: failure) { try await FolderPlanner.check(key: "k") { _ in (Data(), answer) } }
        }
        let fine = response(200)
        await #expect(throws: FolderPlanner.Failure.credit) { try await FolderPlanner.check(key: "k") { _ in (Data(#"{"error":{"code":402}}"#.utf8), fine) } }
        try await FolderPlanner.check(key: "k") { _ in (Data("{}".utf8), fine) }
    }

    @Test func wholeFoldersMoveAndComeBack() throws {
        let (folder, tidier) = try example()
        let before = everything(in: folder)
        var papers = try #require(TidyItem(folder: folder + "/Airport papers")), budget = try #require(TidyItem(path: folder + "/Work/budget.xlsx"))
        papers.destination = .subfolder("Permits", in: "North Air"); budget.destination = .folder("North Air")
        try write("added since", folder + "/Airport papers/new.pdf")
        let (record, outcome) = tidier.apply([papers, budget])
        #expect(outcome.done == 2 && outcome.failures.isEmpty)
        #expect(FileManager.default.fileExists(atPath: folder + "/North Air/Permits/Airport papers/new.pdf"))
        // Work was left empty, so it's gone until everything is put back.
        #expect(!FileManager.default.fileExists(atPath: folder + "/Work") && record.removedFolders == [folder + "/Work"])
        let saved = try JSONDecoder().decode(TidyRecord.self, from: JSONEncoder().encode(record))
        #expect(Tidier.undo(saved).outcome.failures.isEmpty)
        #expect(everything(in: folder) == (before + ["Airport papers/new.pdf"]).sorted())
    }

    @Test func someFoldersNeverMove() throws {
        let (folder, tidier) = try example()
        try write("x", home.path + "/Elsewhere/x"); try write("x", folder + "/North Air/Inner/x")
        try FileManager.default.createSymbolicLink(atPath: folder + "/Link", withDestinationPath: home.path + "/Elsewhere")
        let before = everything(in: folder)
        #expect(TidyItem(folder: folder + "/Link") == nil && TidyItem(folder: folder + "/seats.pdf") == nil)
        func apply(_ path: String, _ destination: TidyItem.Destination) throws -> Int {
            var item = try #require(TidyItem(folder: path)); item.destination = destination
            return tidier.apply([item]).outcome.done
        }
        for name in ["incomplete", "Work", "Fonts"] { #expect(try apply(folder + "/" + name, .folder("Main")) == 0, "\(name)") }
        #expect(try apply(home.path + "/Elsewhere", .folder("Main")) == 0)
        // Into itself, and to the Bin.
        #expect(try apply(folder + "/North Air", .folder("north air")) == 0 && apply(folder + "/North Air", .subfolder("Inner", in: "North Air")) == 0)
        #expect(try apply(folder + "/North Air", .bin(.oldInstaller)) == 0)
        #expect(everything(in: folder) == before)
    }

    @Test func aFolderOthersGoIntoStays() throws {
        let (folder, tidier) = try example()
        var air = try #require(TidyItem(folder: folder + "/North Air")), seats = try #require(TidyItem(path: folder + "/seats.pdf"))
        air.destination = .folder("Main"); seats.destination = .folder("north air")
        let outcome = tidier.apply([air, seats]).outcome
        #expect(outcome.done == 1 && Array(outcome.failures.keys) == [folder + "/North Air"])
        #expect(FileManager.default.fileExists(atPath: folder + "/North Air/seats.pdf"))
    }

    @Test func readsRecordsFromBefore() throws {
        let old = Data(#"{"folder":"/d","date":0,"moves":[],"createdFolders":[]}"#.utf8)
        #expect(try JSONDecoder().decode(TidyRecord.self, from: old).removedFolders == nil)
    }

    @Test func looksInEveryFolderButNotInCodeOrPrograms() throws {
        let folder = home.path + "/Downloads"
        for path in ["a/b/c/deep.pdf", "a/b/app/package.json", "a/b/app/src/main.js", "a/Tool/run.exe", "a/Tool/data/x.txt", "a/Photos.photoslibrary/db", "a/.hidden/x", "a/film.crdownload", "complete/x.mkv"] { try write("x", folder + "/" + path) }
        try write("x", home.path + "/Elsewhere/x"); try FileManager.default.createSymbolicLink(atPath: folder + "/a/Link", withDestinationPath: home.path + "/Elsewhere")
        let tidier = try Tidier(folder: folder, home: home.path), entries = FolderPlanner.entries(for: [], in: tidier)
        #expect(entries.map(\.line) == ["a/ [folder]", "a/b/ [folder]", "a/b/app/ [folder, contents not listed]", "a/b/c/ [folder]", "a/b/c/deep.pdf", "a/Tool/ [folder, contents not listed]"])
        // A folder with code somewhere inside is delicate too.
        #expect(entries.filter(\.isDelicate).map(\.item.name) == ["a", "b", "app", "Tool"])

        // Even when asked, nothing comes out of those.
        let before = everything(in: folder)
        for path in ["a/b/app/src/main.js", "a/b/app/package.json", "a/Tool/data/x.txt", "a/Link/x", "a/Photos.photoslibrary/db", "a/.hidden/x", "complete/x.mkv", "a/../../Elsewhere/x"] {
            var item = try #require(TidyItem(path: folder + "/" + path)); item.destination = .folder("Out")
            #expect(tidier.apply([item]).outcome.done == 0, "\(path)")
        }
        // Nor does anything go in.
        var deep = try #require(TidyItem(path: folder + "/a/b/c/deep.pdf"))
        for destination in [TidyItem.Destination.folder("complete"), .subfolder("Tool", in: "a")] { deep.destination = destination; #expect(tidier.apply([deep]).outcome.done == 0) }
        #expect(everything(in: folder) == before)
    }

    @Test func tooManyNamesKeepsTheLargestFoldersWhole() throws {
        let folder = home.path + "/Downloads"
        for index in 1...20 { try write("x", folder + "/Big/\(index).pdf") }
        for index in 1...5 { try write("x", folder + "/Small/\(index).pdf") }
        let tidier = try Tidier(folder: folder, home: home.path)
        #expect(FolderPlanner.entries(for: [], in: tidier).count == 27)
        #expect(FolderPlanner.entries(for: [], in: tidier, limit: 10).map(\.line).prefix(2) == ["Big/ [folder, contents not listed]", "Small/ [folder]"])
    }

    /// Files out of deep folders, folders out of folders, a whole folder after its files, and all of it back.
    @Test func reorganizesDeepFoldersAndPutsEverythingBack() throws {
        let folder = home.path + "/Downloads", bin = home.path + "/Bin"
        for path in ["Old/x/y/one.pdf", "Old/x/two.pdf", "Old/set/a.pdf", "Old/set/b.pdf", "Mix/keep.pdf", "Mix/out.pdf", "Seen/z/three.pdf", "Seen/.DS_Store", "Seen/z/.DS_Store"] { try write(path, folder + "/" + path) }
        try FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: true)
        let before = everything(in: folder), tidier = try Tidier(folder: folder, home: home.path)
        func file(_ path: String, _ destination: TidyItem.Destination) throws -> TidyItem { var item = try #require(TidyItem(path: folder + "/" + path)); item.destination = destination; return item }
        func whole(_ path: String, _ destination: TidyItem.Destination) throws -> TidyItem { var item = try #require(TidyItem(folder: folder + "/" + path)); item.destination = destination; return item }
        let items = [try whole("Mix", .folder("Main")), try whole("Old/set", .subfolder("Sets", in: "Main")), try file("Mix/out.pdf", .folder("Other")),
                     try file("Old/x/y/one.pdf", .folder("Other")), try file("Old/x/two.pdf", .folder("Other")), try file("Seen/z/three.pdf", .folder("Other"))]
        var binned = 0
        let (record, outcome) = tidier.apply(items) { path in
            binned += 1
            return rename(path, bin + "/\(binned)") == 0 ? bin + "/\(binned)" : nil
        }
        #expect(outcome.done == 6 && outcome.failures.isEmpty)
        #expect(everything(in: folder) == ["Main", "Main/Mix", "Main/Mix/keep.pdf", "Main/Sets", "Main/Sets/set", "Main/Sets/set/a.pdf", "Main/Sets/set/b.pdf",
                                           "Other", "Other/one.pdf", "Other/out.pdf", "Other/three.pdf", "Other/two.pdf"])
        // Only the two with nothing but Finder's own file went to the Bin.
        #expect(binned == 2)
        let undone = Tidier.undo(try JSONDecoder().decode(TidyRecord.self, from: JSONEncoder().encode(record)))
        #expect(undone.outcome.failures.isEmpty && undone.left.moves.isEmpty)
        #expect(everything(in: folder) == before)
    }

    @Test func aFolderWithAnythingLeftStays() throws {
        let folder = home.path + "/Downloads"
        try write("x", folder + "/Mine/a.pdf"); try write("x", folder + "/Mine/.secret"); try write("x", folder + "/Mine/.DS_Store")
        var item = try #require(TidyItem(path: folder + "/Mine/a.pdf")); item.destination = .folder("Main")
        let (record, _) = try Tidier(folder: folder, home: home.path).apply([item]) { _ in Issue.record("Nothing should go to the Bin"); return nil }
        #expect(record.removedFolders == [] && everything(in: folder + "/Mine") == [".DS_Store", ".secret"])
    }
}
