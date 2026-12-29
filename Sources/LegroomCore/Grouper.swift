import AppKit
import NaturalLanguage
import PDFKit

/// Finds files that belong together by the words they share: first in their names, then at the start
/// of documents. No AI, and it runs on this Mac.
public enum Grouper {
    struct Entry {
        let words: [String]
        /// The name as it's written, for naming the folder.
        let name: String
        /// The folder the file is in now, like "Work/Plans", or empty for a loose file.
        let place: String
        /// In a folder of the person's own, or a folder itself. Only a name is reason enough to move it.
        let isSettled: Bool
        let isFolder: Bool
        let text: String

        init(name: String, place: String = "", text: String = "", isFolder: Bool = false) {
            self.name = (name as NSString).deletingPathExtension
            words = Grouper.words(in: self.name)
            self.place = place
            self.isFolder = isFolder
            isSettled = isFolder || Grouper.isOwn(place)
            self.text = " " + Grouper.words(in: text).joined(separator: " ") + " "
        }

        func isNamed(_ key: String) -> Bool { (" " + words.joined(separator: " ") + " ").contains(" \(key) ") }
        func belongs(to key: String) -> Bool { isNamed(key) || (!isSettled && mentions(key)) }
        /// One mention of a single word can be a coincidence.
        func mentions(_ key: String) -> Bool {
            text.components(separatedBy: " \(key) ").count > (key.contains(" ") ? 1 : 2)
        }
    }

    static let personal = "Personal"
    /// Folders by subject. What's in one was put there on purpose, so it only moves to join files from elsewhere.
    private static let subjects = Set(Sorter.subjects.map(\.name))
    /// Folders Legroom makes that say little about what's in them. Files in them are looked at again.
    static let sortedAgain = subjects.subtracting([Sorter.unclear])
        .union(["PDFs", "Documents", "Spreadsheets", "Presentations", "Pictures", "Videos"])

    /// Folders where the type says it all. What's in them is where it should be.
    static let byType: Set = ["Archives", "Audio", "Books", "Fonts", "Screenshots", "3D models"]

    /// Folders that say what kind of file is in them, but not what it's about.
    static let vague: Set = ["PDFs", "Documents", "Spreadsheets", "Presentations"]

    public static func isVague(_ place: String) -> Bool { vague.contains(place) }
    public static func isSubject(_ folder: String) -> Bool { subjects.contains(folder) }

    /// A folder the person made, with a name that says something. Not "PDFs" or "New folder".
    static func isOwn(_ place: String) -> Bool {
        !place.isEmpty && !names.contains(place) && !words(in: (place as NSString).lastPathComponent).allSatisfy { empty.contains($0) || $0.allSatisfy(\.isNumber) }
    }

    /// The names Legroom itself gives to folders.
    public static let names = sortedAgain.union(byType)

    // MARK: Files

    /// Suggests folders for loose files, for files in folders (`again`) and for whole folders.
    /// The last two are only returned when they'd move.
    public static func group(_ loose: [TidyItem], again: [TidyItem], folders: [TidyItem] = [], in tidier: Tidier, existing: [String]) async -> [TidyItem] {
        var items = loose.filter(canGroup)
        // A folder with only fonts goes in Fonts as it is, when there is one.
        let byItsType = folders.compactMap { folder -> TidyItem? in
            guard let type = onlyType(in: folder, among: again), existing.contains(type), type != folder.name else { return nil }
            var folder = folder
            folder.destination = .folder(type)
            return folder
        }
        let whole = byItsType.map { $0.path + "/" }
        items += again.filter { file in !whole.contains(where: file.path.hasPrefix) } + folders.filter { folder in !byItsType.contains { $0.path == folder.path } }
        let entries = items.map { item in
            let place = tidier.place(of: item.path)
            // What isn't moved for its contents needn't be read.
            return Entry(name: item.name, place: place, text: item.isFolder || isOwn(place) ? "" : text(of: item), isFolder: item.isFolder)
        }
        let own = existing.filter { !sortedAgain.contains($0) && !byType.contains($0) }
        let ordinary = await ordinaryWords(in: entries.map(\.name) + own)
        for (index, destination) in destinations(for: entries, own: own, ordinary: ordinary)
        where destination.path != entries[index].place { items[index].destination = destination }
        items += byItsType
        // A folder that others go into stays where it is.
        let receiving = Set(items.compactMap { $0.destination.path?.split(separator: "/").first?.lowercased() })
        for index in items.indices where items[index].isFolder && receiving.contains(items[index].name.lowercased()) { items[index].destination = .stay }
        // What's in a folder that moves goes along.
        let moving = items.filter { $0.isFolder && $0.destination != .stay }.map { $0.path + "/" }
        for index in items.indices where moving.contains(where: items[index].path.hasPrefix) { items[index].destination = .stay }
        let grouped = Dictionary(items.map { ($0.path, $0) }) { first, _ in first }
        let loosePaths = Set(loose.map(\.path))
        return loose.map { grouped[$0.path] ?? $0 } + items.filter { !loosePaths.contains($0.path) && $0.destination != .stay }
    }

