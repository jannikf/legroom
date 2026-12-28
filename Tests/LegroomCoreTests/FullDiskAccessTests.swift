import Foundation
import Testing
@testable import LegroomCore

@Test func aMissingFileDoesNotHideFullDiskAccess() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let missing = folder.appendingPathComponent("missing").path
    let locked = folder.appendingPathComponent("locked").path
    let readable = folder.appendingPathComponent("readable").path
    for file in [locked, readable] { #expect(FileManager.default.createFile(atPath: file, contents: Data())) }
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked)

    #expect(FullDiskAccess.canOpenAny(of: [missing, readable]))
    #expect(FullDiskAccess.canOpenAny(of: [readable, missing]))
    #expect(!FullDiskAccess.canOpenAny(of: [missing, locked]))
    #expect(!FullDiskAccess.canOpenAny(of: []))
}

/// macOS 27 no longer has the file in the home folder.
@Test func fullDiskAccessIsNotOnlyCheckedInTheHomeFolder() {
    let files = FullDiskAccess.files(home: "/Users/sam")
    #expect(files.contains { !$0.hasPrefix("/Users/sam") })
    #expect(files.contains { FileManager.default.fileExists(atPath: $0) })
}
