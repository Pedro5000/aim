import Foundation

public enum MarkerKind: String, Sendable {
    case todo
    case fixme
    case bug
}

public struct CodeMarker: Equatable, Sendable {
    public var file: String
    public var line: Int
    public var kind: MarkerKind
    public var text: String

    public init(file: String, line: Int, kind: MarkerKind, text: String) {
        self.file = file
        self.line = line
        self.kind = kind
        self.text = text
    }
}

public struct TaskFileItem: Equatable, Sendable {
    public var file: String
    public var text: String
    public var done: Bool

    public init(file: String, text: String, done: Bool) {
        self.file = file
        self.text = text
        self.done = done
    }
}

public struct RemoteIssue: Equatable, Sendable {
    public var number: Int
    public var title: String
    public var labels: [String]
    public var url: String

    public init(number: Int, title: String, labels: [String], url: String) {
        self.number = number
        self.title = title
        self.labels = labels
        self.url = url
    }
}

public struct ProjectInsight: Equatable, Sendable, Identifiable {
    public var id: String { path }
    public var path: String
    public var name: String
    public var branch: String?
    public var dirtyFiles: [String]
    public var lastCommitAt: Date?
    public var markers: [CodeMarker]
    public var taskItems: [TaskFileItem]
    public var issues: [RemoteIssue]

    public init(
        path: String,
        name: String,
        branch: String?,
        dirtyFiles: [String],
        lastCommitAt: Date?,
        markers: [CodeMarker],
        taskItems: [TaskFileItem],
        issues: [RemoteIssue]
    ) {
        self.path = path
        self.name = name
        self.branch = branch
        self.dirtyFiles = dirtyFiles
        self.lastCommitAt = lastCommitAt
        self.markers = markers
        self.taskItems = taskItems
        self.issues = issues
    }
}

public struct StudioReviewTask: Equatable, Sendable, Identifiable {
    public var id: String { "\(entryID):\(taskID)" }
    public var entryID: String
    public var entryTitle: String
    public var taskID: String
    public var title: String
    public var state: StudioReviewTaskState
    public var summary: String?
    public var agent: String?
    public var machine: String?
    public var folder: String?
    public var videoID: String?
    public var videoTitle: String?
    public var projectPath: String?
    public var updatedAt: Date?
    public var updatedAtISO: String?

    public init(
        entryID: String,
        entryTitle: String,
        taskID: String,
        title: String,
        state: StudioReviewTaskState,
        summary: String? = nil,
        agent: String? = nil,
        machine: String? = nil,
        folder: String? = nil,
        videoID: String? = nil,
        videoTitle: String? = nil,
        projectPath: String? = nil,
        updatedAt: Date? = nil,
        updatedAtISO: String? = nil
    ) {
        self.entryID = entryID
        self.entryTitle = entryTitle
        self.taskID = taskID
        self.title = title
        self.state = state
        self.summary = summary
        self.agent = agent
        self.machine = machine
        self.folder = folder
        self.videoID = videoID
        self.videoTitle = videoTitle
        self.projectPath = projectPath
        self.updatedAt = updatedAt
        self.updatedAtISO = updatedAtISO
    }

    public var isQuotaPaused: Bool {
        guard state == .paused, let low = summary?.lowercased() else { return false }
        if low.contains("à la demande de") { return false }
        let signals = ["limite du compte", "limite de quota", "quota", "rate limit", "crédit épuisé", "crédits épuisés", "plafond hebdo"]
        return signals.contains { low.contains($0) }
    }
}

public struct ProjectScanResult: Equatable, Sendable {
    public var projects: [ProjectInsight]
    public var notes: [String]
    public var studioReviewTasks: [StudioReviewTask]

    public init(
        projects: [ProjectInsight],
        notes: [String],
        studioReviewTasks: [StudioReviewTask] = []
    ) {
        self.projects = projects
        self.notes = notes
        self.studioReviewTasks = studioReviewTasks
    }
}

public enum GitPorcelain {
    public static func parse(_ text: String) -> (branch: String?, dirty: [String]) {
        var branch: String?
        var dirty: [String] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = String(raw)
            if line.hasPrefix("## ") {
                let rest = String(line.dropFirst(3))
                if let range = rest.range(of: "...") {
                    branch = String(rest[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                } else if let space = rest.firstIndex(of: " ") {
                    branch = String(rest[..<space]).trimmingCharacters(in: .whitespaces)
                } else {
                    branch = rest.trimmingCharacters(in: .whitespaces)
                }
                continue
            }
            guard line.count >= 4 else { continue }
            let path = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            if !path.isEmpty { dirty.append(path) }
        }
        return (branch, dirty)
    }
}

public enum SourceMarkers {
    /// Only matches TODO / FIXME / BUG inside actual source comments (`//`, `#`, `/*`, `--`, `<!--`)
    /// so string literals like `case "BUG":` never trigger false positives.
    private static let pattern = #"(?://|#|/\*|--|<!--)\s*(TODO|FIXME|BUG)\b[:\s\-]*(.{0,180})"#

