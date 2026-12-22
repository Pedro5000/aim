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

public struct ProjectScanResult: Equatable, Sendable {
    public var projects: [ProjectInsight]
    public var notes: [String]

    public init(projects: [ProjectInsight], notes: [String]) {
        self.projects = projects
        self.notes = notes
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

    public func scan(roots: [String], includeGitHub: Bool, now: Date) async -> ProjectScanResult {
        guard !roots.isEmpty else { return ProjectScanResult(projects: [], notes: []) }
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
        return ProjectScanResult(projects: projects, notes: notes)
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

        return manualOut + Array(scannedOut.prefix(60))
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