    /// The type folder for everything in this folder, apart from a licence or a note. A folder of pictures is more often
    /// about something, so that only counts when its name comes from a download service.
    private static func onlyType(in folder: TidyItem, among files: [TidyItem]) -> String? {
        let types = files.filter { $0.path.hasPrefix(folder.path + "/") && !["txt", "md", "rtf", "html"].contains($0.fileExtension) }
            .map { Tidier.certainFolder(for: $0) }
        guard let type = types.first ?? nil, types.allSatisfy({ $0 == type }) else { return nil }
        let isDownload = folder.name.lowercased().hasPrefix("wetransfer")
        return ["Fonts", "3D models", "Books", "Audio"].contains(type) || (isDownload && ["Pictures", "Videos"].contains(type)) ? type : nil
    }

    /// Copies, installers, fonts and the like are settled. A picture can still belong with something.
    static func canGroup(_ item: TidyItem) -> Bool {
        switch item.destination {
        case .stay: !["dmg", "pkg", "xip", "iso"].contains(item.fileExtension)
        case .folder(let name): ["Pictures", "Videos"].contains(name)
        case .subfolder, .bin: false
        }
    }

    /// The first pages, never downloading a file from iCloud.
    private static func text(of item: TidyItem) -> String {
        guard item.fileExtension == "pdf" else { return Tidier.beginning(of: item, words: 400, length: 3000) }
        guard !item.isInCloudOnly, item.length > 0, item.length < 30_000_000 else { return "" }
        return autoreleasepool {
            guard let document = PDFDocument(url: URL(fileURLWithPath: item.path)) else { return "" }
            return String((0..<min(2, document.pageCount)).compactMap { document.page(at: $0)?.string }.joined(separator: " ").prefix(3000))
        }
    }