    public static func scan(text: String, file: String) -> [CodeMarker] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        var out: [CodeMarker] = []
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        for (idx, rawLine) in lines.enumerated() {
            let line = String(rawLine)
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = regex.firstMatch(in: line, options: [], range: range),
                  let kindRange = Range(match.range(at: 1), in: line) else { continue }
            let kind: MarkerKind
            switch String(line[kindRange]) {
            case "FIXME": kind = .fixme
            case "BUG": kind = .bug
            default: kind = .todo
            }
            let detail = Range(match.range(at: 2), in: line).map { String(line[$0]).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
            out.append(CodeMarker(file: file, line: idx + 1, kind: kind, text: detail))
            if out.count >= 25 { break }
        }
        return out
    }
}

public enum TaskFileParser {
    public static let names = ["TACHES.md", "TODO.md", "ROADMAP.md", "REPRISE.md", "IDEES.md", "BACKLOG.md", "REVUE.md"]

    public static func parse(text: String, file: String) -> [TaskFileItem] {
        var items: [TaskFileItem] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("- [ ]") || line.hasPrefix("* [ ]") {
                let body = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if !body.isEmpty { items.append(TaskFileItem(file: file, text: body, done: false)) }
            } else if line.hasPrefix("- [x]") || line.hasPrefix("- [X]") || line.hasPrefix("* [x]") {
                let body = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if !body.isEmpty { items.append(TaskFileItem(file: file, text: body, done: true)) }
            }
            if items.count >= 30 { break }
        }
        return items
    }
}

public enum GitHubIssueParser {
    public static func parse(_ data: Data) -> [RemoteIssue] {
        guard let root = JSON.parse(data), let arr = root.array else { return [] }
        return arr.compactMap { item in
            guard let num = item["number"]?.double else { return nil }
            let title = item["title"]?.string ?? "Issue"
            let url = item["url"]?.string ?? ""
            let labels = item["labels"]?.array?.compactMap { $0["name"]?.string ?? $0.string } ?? []
            return RemoteIssue(number: Int(num), title: title, labels: labels, url: url)
        }
    }
}

public enum StudioReviewScanner {
    struct EntryConfig: Sendable {
        var id: String = ""
        var studio: String?
        var category: String = "projet"
        var title: String?
        var rootPath: String?
        var dataPath: String?
        var workingDirectories: [String] = []
        var cleanupRoots: [String] = []

        var resolvedTitle: String {
            if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                return t
            }
            return id
        }

