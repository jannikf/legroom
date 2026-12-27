/// Plain explanations of folders people run into while exploring.
public enum FolderGuide {
    private static let places: [(String, String)] = [
        ("~", "Your home folder: everything that's yours on this Mac."),
        ("~/Library", "Where apps keep their data, settings and caches. Clear things inside it one by one, never the whole folder."),
        ("~/Library/Application Support", "What apps need to work, often including your own data in them."),
        ("~/Library/Caches", "Copies apps keep to be faster. Most can go, and the apps make new ones."),
        ("~/Library/Containers", "One folder per app from the App Store, with that app's documents and settings."),
        ("~/Library/Group Containers", "Data shared between apps from the same maker."),
        ("~/Library/Developer", "Xcode's files: builds, simulators and device support."),
        ("~/Library/Mobile Documents", "iCloud Drive. Removing something here removes it from all your devices."),
        ("~/Library/CloudStorage", "OneDrive, Google Drive, Dropbox and the like. Removing something here removes it from the cloud too."),
        ("~/Library/Mail", "Your email, as downloaded by the Mail app."),
        ("~/Library/Logs", "Diaries apps keep about what they did. Mostly useful when something goes wrong."),
        ("~/.cache", "Caches from command-line tools."),
        ("~/.docker", "Docker's settings and command-line extras. Its images live elsewhere."),
        ("~/.vscode", "VS Code's extensions."),
        ("~/.cursor", "Cursor's extensions and settings."),
        ("~/.local", "Programs and data installed by command-line tools."),
        ("/Applications", "Your apps. Remove them on the Apps page so their leftovers go too."),
        ("/Library", "Data and add-ons shared by everyone who uses this Mac."),
        ("/System", "Parts of macOS that are downloaded separately, such as simulators, voices and dictionaries."),
        ("/Users", "The home folders of everyone who uses this Mac."),
        ("/private", "macOS's own working files."),
        ("/private/var/vm", "Memory macOS has moved to disk. It manages this itself."),
        ("/private/var/folders", "Temporary files. macOS clears them as needed, and a restart helps."),
        ("/opt", "Tools installed by Homebrew and similar."),
    ]

    /// About this exact folder, or the known thing it's part of.
    public static func explanation(for path: String, home: String) -> (title: String, text: String)? {
        var current = path
        while current.count > 1 {
            if let rule = Catalogue.rules.first(where: { rule in
                rule.paths.contains { PathPattern.matches(path: current, pattern: Rule.expand($0, home: home)) }
            }) {
                return (current == path ? rule.title : "Part of \(rule.title)", rule.what + " " + rule.consequence)
            }
            if current == path, let place = places.first(where: { ($0.0 == "~" ? home : Rule.expand($0.0, home: home)) == path }) {
                return ("What is this?", place.1)
            }
            current = String(current[..<(current.lastIndex(of: "/") ?? current.startIndex)])
        }
        return nil
    }
}
