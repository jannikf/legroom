import Foundation

/// macOS can't be asked whether Full Disk Access is on, but files that only open with it tell.
public enum FullDiskAccess {
    /// The one in the home folder is gone in macOS 27. Trying to open them is also what makes
    /// macOS list Legroom under Full Disk Access.
    static func files(home: String) -> [String] {
        ["", home].map { $0 + "/Library/Application Support/com.apple.TCC/TCC.db" }
    }

    public static func isOn(home: String) -> Bool { canOpenAny(of: files(home: home)) }

    /// One that's missing says nothing, so the others still count.
    static func canOpenAny(of files: [String]) -> Bool {
        files.contains { file in
            let descriptor = open(file, O_RDONLY)
            guard descriptor >= 0 else { return false }
            close(descriptor)
            return true
        }
    }
}