        var resolvedDataDirectory: String? {
            if let dataPath, !dataPath.isEmpty { return dataPath }
            if let rootPath, !rootPath.isEmpty {
                return (rootPath as NSString).appendingPathComponent("studio-review")
            }
            return nil
        }
    }

    /// Read-only scan of Studio Review `a_faire` and `a_l_arret` tasks.
    /// Never writes, locks, or spawns any Studio Review process.
    public static func scan(
        home: String,
        dataDirectory: String? = nil,
        configPath: String? = nil,
        projectRoots: [String] = []
    ) -> [StudioReviewTask] {
        let fm = FileManager.default
        let resolvedDataRoot = expandPath(
            dataDirectory ?? AIMPaths.studioReviewDataDirectory(home: home),
            baseDirectory: home,
            home: home
        )
        let resolvedConfigPath = expandPath(
            configPath ?? AIMPaths.studioReviewConfigPath(home: home),
            baseDirectory: home,
            home: home
        )
        let expandedRoots = projectRoots.map { expandPath($0, baseDirectory: home, home: home) }

        let entries = loadConfigEntries(at: resolvedConfigPath, home: home, fm: fm)
        var entriesByID: [String: EntryConfig] = [:]
        for entry in entries where !entry.id.isEmpty {
            entriesByID[entry.id] = entry
        }

        let publishedVideos = resolvePublishedVideos(entries: entries, home: home, fm: fm)

        struct ScanTarget {
            var entryID: String
            var entry: EntryConfig?
            var tachesPath: String
        }

        var targets: [ScanTarget] = []
        var seenTachesDirs = Set<String>()

        for entry in entries {
            guard let entryDataDir = entry.resolvedDataDirectory else { continue }
            let tachesPath = (entryDataDir as NSString).appendingPathComponent("taches")
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: tachesPath, isDirectory: &isDir), isDir.boolValue else { continue }
            let canonical = URL(fileURLWithPath: tachesPath).resolvingSymlinksInPath().path
            if seenTachesDirs.insert(canonical).inserted {
                targets.append(ScanTarget(entryID: entry.id, entry: entry, tachesPath: tachesPath))
            }
        }

        var dataRootIsDir: ObjCBool = false
        if fm.fileExists(atPath: resolvedDataRoot, isDirectory: &dataRootIsDir), dataRootIsDir.boolValue,
           let children = try? fm.contentsOfDirectory(atPath: resolvedDataRoot) {
            for child in children.sorted() where !child.hasPrefix(".") {
                let entryDir = (resolvedDataRoot as NSString).appendingPathComponent(child)
                let tachesPath = (entryDir as NSString).appendingPathComponent("taches")
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: tachesPath, isDirectory: &isDir), isDir.boolValue else { continue }
                let canonical = URL(fileURLWithPath: tachesPath).resolvingSymlinksInPath().path
                if seenTachesDirs.insert(canonical).inserted {
                    targets.append(ScanTarget(entryID: child, entry: entriesByID[child], tachesPath: tachesPath))
                }
            }
        }

        guard !targets.isEmpty else { return [] }

        var tasks: [StudioReviewTask] = []
        for target in targets {
            guard let taskFolders = try? fm.contentsOfDirectory(atPath: target.tachesPath) else { continue }
            let entryTitle = target.entry?.resolvedTitle ?? target.entryID
            let entryCategory = target.entry?.category ?? "projet"

            for folderName in taskFolders.sorted() where !folderName.hasPrefix(".") {
                let folderPath = (target.tachesPath as NSString).appendingPathComponent(folderName)
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: folderPath, isDirectory: &isDir), isDir.boolValue else { continue }
                guard let revision = readLatestRevision(in: folderPath, maxBytes: 256_000, fm: fm) else { continue }

                guard let rawState = revision["etat"]?.string,
                      let state = StudioReviewTaskState(rawValue: rawState) else {
                    continue
                }
                guard let title = nonEmpty(revision["titre"]?.string) else { continue }

                let taskID = nonEmpty(revision["id"]?.string) ?? folderName
                let rawVideo = nonEmpty(revision["video"]?.string)
                let effectiveVideo = rawVideo ?? (entryCategory == "projet" ? target.entryID : nil)
                let majISO = nonEmpty(revision["maj_le"]?.string)

                // Mirror Studio Review's archive rule: tasks untouched since before a video's release are archived.
                if let effectiveVideo,
                   let releaseDate = publishedVideos[effectiveVideo],
                   let majISO, majISO.count >= 10 {
                    let taskDay = String(majISO.prefix(10))
                    if isISODate(taskDay) && taskDay < releaseDate {
                        continue
                    }
                }

                let rawFolder = nonEmpty(revision["dossier"]?.string)
                let workingDir = resolveWorkingDirectory(
                    entryID: target.entryID,
                    entry: target.entry,
                    taskFolder: rawFolder,
                    projectRoots: expandedRoots,
                    home: home,
                    fm: fm
                )
                let videoTitle = effectiveVideo.flatMap { entriesByID[$0]?.resolvedTitle }

                tasks.append(StudioReviewTask(
                    entryID: target.entryID,
                    entryTitle: entryTitle,
                    taskID: taskID,
                    title: title,
                    state: state,
                    summary: nonEmpty(revision["resume"]?.string),
                    agent: nonEmpty(revision["agent"]?.string),
                    machine: nonEmpty(revision["machine"]?.string),
                    folder: rawFolder,
                    videoID: effectiveVideo,
                    videoTitle: videoTitle,
                    projectPath: workingDir,
                    updatedAt: majISO.flatMap(AIMDateParser.parseISO),
                    updatedAtISO: majISO
                ))
            }
        }

        tasks.sort { a, b in
            let rankA = a.isQuotaPaused ? 0 : (a.state == .todo ? 1 : 2)
            let rankB = b.isQuotaPaused ? 0 : (b.state == .todo ? 1 : 2)
            if rankA != rankB { return rankA < rankB }
            let dateA = a.updatedAt ?? .distantPast
            let dateB = b.updatedAt ?? .distantPast
            if dateA != dateB { return dateA > dateB }
            if a.entryID != b.entryID { return a.entryID < b.entryID }
            return a.taskID < b.taskID
        }
        return tasks
    }

    public static func inferAffinity(agent: String?) -> AccountAffinity {
        guard let raw = agent?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return .auto
        }
        // Multi-agent descriptions list the primary pilot before `;`.
        let primaryClause = raw.split(separator: ";", maxSplits: 1).first.map(String.init) ?? raw
        let low = primaryClause.lowercased()

        let hasClaude = low.contains("claude") || low.contains("opus") || low.contains("sonnet") || low.contains("haiku") || low.contains("fable")
        let hasCodex = low.contains("codex") || low.contains("chatgpt") || low.contains("gpt-") || low.contains("astra")
        let hasGemini = low.contains("gemini") || low.contains("neon") || low.contains("carbon")
        let hasGrok = low.contains("grok")

        let matchedCount = [hasClaude, hasCodex, hasGemini, hasGrok].filter { $0 }.count
        guard matchedCount == 1 else { return .auto }
        if hasClaude { return .claude }
        if hasCodex { return .codex }
        if hasGemini { return .gemini }
        if hasGrok { return .grok }
        return .auto
    }

    public static func inferEffort(agent: String?, summary: String?) -> Effort {
        let lowAgent = (agent ?? "").lowercased()
        if lowAgent.contains("effort max") || lowAgent.contains("effort ultra") || lowAgent.contains("xhigh") || lowAgent.contains("orchestrateur") {
            return .large
        }
        return .medium
    }

    public static func inferCategory(title: String, summary: String?) -> SuggestionCategory {
        let combined = (title + " " + (summary ?? "")).lowercased()
        if combined.contains("bug") || combined.contains("fix") || combined.contains("corriger") || combined.contains("erreur") {
            return .bugs
        }
        if combined.contains("audit") || combined.contains("mesurer") || combined.contains("comparer")
            || combined.contains("bilan") || combined.contains("point sur") || combined.contains("direction artistique") {
            return .research
        }
        return .projects
    }

    // MARK: - Helpers

    private static func readLatestRevision(in directory: String, maxBytes: Int, fm: FileManager) -> JSONValue? {
        guard let files = try? fm.contentsOfDirectory(atPath: directory) else { return nil }
        let candidates: [(rev: Int, name: String)] = files.compactMap { name in
            guard name.hasPrefix("r"), name.hasSuffix(".json") else { return nil }
            let digits = name.dropFirst().dropLast(5)
            guard !digits.isEmpty, let rev = Int(digits) else { return nil }
            return (rev, name)
        }.sorted { $0.rev > $1.rev }

        for candidate in candidates.prefix(3) {
            let full = (directory as NSString).appendingPathComponent(candidate.name)
            guard let attrs = try? fm.attributesOfItem(atPath: full),
                  let size = attrs[.size] as? NSNumber,
                  size.intValue > 0, size.intValue <= maxBytes,
                  let data = try? Data(contentsOf: URL(fileURLWithPath: full)),
                  let parsed = JSON.parse(data),
                  parsed.object != nil else {
                continue
            }
            return parsed
        }
        return nil
    }

    private static func resolvePublishedVideos(entries: [EntryConfig], home: String, fm: FileManager) -> [String: String] {
        var folderReleaseDates: [String: String] = [:]
        var cleanupDirs: [String] = []

        for entry in entries where !entry.cleanupRoots.isEmpty || entry.id == "nettoyage" {
            if let dataDir = entry.resolvedDataDirectory {
                cleanupDirs.append((dataDir as NSString).appendingPathComponent("nettoyages"))
            }
        }
        let defaultCleanupDir = (home as NSString).appendingPathComponent(".local/share/nettoyage/studio-review/nettoyages")
        if !cleanupDirs.contains(defaultCleanupDir) {
            cleanupDirs.append(defaultCleanupDir)
        }

        for cleanupDir in cleanupDirs {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: cleanupDir, isDirectory: &isDir), isDir.boolValue,
                  let folders = try? fm.contentsOfDirectory(atPath: cleanupDir) else { continue }
            for folder in folders where !folder.hasPrefix(".") {
                let path = (cleanupDir as NSString).appendingPathComponent(folder)
                var subDir: ObjCBool = false
                guard fm.fileExists(atPath: path, isDirectory: &subDir), subDir.boolValue else { continue }
                if let rev = readLatestRevision(in: path, maxBytes: 2_500_000, fm: fm),
                   let date = nonEmpty(rev["publication"]?["le"]?.string),
                   isISODate(date) {
                    folderReleaseDates[folder] = date
                }
            }
        }

        var published = folderReleaseDates
        for entry in entries where entry.category == "projet" {
            var found: String?
            if let rootPath = entry.rootPath {
                if let fileDate = readPublieeFile(in: rootPath, fm: fm) {
                    found = fileDate
                }
                let folderName = URL(fileURLWithPath: rootPath).resolvingSymlinksInPath().lastPathComponent
                if found == nil {
                    found = folderReleaseDates[folderName]
                }
                if let found {
                    published[folderName] = found
                }
            }
            if found == nil {
                found = folderReleaseDates[entry.id]
            }
            if let found {
                published[entry.id] = found
            }
        }
        return published
    }

    private static func readPublieeFile(in directory: String, fm: FileManager) -> String? {
        let path = (directory as NSString).appendingPathComponent("PUBLIEE.txt")
        guard let attrs = try? fm.attributesOfItem(atPath: path),
              let size = attrs[.size] as? NSNumber,
              size.intValue <= 16_000,
              let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            return nil
        }
        let prefix = "Publiée le "
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix(prefix) {
                let rest = line.dropFirst(prefix.count)
                let candidate = String(rest.prefix(10))
                if isISODate(candidate) { return candidate }
            }
            break
        }
        return nil
    }

    private static func resolveWorkingDirectory(
        entryID: String,
        entry: EntryConfig?,
        taskFolder: String?,
        projectRoots: [String],
        home: String,
        fm: FileManager
    ) -> String? {
        func existingDir(_ path: String?) -> String? {
            guard let path, !path.isEmpty else { return nil }
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                return URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            }
            return nil
        }

        if let entry {
            if entry.category == "outil" {
                for dir in entry.workingDirectories {
                    if let resolved = existingDir(dir) { return resolved }
                }
                if let resolved = existingDir(entry.rootPath) { return resolved }
            } else {
                if let resolved = existingDir(entry.rootPath) { return resolved }
                for dir in entry.workingDirectories {
                    if let resolved = existingDir(dir) { return resolved }
                }
            }
        }

        for root in projectRoots {
            let candidate = (root as NSString).appendingPathComponent(entryID)
            if let resolved = existingDir(candidate) { return resolved }
        }

        if let taskFolder {
            let base = entry?.rootPath ?? projectRoots.first ?? home
            let expanded = expandPath(taskFolder, baseDirectory: base, home: home)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: expanded, isDirectory: &isDir) {
                let dirPath = isDir.boolValue ? expanded : (expanded as NSString).deletingLastPathComponent
                if let resolved = existingDir(dirPath) { return resolved }
            }
        }
        return nil
    }

    static func loadConfigEntries(at path: String, home: String, fm: FileManager) -> [EntryConfig] {
        guard let attrs = try? fm.attributesOfItem(atPath: path),
              let size = attrs[.size] as? NSNumber,
              size.intValue <= 256_000,
              let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            return []
        }
        let baseDir = (path as NSString).deletingLastPathComponent
        var entries: [EntryConfig] = []
        var current: EntryConfig?
        var inProjets = false

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = stripTOMLComment(String(rawLine)).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }

            if line == "[[projets]]" {
                if let cur = current, !cur.id.isEmpty { entries.append(cur) }
                current = EntryConfig()
                inProjets = true
                continue
            }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                if let cur = current, !cur.id.isEmpty { entries.append(cur) }
                current = nil
                inProjets = false
                continue
            }
            guard inProjets, let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let rawValue = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)

            switch key {
            case "id":
                if let val = parseTOMLString(rawValue) { current?.id = val }
            case "studio":
                current?.studio = parseTOMLString(rawValue)
            case "categorie":
                if let val = parseTOMLString(rawValue) { current?.category = val }
            case "titre":
                current?.title = parseTOMLString(rawValue)
            case "racine":
                if let val = parseTOMLString(rawValue) {
                    current?.rootPath = expandPath(val, baseDirectory: baseDir, home: home)
                }
            case "donnees":
                if let val = parseTOMLString(rawValue) {
                    current?.dataPath = expandPath(val, baseDirectory: baseDir, home: home)
                }
            case "dossiers":
                current?.workingDirectories = parseTOMLStringArray(rawValue).map {
                    expandPath($0, baseDirectory: baseDir, home: home)
                }
            case "nettoyage":
                current?.cleanupRoots = parseTOMLStringArray(rawValue).map {
                    expandPath($0, baseDirectory: baseDir, home: home)
                }
            default:
                break
            }
        }
        if let cur = current, !cur.id.isEmpty { entries.append(cur) }
        return entries
    }

    private static func stripTOMLComment(_ line: String) -> String {
        var inQuotes = false
        var escaped = false
        for idx in line.indices {
            let ch = line[idx]
            if escaped {
                escaped = false
                continue
            }
            if ch == "\\" && inQuotes {
                escaped = true
                continue
            }
            if ch == "\"" {
                inQuotes.toggle()
                continue
            }
            if ch == "#" && !inQuotes {
                return String(line[..<idx])
            }
        }
        return line
    }

    private static func parseTOMLString(_ raw: String) -> String? {
        guard raw.count >= 2, raw.first == "\"", raw.last == "\"" else { return nil }
        let inner = raw.dropFirst().dropLast()
        var out = ""
        out.reserveCapacity(inner.count)
        var escaped = false
        for ch in inner {
            if escaped {
                switch ch {
                case "n": out.append("\n")
                case "t": out.append("\t")
                case "r": out.append("\r")
                case "\"": out.append("\"")
                case "\\": out.append("\\")
                default: out.append(ch)
                }
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else {
                out.append(ch)
            }
        }
        return out
    }

    private static func parseTOMLStringArray(_ raw: String) -> [String] {
        guard raw.first == "[", raw.last == "]" else { return [] }
        let inner = raw.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
        if inner.isEmpty || inner.hasPrefix("{") { return [] }
        var items: [String] = []
        var current = ""
        var inQuotes = false
        var escaped = false
        for ch in inner {
            if escaped {
                current.append("\\")
                current.append(ch)
                escaped = false
                continue
            }
            if ch == "\\" && inQuotes {
                escaped = true
                continue
            }
            if ch == "\"" {
                inQuotes.toggle()
                current.append(ch)
                continue
            }
            if ch == "," && !inQuotes {
                if let parsed = parseTOMLString(current.trimmingCharacters(in: .whitespaces)) {
                    items.append(parsed)
                }
                current = ""
                continue
            }
            current.append(ch)
        }
        if let parsed = parseTOMLString(current.trimmingCharacters(in: .whitespaces)) {
            items.append(parsed)
        }
        return items
    }

    private static func expandPath(_ raw: String, baseDirectory: String, home: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "~" { return home }
        if trimmed.hasPrefix("~/") {
            return (home as NSString).appendingPathComponent(String(trimmed.dropFirst(2)))
        }
        if trimmed.hasPrefix("/") { return trimmed }
        return (baseDirectory as NSString).appendingPathComponent(trimmed)
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func isISODate(_ text: String) -> Bool {
        guard text.count == 10 else { return false }
        let utf8 = Array(text.utf8)
        guard utf8[4] == 45, utf8[7] == 45 else { return false }
        for (idx, b) in utf8.enumerated() where idx != 4 && idx != 7 {
            if b < 48 || b > 57 { return false }
        }
        return true
    }
}

public final class ProjectScanner: Sendable {
    public let runner: CommandRunning

    private static let skipDirectories: Set<String> = [
        ".git", "node_modules", "dist", "build", ".build", "DerivedData", "Pods",
        "vendor", ".swiftpm", "target", "venv", ".venv", "coverage", ".next", ".cache",
        "_worktrees", "_archives", "_backups", "_travail"
    ]

    private static let sourceExtensions: Set<String> = [
        "swift", "py", "ts", "tsx", "js", "jsx", "mjs", "cjs", "go", "rs", "java", "kt",
        "rb", "php", "c", "h", "hpp", "cpp", "m", "mm", "cs", "vue"
    ]

    public init(runner: CommandRunning = ProcessCommandRunner()) {
        self.runner = runner
    }

    public func scan(
        roots: [String],
        includeGitHub: Bool,
        includeStudioReview: Bool = false,
        home: String = FileManager.default.homeDirectoryForCurrentUser.path,
        now: Date
    ) async -> ProjectScanResult {
        let studioTasks = includeStudioReview
            ? StudioReviewScanner.scan(home: home, projectRoots: roots)
            : []
        guard !roots.isEmpty else {
            return ProjectScanResult(projects: [], notes: [], studioReviewTasks: studioTasks)
        }
        let fm = FileManager.default
        var candidatePaths: [String] = []
        var notes: [String] = []
        var seen = Set<String>()

        for root in roots {
            let expanded = (root as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: expanded, isDirectory: &isDir), isDir.boolValue else {
                notes.append("Dossier introuvable : \(root)")
                continue
            }
            let rootResolved = URL(fileURLWithPath: expanded).resolvingSymlinksInPath().path
            for path in discoverProjects(under: expanded, fm: fm) {
                if candidatePaths.count >= 50 { break }
                let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
                if resolved != rootResolved && !resolved.hasPrefix(rootResolved + "/") { continue }
                if seen.insert(resolved).inserted { candidatePaths.append(resolved) }
            }
        }

        var projects: [ProjectInsight] = []
        let maxConcurrent = 6
        var nextIndex = 0

        await withTaskGroup(of: ProjectInsight.self) { group in
            while nextIndex < min(maxConcurrent, candidatePaths.count) {
                let path = candidatePaths[nextIndex]; nextIndex += 1
                group.addTask { await self.inspect(path: path, includeGitHub: includeGitHub) }
            }
            for await insight in group {
                projects.append(insight)
                if nextIndex < candidatePaths.count {
                    let path = candidatePaths[nextIndex]; nextIndex += 1
                    group.addTask { await self.inspect(path: path, includeGitHub: includeGitHub) }
                }
            }
        }

        projects.sort { a, b in
            if a.dirtyFiles.isEmpty != b.dirtyFiles.isEmpty { return !a.dirtyFiles.isEmpty }
            return (a.lastCommitAt ?? .distantPast) > (b.lastCommitAt ?? .distantPast)
        }
        return ProjectScanResult(projects: projects, notes: notes, studioReviewTasks: studioTasks)
    }

    private func discoverProjects(under root: String, fm: FileManager) -> [String] {
        var out: [String] = []
        if looksLikeProject(root, fm: fm) { out.append(root) }
        guard let children = try? fm.contentsOfDirectory(atPath: root) else { return out }
        for child in children.sorted() {
            if child.hasPrefix(".") || child.hasPrefix("_") || child.hasSuffix(".fcpbundle") { continue }
            if Self.skipDirectories.contains(child) { continue }
            let path = (root as NSString).appendingPathComponent(child)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { continue }
            if looksLikeProject(path, fm: fm) { out.append(path); continue }
            guard let grand = try? fm.contentsOfDirectory(atPath: path) else { continue }
            for g in grand.sorted() {
                if g.hasPrefix(".") || g.hasPrefix("_") || g.hasSuffix(".fcpbundle") { continue }
                if Self.skipDirectories.contains(g) { continue }
                let nested = (path as NSString).appendingPathComponent(g)
                var nestedDir: ObjCBool = false
                guard fm.fileExists(atPath: nested, isDirectory: &nestedDir), nestedDir.boolValue else { continue }
                if looksLikeProject(nested, fm: fm) { out.append(nested) }
            }
        }
        return out
    }

    private func looksLikeProject(_ path: String, fm: FileManager) -> Bool {
        let markers = [".git", "Package.swift", "package.json", "Cargo.toml", "pyproject.toml", "go.mod"] + TaskFileParser.names
        return markers.contains { fm.fileExists(atPath: (path as NSString).appendingPathComponent($0)) }
    }

    private func inspect(path: String, includeGitHub: Bool) async -> ProjectInsight {
        let fm = FileManager.default
        let name = (path as NSString).lastPathComponent
        let isGit = fm.fileExists(atPath: (path as NSString).appendingPathComponent(".git"))
        var branch: String?
        var dirty: [String] = []
        var lastCommit: Date?

        if isGit {
            async let statusTask = runner.run(executable: "git", arguments: ["status", "--porcelain", "-b"], timeout: 4, currentDirectory: path)
            async let logTask = runner.run(executable: "git", arguments: ["log", "-1", "--format=%ct"], timeout: 4, currentDirectory: path)
            let (status, log) = await (statusTask, logTask)
            if status.succeeded {
                let parsed = GitPorcelain.parse(status.stdout)
                branch = parsed.branch; dirty = parsed.dirty
            }
            if log.succeeded, let unix = Double(log.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) {
                lastCommit = Date(timeIntervalSince1970: unix)
            }
        }

        var taskItems: [TaskFileItem] = []
        for taskFile in TaskFileParser.names {
            let full = (path as NSString).appendingPathComponent(taskFile)
            if let text = readSmall(full, fm: fm) {
                taskItems.append(contentsOf: TaskFileParser.parse(text: text, file: taskFile))
            }
        }

        var markers: [CodeMarker] = []
        scanMarkers(in: path, relative: "", depth: 0, markers: &markers, fm: fm)

        var issues: [RemoteIssue] = []
        if includeGitHub && isGit {
            let gh = await runner.run(
                executable: "gh",
                arguments: ["issue", "list", "--limit", "15", "--state", "open", "--json", "number,title,labels,url"],
                timeout: 6,
                currentDirectory: path
            )
            if gh.succeeded { issues = GitHubIssueParser.parse(Data(gh.stdout.utf8)) }
        }

        return ProjectInsight(
            path: path, name: name, branch: branch, dirtyFiles: dirty,
            lastCommitAt: lastCommit, markers: markers, taskItems: taskItems, issues: issues
        )
    }

    private func scanMarkers(in root: String, relative: String, depth: Int, markers: inout [CodeMarker], fm: FileManager) {
        if markers.count >= 20 || depth > 3 { return }
        let dir = relative.isEmpty ? root : (root as NSString).appendingPathComponent(relative)
        guard let children = try? fm.contentsOfDirectory(atPath: dir) else { return }
        var scanned = 0
        for child in children {
            if markers.count >= 20 { return }
            if child.hasPrefix(".") || child.hasSuffix(".fcpbundle") { continue }
            let rel = relative.isEmpty ? child : "\(relative)/\(child)"
            let full = (root as NSString).appendingPathComponent(rel)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: full, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                if Self.skipDirectories.contains(child) { continue }
                scanMarkers(in: root, relative: rel, depth: depth + 1, markers: &markers, fm: fm)
                continue
            }
            let ext = (child as NSString).pathExtension.lowercased()
            guard Self.sourceExtensions.contains(ext) else { continue }
            scanned += 1
            if scanned > 200 { return }
            guard let text = readSmall(full, fm: fm) else { continue }
            markers.append(contentsOf: SourceMarkers.scan(text: text, file: rel))
        }
    }

    private func readSmall(_ path: String, fm: FileManager) -> String? {
        guard let attrs = try? fm.attributesOfItem(atPath: path),
              let size = attrs[.size] as? NSNumber,
              size.intValue <= 256_000 else { return nil }
        return try? String(contentsOfFile: path, encoding: .utf8)
    }
}

