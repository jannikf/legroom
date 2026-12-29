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
        let plan = try JSONSerialization.data(withJSONObject: ["folders": folders.map { ["name": $0.0, "subfolder": $0.1, "items": $0.2] }])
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
        #expect(entries.map(\.line) == ["seats.pdf", "budget.xlsx (now in Work)", "[folder] Airport papers (contains: permits.pdf)", "[folder] North Air (contains: fleet.pdf)", "[folder] site"])
        #expect(entries.map(\.isDelicate) == [false, false, false, false, true])
    }

    @Test func sendsOnlyTheChosenNamesAndOnlyToServicesThatKeepNothing() async throws {
        let (folder, tidier) = try example()
        let entries = FolderPlanner.entries(for: try tidier.looseFiles(), in: tidier).filter { $0.item.name != "Airport papers" }
        let data = try reply([("North Air", "", [1, 2])]), homePath = home.path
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
        // Existing folders keep their spelling, and don't move into themselves or anywhere else.
        #expect(try placed(("north air", "Permits", [1, 3]), ("Other", "", [4])) == ["seats.pdf": .subfolder("Permits", in: "North Air"), "Airport papers": .subfolder("Permits", in: "North Air")])
        // Unknown and repeated numbers, and impossible names.
        #expect(try placed(("A", "", [1, 1, 0, -4, 99]), ("B", "", [1]), ("../..", "", [3]), ("incomplete", "", [2])) == ["seats.pdf": .folder("A")])
        #expect(try placed(("A", "../x", [1]), ("Work", "", [2])) == ["seats.pdf": .folder("A")])
        for data in [Data(), Data("{}".utf8), try reply([]), try reply([("A", "", [1])], finish: "length")] {
            #expect(throws: FolderPlanner.Failure.unreadable) { try FolderPlanner.answer(from: data, for: entries, existing: []) }
        }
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
        for name in ["incomplete", "Work", "Fonts", "North Air/Inner"] { #expect(try apply(folder + "/" + name, .folder("Main")) == 0, "\(name)") }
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
}