    /// Words from the dictionary, like "collection". Files that share only one of those needn't have anything in common.
    @MainActor private static func ordinaryWords(in names: [String]) -> Set<String> {
        let checker = NSSpellChecker.shared
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(names.joined(separator: ". "))
        let wanted = Set(["en"] + recognizer.languageHypotheses(withMaximum: 2).keys.map(\.rawValue) + Locale.preferredLanguages.map { String($0.prefix(2)) })
        let languages = checker.availableLanguages.filter { wanted.contains($0) }
        func isKnown(_ word: some StringProtocol, _ language: String) -> Bool {
            checker.checkSpelling(of: String(word), startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
        }
        let abbreviations = Set(names.flatMap(abbreviations))
        return Set(names.flatMap(words)).filter { word in
            // The dictionary lets anything with a digit pass.
            guard !abbreviations.contains(word), word.allSatisfy(\.isLetter) else { return false }
            return languages.contains { language in
                guard isKnown(word, language) else { return false }
                // Danish and German take any two words written together, so "superglide" would be one.
                return language == "en" || word.count < 8 || !(4...(word.count - 4)).contains { isKnown(word.prefix($0), language) && isKnown(word.dropFirst($0), language) }
            }
        }
    }

    /// "NASA" in "NASA overview", but nothing in a name that's all capitals.
    static func abbreviations(in name: String) -> [String] {
        let written = (name as NSString).deletingPathExtension
        guard written != written.uppercased() else { return [] }
        return written.split { !$0.isLetter && !$0.isNumber }
            .filter { (3...5).contains($0.count) && $0.allSatisfy(\.isLetter) && $0 == $0.uppercased() }.map { $0.lowercased() }
    }

    // MARK: Grouping

    static func words(in text: String) -> [String] {
        text.precomposedStringWithCanonicalMapping.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Words that say nothing about what a file belongs with.
    private static let empty = Set("""
        the and for with from into our you your new old final version copy untitled image photo picture document file files folder draft \
        report signed page home full small test tests data export com www http https png jpg pdf img dsc scan download whatsapp best meeting møde bestyrelsen \
        og eller til fra med det den der som ved ikke ny nye en et af på om er samt udkast rapport dokument underskrevet \
        vs sv re fw fwd in of to on is a an by at i \
        jan feb mar apr may jun jul aug sep oct nov dec january february march april june july august september october november december \
        januar februar marts maj juni juli oktober
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    private static func isUseful(_ word: String) -> Bool {
        guard word.count >= 2, word.count <= 24, !empty.contains(word) else { return false }
        // "sk27" says something. "2026" and "q7x2kp94" don't.
        let digits = word.filter(\.isNumber).count
        return digits == 0 || (word.count <= 6 && digits < word.count && digits * 2 <= word.count + 1)
    }

    /// Everything of one to three words that a group could be about.
    private static func keys(in words: [String]) -> Set<String> {
        var found: Set<String> = []
        for count in 1...3 where words.count >= count {
            for start in 0...(words.count - count) {
                let key = words[start..<(start + count)]
                if isUseful(key.first!), isUseful(key.last!), count > 1 || key.first!.count >= 3 { found.insert(key.joined(separator: " ")) }
            }
        }
        return found
    }

    /// Papers between a person and their employer mention the company, but don't belong with its files.
    static func isPersonal(_ words: [String]) -> Bool {
        words.contains { word in
            ["tiltrædelse", "ansættelse", "fratrædelse", "opsigelse", "advarsel", "lønsed", "payslip", "resignation", "employment"].contains { word.hasPrefix($0) }
        } || (words.contains { ["signed", "underskrevet"].contains($0) } && words.contains { ["contract", "kontrakt", "persondata"].contains($0) })
    }

    static func destinations(for entries: [Entry], own: [String] = [], ordinary: Set<String> = []) -> [Int: TidyItem.Destination] {
        var result: [Int: TidyItem.Destination] = [:]
        var rest = Set(entries.indices)

        let private_ = rest.filter { !entries[$0].isSettled && isPersonal(entries[$0].words) }
        rest.subtract(private_)
        if private_.count > 1 || own.contains(personal) { for index in private_ { result[index] = .folder(personal) } }

        func isTelling(_ key: String) -> Bool { key.contains(" ") || !ordinary.contains(key) }
        var groups: [(key: String, folder: String, members: Set<Int>, isOwn: Bool)] = []

        // The user's own folders first. One file is enough to join what's already there.
        for folder in own.sorted(by: { $0.count > $1.count }) where folder != personal {
            let key = words(in: folder).joined(separator: " ")
            guard !key.isEmpty, keys(in: words(in: folder)).contains(key), isTelling(key) else { continue }
            // A single word is only certain enough in a name.
            let members = rest.filter { entries[$0].isNamed(key) || (key.contains(" ") && entries[$0].belongs(to: key)) }
            guard !members.isEmpty || rest.count(where: { entries[$0].place == folder }) > 8 else { continue }
            rest.subtract(members)
            groups.append((key, folder, members, true))
        }
        /// A file that shares a telling word with several files of a group goes along.
        func following(_ members: Set<Int>) -> Set<Int> {
            var counts: [String: Int] = [:]
            for index in members { for word in Set(entries[index].words) { counts[word, default: 0] += 1 } }
            return rest.subtracting(members).filter { index in
                !entries[index].isSettled &&
                entries[index].words.contains { $0.count >= 3 && isUseful($0) && !ordinary.contains($0) && counts[$0, default: 0] >= 2 }
            }
        }
        while let (key, found) = largest(rest, of: entries, least: 3, where: isTelling, countingText: true) {
            let members = found.union(following(found))
            rest.subtract(members)
            groups.append((key, title(for: key, in: members.map { entries[$0].name }), members, false))
        }
        // Two folders that share a telling word are enough, like "NASA 2025" and "Papers for NASA".
        let folders = rest.filter { entries[$0].isFolder }
        for key in Set(folders.flatMap { keys(in: entries[$0].words) }).filter(isTelling).sorted(by: { ($1.count, $0) < ($0.count, $1) }) {
            let named = folders.intersection(rest).filter { entries[$0].isNamed(key) }
            guard named.count > 1 else { continue }
            let members = named.union(rest.filter { !entries[$0].isSettled && entries[$0].isNamed(key) })
            rest.subtract(members)
            groups.append((key, title(for: key, in: named.map { entries[$0].name }), members, false))
        }
        for group in groups {
            let places = Set(group.members.map { entries[$0].place })
            // Together already, on purpose.
            if !group.isOwn, places.count == 1, subjects.contains(places.first!) || isOwn(places.first!) { continue }
            // When most of them are in one of the person's folders, that's the place for the others too.
            if !group.isOwn, let home = places.filter(isOwn).max(by: { a, b in
                let (x, y) = (group.members.count { entries[$0].place == a }, group.members.count { entries[$0].place == b })
                return (x, b) < (y, a)
            }), group.members.count(where: { entries[$0].place == home }) * 2 >= group.members.count {
                let parts = home.split(separator: "/").map(String.init)
                guard parts.count <= 2 else { continue }
                for index in group.members where !entries[index].isSettled {
                    result[index] = parts.count == 1 ? .folder(parts[0]) : .subfolder(parts[1], in: parts[0])
                }
                continue
            }
            /// Also deeper: what's sorted further already stays that way.
            func isInside(_ index: Int) -> Bool { (entries[index].place.lowercased() + "/").hasPrefix(group.folder.lowercased() + "/") }
            for index in group.members where !isInside(index) { result[index] = .folder(group.folder) }
            // A large folder is divided, with what was in it already.
            var left = group.members.filter { !isInside($0) || entries[$0].place == group.folder }
            if group.isOwn { left.formUnion(entries.indices.filter { entries[$0].place == group.folder && result[$0] == nil }) }
            let whole = left.count
            guard whole > 8 else { continue }
            let used = Set(group.key.split(separator: " ").map(String.init))
            while let (key, members) = largest(left, of: entries, least: group.isOwn ? 4 : 3, where: { key in !key.split(separator: " ").contains { used.contains(String($0)) } }, countingText: false) {
                left.subtract(members)
                guard members.count < whole else { break }
                for index in members { result[index] = .subfolder(title(for: key, in: members.map { entries[$0].name }), in: group.folder) }
            }
        }
        return result
    }

    /// The key that connects most files, or nothing when none connects enough.
    private static func largest(_ indices: Set<Int>, of entries: [Entry], least: Int, where isAllowed: (String) -> Bool,
                                countingText: Bool) -> (key: String, members: Set<Int>)? {
        guard !Task.isCancelled else { return nil }
        // "Plan.pdf", "Plan (1).pdf" and "Plan 2025.pdf" count once.
        var names: [String: Set<String>] = [:]
        for index in indices {
            let plain = entries[index].words.filter { !$0.allSatisfy(\.isNumber) }.joined(separator: " ")
            for key in keys(in: entries[index].words) { names[key, default: []].insert(plain) }
        }
        var best: (key: String, score: Double)?
        for (key, named) in names where named.count >= 2 && isAllowed(key) {
            let mentioned = countingText ? indices.count { !entries[$0].isSettled && !entries[$0].isNamed(key) && entries[$0].mentions(key) } : 0
            guard named.count >= least || named.count + mentioned >= least + 2 else { continue }
            let score = (Double(named.count) + 0.5 * Double(min(mentioned, named.count * 3))) * (key.contains(" ") ? 1.5 : 1)
            if best == nil || score > best!.score || (score == best!.score && key < best!.key) { best = (key, score) }
        }
        guard let key = best?.key else { return nil }
        return (key, indices.filter { entries[$0].isNamed(key) || (countingText && entries[$0].belongs(to: key)) })
    }

    /// The key as people wrote it: "North Air", "NASA". Long words in capitals are toned down.
    static func title(for key: String, in names: [String]) -> String {
        let wanted = key.split(separator: " ").map(String.init)
        var counts: [String: Int] = [:]
        for name in names {
            let written = name.precomposedStringWithCanonicalMapping.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            guard written.count >= wanted.count else { continue }
            for start in 0...(written.count - wanted.count) {
                let part = written[start..<(start + wanted.count)]
                if part.map({ $0.lowercased() }) == wanted { counts[part.joined(separator: " "), default: 0] += 1 }
            }
        }
        let common = counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? key
        return common.split(separator: " ").map { word in
            if word == word.uppercased(), word.count <= 4, wanted.count == 1 { return String(word) }
            if word == word.uppercased() || word == word.lowercased() { return word.prefix(1).uppercased() + word.dropFirst().lowercased() }
            return String(word)
        }.joined(separator: " ")
    }
}