public enum SuggestionEngine {
    public static func make(
        scan: ProjectScanResult,
        manuals: [ManualTask],
        reports: [AccountReport],
        ranking: [SurplusRank],
        dismissedIDs: Set<String> = [],
        now: Date
    ) -> [Suggestion] {
        var manualOut: [Suggestion] = []
        var studioReviewOut: [Suggestion] = []
        var scannedOut: [Suggestion] = []

        for task in manuals where task.status == .open {
            let pick = recommend(category: task.category, affinity: task.affinity, reports: reports, ranking: ranking)
            manualOut.append(Suggestion(
                id: "manual:\(task.id)",
                title: task.title,
                detail: task.details.isEmpty ? "Notée pour le mode passif." : task.details,
                category: task.category,
                effort: task.effort,
                isPassive: task.isPassive,
                autoLaunch: task.autoLaunch,
                lastAutoLaunchedAt: task.lastAutoLaunchedAt,
                priority: task.priority,
                affinity: task.affinity,
                projectPath: task.projectPath,
                projectName: task.projectPath.map { ($0 as NSString).lastPathComponent },
                recommendedAccountID: pick?.accountID,
                recommendedAccountName: pick?.displayName,
                surplusPercent: pick?.surplusPercent,
                rationale: rationale(for: pick),
                origin: "manual"
            ))
        }

        for task in scan.studioReviewTasks {
            let id = "studio-review:\(task.entryID):\(task.taskID)"
            guard !dismissedIDs.contains(id) else { continue }
            let category = StudioReviewScanner.inferCategory(title: task.title, summary: task.summary)
            let affinity = StudioReviewScanner.inferAffinity(agent: task.agent)
            let effort = StudioReviewScanner.inferEffort(agent: task.agent, summary: task.summary)
            let priority: TaskPriority = task.isQuotaPaused ? .high : (task.state == .todo ? .normal : .low)
            let pick = recommend(category: category, affinity: affinity, reports: reports, ranking: ranking)

            var metaParts: [String] = ["\(task.state.label) · Studio Review (\(task.entryID)/\(task.taskID))"]
            if let video = task.videoTitle ?? task.videoID,
               video != task.entryTitle, video != task.entryID {
                metaParts.append("vidéo : \(video)")
            }
            if let machine = task.machine {
                metaParts.append(machine)
            }
            let header = metaParts.joined(separator: " · ")
            var detail = task.summary.map { "\($0) (\(header))" } ?? header
            if let folder = task.folder {
                detail += "\nDossier : \(folder)"
            }

            studioReviewOut.append(Suggestion(
                id: id,
                title: task.title,
                detail: detail,
                category: category,
                effort: effort,
                isPassive: true,
                autoLaunch: false,
                priority: priority,
                affinity: affinity,
                projectPath: task.projectPath,
                projectName: "\(task.entryTitle) · \(task.taskID)",
                recommendedAccountID: pick?.accountID,
                recommendedAccountName: pick?.displayName,
                surplusPercent: pick?.surplusPercent,
                rationale: rationale(for: pick),
                origin: "studio-review",
                studioReviewState: task.state
            ))
        }

        for project in scan.projects {
            let stalledDays = project.lastCommitAt.map { Int(now.timeIntervalSince($0) / 86_400) }
            if !project.dirtyFiles.isEmpty {
                let id = "dirty:\(project.path)"
                if !dismissedIDs.contains(id) {
                    let pick = recommend(category: .projects, affinity: .auto, reports: reports, ranking: ranking)
                    let branchSuffix = project.branch.map { " (\($0))" } ?? ""
                    scannedOut.append(Suggestion(
                        id: id,
                        title: "Finaliser \(project.name)\(branchSuffix)",
                        detail: "\(project.dirtyFiles.count) fichier(s) modifié(s) : " + project.dirtyFiles.prefix(4).joined(separator: ", "),
                        category: .projects,
                        effort: project.dirtyFiles.count > 6 ? .medium : .small,
                        isPassive: false,
                        priority: .normal,
                        affinity: .auto,
                        projectPath: project.path,
                        projectName: project.name,
                        recommendedAccountID: pick?.accountID,
                        recommendedAccountName: pick?.displayName,
                        surplusPercent: pick?.surplusPercent,
                        rationale: rationale(for: pick),
                        origin: "scan"
                    ))
                }
            } else if let stalledDays, stalledDays >= 10 {
                let id = "stalled:\(project.path)"
                if !dismissedIDs.contains(id) {
                    let pick = recommend(category: .projects, affinity: .auto, reports: reports, ranking: ranking)
                    scannedOut.append(Suggestion(
                        id: id,
                        title: "Améliorer / relancer \(project.name)",
                        detail: "En veille depuis \(stalledDays) j — audit, tests ou prochaine étape du backlog.",
                        category: .projects,
                        effort: .large,
                        isPassive: true,
                        priority: .normal,
                        affinity: .auto,
                        projectPath: project.path,
                        projectName: project.name,
                        recommendedAccountID: pick?.accountID,
                        recommendedAccountName: pick?.displayName,
                        surplusPercent: pick?.surplusPercent,
                        rationale: rationale(for: pick),
                        origin: "scan"
                    ))
                }
            }

            for item in project.taskItems.filter({ !$0.done }).prefix(3) {
                let id = "taskfile:\(project.path):\(item.file):\(item.text)"
                guard !dismissedIDs.contains(id) else { continue }
                let lower = item.text.lowercased()
                let category: SuggestionCategory = (item.file == "ROADMAP.md" || item.file == "IDEES.md")
                    ? .research
                    : (lower.contains("bug") || lower.contains("fix") ? .bugs : .improvements)
                let pick = recommend(category: category, affinity: .auto, reports: reports, ranking: ranking)
                scannedOut.append(Suggestion(
                    id: id,
                    title: item.text,
                    detail: "\(project.name) · \(item.file)",
                    category: category,
                    effort: category == .research ? .large : .medium,
                    isPassive: true,
                    priority: .normal,
                    affinity: .auto,
                    projectPath: project.path,
                    projectName: project.name,
                    recommendedAccountID: pick?.accountID,
                    recommendedAccountName: pick?.displayName,
                    surplusPercent: pick?.surplusPercent,
                    rationale: rationale(for: pick),
                    origin: "scan"
                ))
            }

            for marker in project.markers.filter({ $0.kind == .bug || $0.kind == .fixme }).prefix(2) {
                let id = "marker:\(project.path):\(marker.file):\(marker.line)"
                guard !dismissedIDs.contains(id) else { continue }
                let pick = recommend(category: .bugs, affinity: .auto, reports: reports, ranking: ranking)
                scannedOut.append(Suggestion(
                    id: id,
                    title: marker.text.isEmpty ? "\(marker.kind.rawValue.uppercased()) dans \(marker.file)" : marker.text,
                    detail: "\(project.name) · \(marker.file):\(marker.line)",
                    category: .bugs,
                    effort: .small,
                    isPassive: true,
                    priority: .normal,
                    affinity: .auto,
                    projectPath: project.path,
                    projectName: project.name,
                    recommendedAccountID: pick?.accountID,
                    recommendedAccountName: pick?.displayName,
                    surplusPercent: pick?.surplusPercent,
                    rationale: rationale(for: pick),
                    origin: "scan"
                ))
            }

            for issue in project.issues.prefix(4) {
                let id = "issue:\(project.path):\(issue.number)"
                guard !dismissedIDs.contains(id) else { continue }
                let labels = issue.labels.map { $0.lowercased() }
                let category: SuggestionCategory = labels.contains(where: { $0.contains("bug") }) ? .bugs : .improvements
                let pick = recommend(category: category, affinity: .auto, reports: reports, ranking: ranking)
                scannedOut.append(Suggestion(
                    id: id,
                    title: "#\(issue.number) \(issue.title)",
                    detail: issue.url.isEmpty ? project.name : issue.url,
                    category: category,
                    effort: .medium,
                    isPassive: true,
                    priority: .normal,
                    affinity: .auto,
                    projectPath: project.path,
                    projectName: project.name,
                    recommendedAccountID: pick?.accountID,
                    recommendedAccountName: pick?.displayName,
                    surplusPercent: pick?.surplusPercent,
                    rationale: rationale(for: pick),
                    origin: "scan"
                ))
            }
        }

        return manualOut + studioReviewOut + Array(scannedOut.prefix(60))
    }

    static func recommend(
        category: SuggestionCategory,
        affinity: AccountAffinity,
        reports: [AccountReport],
        ranking: [SurplusRank]
    ) -> AccountReport? {
        let live = reports.filter { report in
            if report.provider == .claudeProfile {
                return (report.currentWeekly?.remainingPercent ?? 0) >= 15
            }
            return report.hasSignal && report.windows.contains { $0.hasSignal && !$0.isExpired && ($0.remainingPercent ?? 0) >= 15 }
        }
        let matchingAffinity = affinity == .auto ? live : live.filter { OpportunityEngine.matches(affinity: affinity, provider: $0.provider) }
        let candidates = matchingAffinity.isEmpty ? live : matchingAffinity

        if let bestUnderUsed = candidates.filter(\.isUnderUsed).max(by: { ($0.surplusPercent ?? 0) < ($1.surplusPercent ?? 0) }) {
            return bestUnderUsed
        }
        if let firstRank = ranking.first,
           let match = candidates.first(where: { firstRank.accountIDs.contains($0.accountID) }) {
            return match
        }
        return candidates.max { ($0.headline?.remainingPercent ?? 0) < ($1.headline?.remainingPercent ?? 0) }
    }

    private static func rationale(for report: AccountReport?) -> String {
        guard let report else { return "Choisir un compte au lancement" }
        if report.isUnderUsed, let surplus = report.surplusPercent {
            return "\(report.displayName) · +\(Int(surplus.rounded())) % de marge"
        }
        if let rem = report.headline?.remainingPercent {
            return "\(report.displayName) · \(AIMFormat.percent(rem)) restant"
        }
        return report.displayName
    }
}
